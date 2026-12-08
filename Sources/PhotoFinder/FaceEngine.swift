import Foundation
import Vision
import CoreImage
import ImageIO
import Accelerate

/// One face found in a photo: a numeric "fingerprint" of the face plus where it is.
struct DetectedFace {
    let vector: [Float]
    let box: CGRect   // normalized Vision coordinates (origin bottom-left)
}

/// A face found in a reference photo, with a small picture to show in the UI.
struct ReferenceFace {
    let thumb: CGImage
    let vector: [Float]
}

struct ImageFile {
    let url: URL
    let modified: Double
}

struct PersonPrints {
    let id: UUID
    let vectors: [[Float]]
}

/// All the on-device face work. Uses Apple's Vision framework — nothing leaves the Mac.
enum FaceEngine {
    static let ciContext = CIContext()
    static let imageExtensions: Set<String> = ["jpg", "jpeg", "png", "heic", "heif", "tif", "tiff", "webp"]

    /// Size the photos are scaled to before looking for faces. Bigger finds smaller faces in group shots, but is slower.
    static let analysisMaxPixel = 2048

    /// How much around the face is used for matching (1.0 = just the face box).
    static var embedMargin: CGFloat = CGFloat(Double(ProcessInfo.processInfo.environment["PF_MARGIN"] ?? "") ?? 1.2)

    // MARK: Files

    static func listImages(in root: URL) -> [ImageFile] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .contentModificationDateKey]
        guard let en = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: keys,
            options: [.skipsHiddenFiles, .skipsPackageDescendants]   // also skips the "._" junk files on pendrives
        ) else { return [] }

        var out: [ImageFile] = []
        for case let url as URL in en {
            guard imageExtensions.contains(url.pathExtension.lowercased()) else { continue }
            let v = try? url.resourceValues(forKeys: Set(keys))
            guard v?.isRegularFile == true else { continue }
            out.append(ImageFile(url: url, modified: v?.contentModificationDate?.timeIntervalSince1970 ?? 0))
        }
        out.sort { $0.url.path.localizedStandardCompare($1.url.path) == .orderedAscending }
        return out
    }

    /// Fast downscaled decode that also applies the camera's rotation (EXIF orientation).
    static func loadImage(_ url: URL, maxPixel: Int) -> CGImage? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary) else { return nil }
        let opts: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(src, 0, opts as CFDictionary)
    }

    // MARK: Faces

    static func detectFaces(in img: CGImage, minSide: CGFloat) -> [VNFaceObservation] {
        let req = VNDetectFaceLandmarksRequest()
        let handler = VNImageRequestHandler(cgImage: img, options: [:])
        do { try handler.perform([req]) } catch { return [] }
        let w = CGFloat(img.width)
        return (req.results ?? [])
            .filter { $0.boundingBox.width * w >= minSide }
            .sorted { $0.boundingBox.minX < $1.boundingBox.minX }
    }

    /// Analyze one photo from the library.
    static func analyzeFile(_ url: URL) -> [DetectedFace] {
        autoreleasepool {
            guard let img = loadImage(url, maxPixel: analysisMaxPixel) else { return [] }
            return detectFaces(in: img, minSide: 36).compactMap { obs in
                guard let crop = crop(img, face: obs, margin: embedMargin, align: true),
                      let v = FaceModel.embedding(of: crop) else { return nil }
                return DetectedFace(vector: v, box: obs.boundingBox)
            }
        }
    }

    /// Analyze a photo the user picked to say "find this person".
    static func analyzeReference(_ url: URL) -> [ReferenceFace] {
        guard let img = loadImage(url, maxPixel: analysisMaxPixel) else { return [] }
        return analyzeReference(image: img)
    }

    /// Finds faces in a reference picture. Works for full photos and for tight screenshots of one face:
    /// if nothing is found, the picture is retried with a margin around it (face detection needs to
    /// see the whole head), and as a last resort a face-shaped picture is used as the face itself.
    static func analyzeReference(image img: CGImage, allowWholeImage: Bool = false) -> [ReferenceFace] {
        var faces = referenceFaces(in: img)
        if faces.isEmpty, let padded = padded(img) { faces = referenceFaces(in: padded) }
        if faces.isEmpty, allowWholeImage {
            let aspect = Double(img.width) / Double(max(img.height, 1))
            if (0.5...2.0).contains(aspect), let v = FaceModel.embedding(of: img) {
                faces = [ReferenceFace(thumb: img, vector: v)]
            }
        }
        return faces
    }

    private static func referenceFaces(in img: CGImage) -> [ReferenceFace] {
        detectFaces(in: img, minSide: 24).compactMap { obs in
            guard let aligned = crop(img, face: obs, margin: embedMargin, align: true),
                  let v = FaceModel.embedding(of: aligned),
                  let thumb = crop(img, face: obs, margin: 1.7, align: false) else { return nil }
            return ReferenceFace(thumb: thumb, vector: v)
        }
    }

    /// The image centered on a canvas twice its size, edges stretched outward. Small images are enlarged first.
    private static func padded(_ img: CGImage) -> CGImage? {
        let minSide = CGFloat(min(img.width, img.height))
        let up = max(1, 300 / minSide)
        var ci = CIImage(cgImage: img)
        if up > 1 { ci = ci.transformed(by: CGAffineTransform(scaleX: up, y: up)) }
        let ext = ci.extent
        let canvas = ext.insetBy(dx: -ext.width / 2, dy: -ext.height / 2)
        return ciContext.createCGImage(ci.clampedToExtent(), from: canvas)
    }

    /// Square crop around a face. With `align`, the face is rotated so the eyes are level.
    static func crop(_ img: CGImage, face: VNFaceObservation, margin: CGFloat, align: Bool) -> CGImage? {
        let w = CGFloat(img.width), h = CGFloat(img.height)
        let b = face.boundingBox
        let r = CGRect(x: b.minX * w, y: b.minY * h, width: b.width * w, height: b.height * h)
        let center = CGPoint(x: r.midX, y: r.midY)
        let side = max(r.width, r.height) * margin
        var rect = CGRect(x: center.x - side / 2, y: center.y - side / 2, width: side, height: side).integral

        var ci = CIImage(cgImage: img)
        if align {
            ci = ci.clampedToExtent()
            if let angle = eyeAngle(face, size: CGSize(width: w, height: h)), abs(angle) > 0.03 {
                let t = CGAffineTransform(translationX: center.x, y: center.y)
                    .rotated(by: -angle)
                    .translatedBy(x: -center.x, y: -center.y)
                ci = ci.transformed(by: t)
            }
        } else {
            rect = rect.intersection(CGRect(x: 0, y: 0, width: w, height: h))
        }
        guard !rect.isEmpty else { return nil }
        return ciContext.createCGImage(ci, from: rect)
    }

    static func eyeAngle(_ face: VNFaceObservation, size: CGSize) -> CGFloat? {
        guard let l = face.landmarks?.leftEye, let r = face.landmarks?.rightEye,
              l.pointCount > 0, r.pointCount > 0 else { return nil }
        let a = centroid(l.pointsInImage(imageSize: size))
        let b = centroid(r.pointsInImage(imageSize: size))
        let (p, q) = a.x <= b.x ? (a, b) : (b, a)
        return atan2(q.y - p.y, q.x - p.x)
    }

    static func centroid(_ pts: [CGPoint]) -> CGPoint {
        guard !pts.isEmpty else { return .zero }
        let sx = pts.reduce(0) { $0 + $1.x }, sy = pts.reduce(0) { $0 + $1.y }
        return CGPoint(x: sx / CGFloat(pts.count), y: sy / CGFloat(pts.count))
    }

    /// Turns a face picture into a normalized vector of numbers. Similar faces give nearby vectors.
    static func embedding(of img: CGImage) -> [Float]? {
        let req = VNGenerateImageFeaturePrintRequest()
        req.imageCropAndScaleOption = .scaleFill
        let handler = VNImageRequestHandler(cgImage: img, options: [:])
        do { try handler.perform([req]) } catch { return nil }
        guard let fp = req.results?.first else { return nil }

        let v: [Float]
        switch fp.elementType {
        case .float:
            v = fp.data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        case .double:
            v = fp.data.withUnsafeBytes { $0.bindMemory(to: Double.self).map { Float($0) } }
        default:
            return nil
        }
        var sumSq: Float = 0
        vDSP_svesq(v, 1, &sumSq, vDSP_Length(v.count))
        let norm = sqrt(sumSq)
        guard norm > 0 else { return nil }
        return v.map { $0 / norm }
    }

    /// 0 = identical, 2 = completely different.
    static func distance(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == b.count, !a.isEmpty else { return .infinity }
        var d: Float = 0
        vDSP_distancesq(a, 1, b, 1, &d, vDSP_Length(a.count))
        return sqrt(d)
    }

    /// For each person, how close their best-matching face in this photo is.
    static func score(_ faces: [DetectedFace], _ people: [PersonPrints]) -> [UUID: Float] {
        var out: [UUID: Float] = [:]
        for p in people {
            var best = Float.infinity
            for f in faces {
                for v in p.vectors { best = min(best, distance(f.vector, v)) }
            }
            out[p.id] = best
        }
        return out
    }
}
