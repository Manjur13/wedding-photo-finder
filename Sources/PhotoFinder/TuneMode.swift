import Foundation
import AppKit

/// Developer test mode for tuning the "How strict" default.
///
///   PhotoFinder --tune <reference photo> <photos folder> [face number] [contact sheet .png]
///
/// Prints every photo's distance to the chosen face (lower = more similar) and writes a
/// contact sheet of the best-matching face in each photo, sorted by distance.
enum TuneMode {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--tune") else { return }
        let rest = Array(args[(i + 1)...])
        guard rest.count >= 2 else {
            print("usage: PhotoFinder --tune <reference photo> <photos folder> [face number] [sheet.png]")
            exit(1)
        }
        run(ref: URL(fileURLWithPath: rest[0]),
            folder: URL(fileURLWithPath: rest[1]),
            faceIndex: rest.count > 2 ? Int(rest[2]) : nil,
            sheet: URL(fileURLWithPath: rest.count > 3 ? rest[3] : "tune-sheet.png"))
        exit(0)
    }

    static func run(ref: URL, folder: URL, faceIndex: Int?, sheet: URL) {
        var refFaces = FaceEngine.analyzeReference(ref)
        // PF_SIMULATE_SCREENSHOT=<margin>,<pixels>: pretend the user screenshotted just the first face
        // (tight crop at <margin> × the face box, scaled to <pixels>) and pasted it.
        if let sim = ProcessInfo.processInfo.environment["PF_SIMULATE_SCREENSHOT"]?.split(separator: ","), sim.count == 2,
           let margin = Double(sim[0]), let px = Int(sim[1]),
           let full = FaceEngine.loadImage(ref, maxPixel: 4000),
           let face = FaceEngine.detectFaces(in: full, minSide: 24).first,
           let tight = FaceEngine.crop(full, face: face, margin: CGFloat(margin), align: false) {
            let shot = URL(fileURLWithPath: "simulated-screenshot.png")
            try? NSBitmapImageRep(cgImage: tight).representation(using: .png, properties: [:])?.write(to: shot)
            let small = FaceEngine.loadImage(shot, maxPixel: px) ?? tight
            refFaces = FaceEngine.analyzeReference(image: small, allowWholeImage: true)
            print("Simulated screenshot \(small.width)x\(small.height) px → \(refFaces.count) face(s)")
        }
        print("Reference has \(refFaces.count) face(s), numbered left to right from 0.")
        guard !refFaces.isEmpty else { return }
        if refFaces.count > 1 && faceIndex == nil {
            print("Pass a face number. Saving the faces to ref-faces.png so you can see which is which.")
            writeSheet(refFaces.enumerated().map { ($0.element.thumb, "face \($0.offset)") }, to: URL(fileURLWithPath: "ref-faces.png"))
            return
        }
        let target = refFaces[min(faceIndex ?? 0, refFaces.count - 1)].vector

        let files = FaceEngine.listImages(in: folder)
        let rootPath = folder.standardizedFileURL.path
        let noCache = ProcessInfo.processInfo.environment["PF_NOCACHE"] != nil
        var cache = noCache ? [:] : IndexCache.load(root: folder)
        print("Analyzing \(files.count) photos…")

        var faces = [[DetectedFace]](repeating: [], count: files.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: files.count) { idx in
            let f = files[idx]
            let key = IndexCache.key(f.url, rootPath: rootPath)
            lock.lock(); let hit = cache[key]; lock.unlock()
            let result: [DetectedFace]
            if let hit, hit.m == f.modified {
                result = hit.faces
            } else {
                result = FaceEngine.analyzeFile(f.url)
                lock.lock(); cache[key] = CachedPhoto(modified: f.modified, faces: result); lock.unlock()
            }
            lock.lock(); faces[idx] = result; lock.unlock()
        }
        if !noCache { IndexCache.save(cache, root: folder) }

        struct Row { let url: URL; let dist: Float; let box: CGRect; let faceCount: Int }
        var rows: [Row] = []
        for (idx, f) in files.enumerated() {
            guard let best = faces[idx].min(by: { FaceEngine.distance($0.vector, target) < FaceEngine.distance($1.vector, target) }) else { continue }
            rows.append(Row(url: f.url, dist: FaceEngine.distance(best.vector, target), box: best.box, faceCount: faces[idx].count))
        }
        rows.sort { $0.dist < $1.dist }

        let noFace = files.count - rows.count
        print("Photos with faces: \(rows.count), without faces: \(noFace)")
        for r in rows { print(String(format: "%.3f  faces=%2d  %@", r.dist, r.faceCount, r.url.lastPathComponent)) }

        let tiles: [(CGImage, String)] = rows.prefix(300).compactMap { r in
            guard let img = FaceEngine.loadImage(r.url, maxPixel: FaceEngine.analysisMaxPixel),
                  let crop = cropBox(img, r.box) else { return nil }
            return (crop, String(format: "%.3f %@", r.dist, r.url.deletingPathExtension().lastPathComponent))
        }
        writeSheet(tiles, to: sheet)
        print("Contact sheet: \(sheet.path)")
    }

    static func cropBox(_ img: CGImage, _ b: CGRect) -> CGImage? {
        let w = CGFloat(img.width), h = CGFloat(img.height)
        let side = max(b.width * w, b.height * h) * 1.5
        let cx = b.midX * w, cy = (1 - b.midY) * h   // CGImage cropping uses top-left origin
        let rect = CGRect(x: cx - side / 2, y: cy - side / 2, width: side, height: side)
            .intersection(CGRect(x: 0, y: 0, width: w, height: h))
        return img.cropping(to: rect.integral)
    }

    static func writeSheet(_ tiles: [(CGImage, String)], to url: URL) {
        guard !tiles.isEmpty else { return }
        let tile = 150, label = 18, cols = 10
        let rows = (tiles.count + cols - 1) / cols
        let width = cols * tile, height = rows * (tile + label)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.black]
        for (i, t) in tiles.enumerated() {
            let col = i % cols, row = i / cols
            let x = col * tile
            let yTop = height - row * (tile + label)
            ctx.cgContext.draw(t.0, in: CGRect(x: x + 2, y: yTop - tile + 2, width: tile - 4, height: tile - 4))
            (t.1 as NSString).draw(in: NSRect(x: x + 2, y: yTop - tile - label, width: tile - 4, height: label), withAttributes: attrs)
        }
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// Developer test: PhotoFinder --export-test <out dir> <photo> <photo> … writes test-album.pdf and test.zip.
enum ExportTest {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--export-test"), args.count > i + 2 else { return }
        let out = URL(fileURLWithPath: args[i + 1])
        let photos = args[(i + 2)...].map { URL(fileURLWithPath: $0) }
        let face = FaceEngine.analyzeReference(photos[0]).first?.thumb
        let cancel = ExportCancel()
        var t = Date()
        do {
            try AlbumMaker.makePDF(photos, to: out.appendingPathComponent("test-album.pdf"),
                                   options: AlbumOptions(style: AlbumStyle(rawValue: ProcessInfo.processInfo.environment["PF_STYLE"] ?? "") ?? .blush, bride: "Sara", groom: "Adam", date: "12 December 2026", place: "The Grand Palace", madeFor: "Ayesha", highQuality: false, bismillah: true),
                                   coverFace: face, cancel: cancel) { n in print("album \(n)/\(photos.count)") }
            print("album done in \(Int(-t.timeIntervalSinceNow)) s"); t = Date()
            try AlbumMaker.makeZip(photos, to: out.appendingPathComponent("test.zip"), folderName: "Ayesha - Wedding Photos",
                                   cancel: cancel) { n in print("zip \(n)/\(photos.count)") }
            print("zip done in \(Int(-t.timeIntervalSinceNow)) s")
        } catch { print("FAILED: \(error)") }
        exit(0)
    }
}

/// Developer test: PhotoFinder --enhance-test <out dir> <photo> … writes before/after JPEGs side by side.
enum EnhanceTest {
    static func runIfRequested() {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--enhance-test"), args.count > i + 2 else { return }
        let out = URL(fileURLWithPath: args[i + 1])
        if ProcessInfo.processInfo.environment["PF_FULL"] != nil {
            for path in args[(i + 2)...] {
                let t = Date()
                let f = PhotoEnhancer.enhancedFile(for: URL(fileURLWithPath: path))
                print("full-size: \(f?.lastPathComponent ?? "FAILED") in \(Int(-t.timeIntervalSinceNow * 1000)) ms")
            }
            exit(0)
        }
        for path in args[(i + 2)...] {
            let url = URL(fileURLWithPath: path)
            guard let cg = FaceEngine.loadImage(url, maxPixel: 1600) else { continue }
            let t = Date()
            let e = PhotoEnhancer.enhance(cg)
            print("\(url.lastPathComponent): \(cg.width)x\(cg.height) → \(e.width)x\(e.height) in \(Int(-t.timeIntervalSinceNow * 1000)) ms")
            // side by side
            let h = 900, w1 = cg.width * h / cg.height, w2 = e.width * h / e.height
            let ctx = CGContext(data: nil, width: w1 + w2 + 20, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            ctx.setFillColor(gray: 0.15, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w1 + w2 + 20, height: h))
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: w1, height: h))
            ctx.draw(e, in: CGRect(x: w1 + 20, y: 0, width: w2, height: h))
            let dest = CGImageDestinationCreateWithURL(out.appendingPathComponent("ba-" + url.deletingPathExtension().lastPathComponent + ".jpg") as CFURL,
                                                       "public.jpeg" as CFString, 1, nil)!
            CGImageDestinationAddImage(dest, ctx.makeImage()!, nil); CGImageDestinationFinalize(dest)
        }
        exit(0)
    }
}
