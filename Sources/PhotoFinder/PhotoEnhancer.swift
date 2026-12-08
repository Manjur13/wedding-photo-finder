import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import Vision
import ImageIO
import UniformTypeIdentifiers
import CryptoKit

/// Automatic "photographer's touch-up", all done on this Mac:
///  1. straightens a slightly tilted horizon,
///  2. auto light & colour (exposure, shadows/highlights, face-aware white balance, vibrance),
///  3. gentle skin smoothing on faces only,
///  4. a warm, soft wedding tone, light sharpening and a subtle vignette,
///  5. a careful crop that keeps faces well placed and never cuts feet off a full-length shot.
enum PhotoEnhancer {
    static let context = CIContext(options: [.cacheIntermediates: false])

    struct Options: Sendable {
        var crop = true
        var straighten = true
    }

    static func enhance(_ cg: CGImage, options: Options = Options()) -> CGImage {
        var image = CIImage(cgImage: cg)
        let full = image.extent

        // Faces and horizon are found on a small copy (fast), in 0...1 coordinates.
        let small = downscaled(cg, maxSide: 1200)
        let faces = detectFaces(small)
        var angle: CGFloat = 0
        if options.straighten, let a = horizonAngle(small), abs(a) > 0.006, abs(a) < 0.07 { angle = a }   // ~0.35°–4°

        // 1. Straighten
        if angle != 0 {
            image = image.transformed(by: CGAffineTransform(translationX: -full.midX, y: -full.midY)
                .concatenating(CGAffineTransform(rotationAngle: -angle))
                .concatenating(CGAffineTransform(translationX: full.midX, y: full.midY)))
            let s = straightenScale(size: full.size, angle: abs(angle))
            let w = full.width * s, h = full.height * s
            image = image.cropped(to: CGRect(x: full.midX - w / 2, y: full.midY - h / 2, width: w, height: h))
        }
        let extent = image.extent
        let faceRects = faces.map { f -> CGRect in
            // Map normalized face boxes into the (possibly rotated) image's pixel space
            let r = CGRect(x: full.minX + f.minX * full.width, y: full.minY + f.minY * full.height,
                           width: f.width * full.width, height: f.height * full.height)
            guard angle != 0 else { return r }
            let c = CGPoint(x: r.midX - full.midX, y: r.midY - full.midY)
            let rc = CGPoint(x: c.x * cos(-angle) - c.y * sin(-angle) + full.midX,
                             y: c.x * sin(-angle) + c.y * cos(-angle) + full.midY)
            return CGRect(x: rc.x - r.width / 2, y: rc.y - r.height / 2, width: r.width, height: r.height)
        }

        // 2. Auto light & colour (Apple's own analysis, minus red-eye)
        for f in image.autoAdjustmentFilters(options: [.redEye: false]) {
            f.setValue(image, forKey: kCIInputImageKey)
            if let out = f.outputImage { image = out }
        }

        // 3. Gentle skin smoothing, only around faces
        if !faceRects.isEmpty { image = smoothSkin(image, faces: faceRects) }

        // 4. Wedding tone: a touch warmer, a little more vibrant and contrasty, crisp, soft vignette
        let warm = CIFilter.temperatureAndTint()
        warm.inputImage = image
        warm.neutral = CIVector(x: 6500, y: 0)
        warm.targetNeutral = CIVector(x: 6250, y: 0)
        image = warm.outputImage ?? image

        let vib = CIFilter.vibrance()
        vib.inputImage = image
        vib.amount = 0.12
        image = vib.outputImage ?? image

        let cc = CIFilter.colorControls()
        cc.inputImage = image
        cc.contrast = 1.04
        cc.saturation = 1.0
        cc.brightness = 0.005
        image = cc.outputImage ?? image

        let sharp = CIFilter.sharpenLuminance()
        sharp.inputImage = image
        sharp.sharpness = 0.35
        sharp.radius = Float(max(1.2, extent.width / 2400))
        image = sharp.outputImage ?? image

        let vig = CIFilter.vignetteEffect()
        vig.inputImage = image
        vig.center = CGPoint(x: extent.midX, y: extent.midY)
        vig.radius = Float(hypot(extent.width, extent.height) * 0.62)
        vig.intensity = 0.22
        vig.falloff = 0.65
        image = (vig.outputImage ?? image).cropped(to: extent)

        // 5. Careful crop
        if options.crop, let r = smartCrop(extent: extent, faces: faceRects) {
            image = image.cropped(to: r)
        }

        let srgb = CGColorSpace(name: CGColorSpace.sRGB)!
        return context.createCGImage(image, from: image.extent.integral, format: .RGBA8, colorSpace: srgb) ?? cg
    }

    // MARK: - Pieces

    private static func downscaled(_ cg: CGImage, maxSide: CGFloat) -> CGImage {
        let k = min(1, maxSide / CGFloat(max(cg.width, cg.height)))
        guard k < 1 else { return cg }
        let ci = CIImage(cgImage: cg).transformed(by: CGAffineTransform(scaleX: k, y: k))
        return context.createCGImage(ci, from: ci.extent.integral) ?? cg
    }

    /// Normalized face boxes (bottom-left origin).
    private static func detectFaces(_ cg: CGImage) -> [CGRect] {
        let req = VNDetectFaceRectanglesRequest()
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
        return (req.results ?? []).filter { $0.confidence > 0.6 && $0.boundingBox.width > 0.02 }.map(\.boundingBox)
    }

    private static func horizonAngle(_ cg: CGImage) -> CGFloat? {
        let req = VNDetectHorizonRequest()
        try? VNImageRequestHandler(cgImage: cg, options: [:]).perform([req])
        return req.results?.first.map { CGFloat($0.angle) }
    }

    /// Largest same-shaped rectangle that fits inside the image after rotating by `angle`.
    static func straightenScale(size: CGSize, angle a: CGFloat) -> CGFloat {
        let w = size.width, h = size.height
        return min(w / (w * cos(a) + h * sin(a)), h / (w * sin(a) + h * cos(a)))
    }

    private static func smoothSkin(_ image: CIImage, faces: [CGRect]) -> CIImage {
        let extent = image.extent
        // Soft oval masks over each face
        var mask: CIImage?
        for f in faces {
            let g = CIFilter.radialGradient()
            g.center = CGPoint(x: f.midX, y: f.midY - f.height * 0.05)
            g.radius0 = Float(f.width * 0.42)
            g.radius1 = Float(f.width * 0.80)
            g.color0 = CIColor(red: 0.5, green: 0.5, blue: 0.5)     // 50% strength at the centre of the face
            g.color1 = CIColor(red: 0, green: 0, blue: 0)
            guard let m = g.outputImage?.cropped(to: extent) else { continue }
            mask = mask.map { m.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: $0]) } ?? m
        }
        guard let mask else { return image }

        let faceW = faces.map(\.width).max() ?? 300
        let nr = CIFilter.noiseReduction()
        nr.inputImage = image
        nr.noiseLevel = 0.04
        nr.sharpness = 0.2
        let blurred = (nr.outputImage ?? image).clampedToExtent()
            .applyingGaussianBlur(sigma: Double(min(6, max(1, faceW * 0.0065))))
            .cropped(to: extent)

        let blend = CIFilter.blendWithMask()
        blend.inputImage = blurred
        blend.backgroundImage = image
        blend.maskImage = mask
        return blend.outputImage?.cropped(to: extent) ?? image
    }

    /// Trims at most ~8% so faces sit nicely (eyes near the upper third), keeping the original shape.
    /// Never crops into a group, and keeps the bottom edge when someone is shown full length.
    static func smartCrop(extent e: CGRect, faces: [CGRect]) -> CGRect? {
        guard !faces.isEmpty else { return nil }
        let union = faces.dropFirst().reduce(faces[0]) { $0.union($1) }
        let faceH = faces.map(\.height).max() ?? 0
        var s: CGFloat = 0.92
        // Keep every face with breathing room
        let needW = union.width + faceH * 2.4, needH = union.height + faceH * 3
        s = max(s, min(1, needW / e.width), min(1, needH / e.height))
        guard s < 0.995 else { return nil }
        let w = e.width * s, h = e.height * s

        // Horizontal: centre on the faces
        var x = union.midX - w / 2
        x = min(max(x, e.minX), e.maxX - w)

        // Vertical: eyes (about 62% up each face box) on the upper third line
        let eyes = union.minY + union.height * 0.62
        var y = eyes - h * (2.0 / 3.0)
        y = min(max(y, e.minY), e.maxY - h)
        // Full-length shot? (body reaches roughly 7 face-heights below the face) → keep the feet
        let lowestFace = faces.map(\.minY).min() ?? union.minY
        // (Vision's face box is tight, so a standing person is ~8 face-boxes tall below it.)
        let bodyBottom = lowestFace - faceH * 8
        var w2 = w, h2 = h
        if bodyBottom < y + h * 0.35 {
            y = e.minY
            // keep some space above the head: grow the crop (same shape) if needed
            let needTop = union.maxY + faceH * 1.6
            if y + h2 < needTop {
                h2 = min(e.height, needTop - y)
                w2 = h2 * e.width / e.height
                x = min(max(union.midX - w2 / 2, e.minX), e.maxX - w2)
            }
        }
        // Never cut into a face
        if union.maxY + faceH * 0.4 > y + h2 { y = min(e.maxY - h2, union.maxY + faceH * 0.4 - h2) }
        guard h2 < e.height * 0.995 else { return nil }
        return CGRect(x: x, y: y, width: w2, height: h2).integral
    }

    // MARK: - Files (for sharing)

    static let cacheDir: URL = {
        let d = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("PhotoFinder/enhanced", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    /// Full-size enhanced copy of a photo, keeping its file name. Cached, so sharing again is instant.
    static func enhancedFile(for url: URL) -> URL? {
        let mod = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970 ?? 0
        let key = SHA256.hash(data: Data("v1|\(url.path)|\(mod)".utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        let dir = cacheDir.appendingPathComponent(key, isDirectory: true)
        let out = dir.appendingPathComponent(url.deletingPathExtension().lastPathComponent + ".jpg")
        if FileManager.default.fileExists(atPath: out.path) { return out }
        guard let cg = FaceEngine.loadImage(url, maxPixel: 12000) else { return nil }
        let result = enhance(cg)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        guard let dest = CGImageDestinationCreateWithURL(out as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(dest, result, [kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
        return CGImageDestinationFinalize(dest) ? out : nil
    }
}
