import Foundation
import AppKit
import ImageIO
import UniformTypeIdentifiers

/// Lets a running export be stopped from the UI.
final class ExportCancel: @unchecked Sendable {
    private let lock = NSLock()
    private var _cancelled = false
    private var _process: Process?

    var isCancelled: Bool { lock.lock(); defer { lock.unlock() }; return _cancelled }

    func cancel() {
        lock.lock(); _cancelled = true; let p = _process; lock.unlock()
        if let p, p.isRunning { p.terminate() }
    }

    fileprivate func attach(_ p: Process) { lock.lock(); _process = p; lock.unlock() }
}

enum AlbumStyle: String, Sendable, CaseIterable, Identifiable {
    case blush = "Blush Floral"
    case royal = "Indian Royal"
    case classic = "Classic Ivory"
    var id: String { rawValue }
}

struct AlbumOptions: Sendable {
    var style: AlbumStyle = .royal
    var bride: String
    var groom: String
    var date: String          // as the user typed it, e.g. "14 February 2026"
    var place: String
    var madeFor: String       // the guest this album is for, e.g. "Ayesha" (optional)
    var highQuality: Bool
    var groomFirst = true      // invitation order: groom "with" bride
    var bismillah = false
    var enhance = true         // automatic photographer-style touch-up

    var orderedNames: (String, String) {
        let b = bride.trimmingCharacters(in: .whitespaces), g = groom.trimmingCharacters(in: .whitespaces)
        return groomFirst ? (g, b) : (b, g)
    }
    var orderedInitials: (String, String) {
        let (x, y) = orderedNames
        return (String(x.prefix(1)).uppercased(), String(y.prefix(1)).uppercased())
    }

    var coupleNames: String {
        let (x, y) = orderedNames
        return [x, y].filter { !$0.isEmpty }.joined(separator: " & ")
    }
    var initials: (String, String) { orderedInitials }
}

enum ExportError: LocalizedError {
    case cancelled, failed(String)
    var errorDescription: String? {
        switch self {
        case .cancelled: return "Cancelled"
        case .failed(let s): return s
        }
    }
}

enum AlbumMaker {
    /// Camera file names are numbered in shooting order, so sorting by path gives the wedding in order.
    /// Also drops photos that can't be found any more (for example, the pendrive was unplugged).
    static func albumOrder(_ urls: [URL]) -> [URL] {
        urls.filter { FileManager.default.isReadableFile(atPath: $0.path) }.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
    }

    /// Renders just the cover page (same drawing code as the album) for the live preview.
    static func renderCover(options: AlbumOptions, photo: CGImage?) -> NSImage? {
        let data = NSMutableData()
        var box = CGRect(origin: .zero, size: page)
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &box, nil) else { return nil }
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        switch options.style {
        case .blush: Blush.cover(ctx, options: options, photo: photo)
        case .royal: Royal.cover(ctx, options: options, photo: photo)
        case .classic: drawCover(ctx, options: options, photo: photo)
        }
        ctx.closePDF()
        NSGraphicsContext.current = previous
        return NSImage(data: data as Data)
    }

    /// The cover photo, prepared the same way as in the album.
    static func coverImage(_ url: URL, enhance: Bool) -> CGImage? {
        jpegImage(url, maxPixel: 1400, quality: 0.85, enhance: enhance)
    }

    /// The photo used on the cover: the first upright (portrait) photo, which fits the arch best.
    static func coverURL(_ urls: [URL]) -> URL? {
        let ordered = albumOrder(urls)
        return ordered.first { aspectRatio(of: $0) < 0.95 } ?? ordered.first
    }

    // MARK: - ZIP

    static func makeZip(_ urls: [URL], to dest: URL, folderName: String,
                        cancel: ExportCancel, progress: @escaping @Sendable (Int) -> Void) throws {
        let fm = FileManager.default
        let work = fm.temporaryDirectory.appendingPathComponent("PhotoFinder-zip-\(UUID().uuidString)")
        let inner = work.appendingPathComponent(folderName)
        try fm.createDirectory(at: inner, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: work) }

        // Links instead of copies: zip reads the photos straight from the pendrive.
        let ordered = albumOrder(urls)
        guard !ordered.isEmpty else { throw ExportError.failed("The photos can't be found — is the pendrive plugged in?") }
        var used: Set<String> = []
        for src in ordered {
            var name = src.lastPathComponent
            var i = 2
            while used.contains(name.lowercased()) {
                name = "\(src.deletingPathExtension().lastPathComponent) (\(i)).\(src.pathExtension)"
                i += 1
            }
            used.insert(name.lowercased())
            try fm.createSymbolicLink(at: inner.appendingPathComponent(name), withDestinationURL: src)
        }

        let tmpZip = work.appendingPathComponent("out.zip")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        // -0: photos are already compressed, so just store them (much faster). -dc: print a running count.
        p.arguments = ["-0", "-r", "-dc", tmpZip.path, folderName]
        p.currentDirectoryURL = work
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = FileHandle.nullDevice
        cancel.attach(p)
        try p.run()

        var buffer = ""
        while case let data = pipe.fileHandleForReading.availableData, !data.isEmpty {
            buffer += String(decoding: data, as: UTF8.self)
            // Lines look like "  12/ 17 adding: …"
            while let nl = buffer.firstIndex(of: "\n") {
                let line = buffer[..<nl]
                buffer = String(buffer[buffer.index(after: nl)...])
                if let slash = line.firstIndex(of: "/"),
                   let done = Int(line[..<slash].trimmingCharacters(in: .whitespaces)),
                   line.contains("adding") {
                    progress(min(done + 1, ordered.count))
                }
            }
        }
        p.waitUntilExit()
        if cancel.isCancelled { throw ExportError.cancelled }
        guard p.terminationStatus == 0 else { throw ExportError.failed("zip stopped with error \(p.terminationStatus)") }
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.moveItem(at: tmpZip, to: dest)
    }

    // MARK: - PDF album
    //
    // Fine-art album style: ivory pages, lots of white space, one to three photos per page in varied
    // layouts, classic serif type with a script ampersand, a monogram of the couple's initials, gold accents.

    static let page = CGSize(width: 842, height: 595)      // landscape album
    static let paper = CGColor(red: 0.984, green: 0.973, blue: 0.957, alpha: 1)
    static let goldCG = CGColor(red: 0.72, green: 0.58, blue: 0.36, alpha: 1)
    static let gold = NSColor(calibratedRed: 0.72, green: 0.58, blue: 0.36, alpha: 1)
    static let ink = NSColor(calibratedRed: 0.20, green: 0.17, blue: 0.16, alpha: 1)
    static let soft = NSColor(calibratedRed: 0.45, green: 0.41, blue: 0.38, alpha: 1)

    /// Short lines for the text pages (written for this app).
    static let quotes = [
        "Some moments are too beautiful\nto keep to ourselves.",
        "Two hearts, one story —\nand you were part of it.",
        "Every smile in these pages\nis a memory we will keep forever.",
        "Love, laughter,\nand all of you.",
        "The best day,\nwith the best people.",
    ]

    struct Photo { let url: URL; let aspect: CGFloat; var portrait: Bool { aspect < 0.95 } }

    enum Layout {
        case fullBleed(Photo), single(Photo), landscapePair(Photo, Photo)
        case portraitPair(Photo, Photo), triptych(Photo, Photo, Photo), bigPlusTwo(Photo, Photo, Photo)
        case withQuote(Photo, String)
        case mixedPair(Photo, Photo)          // one upright + one wide photo, in either order
        var photos: [Photo] {
            switch self {
            case .mixedPair(let a, let b): return [a, b]
            case .fullBleed(let a), .single(let a), .withQuote(let a, _): return [a]
            case .landscapePair(let a, let b), .portraitPair(let a, let b): return [a, b]
            case .triptych(let a, let b, let c), .bigPlusTwo(let a, let b, let c): return [a, b, c]
            }
        }
    }

    static func makePDF(_ urls: [URL], to dest: URL, options: AlbumOptions, coverFace: CGImage?,
                        cancel: ExportCancel, progress: @escaping @Sendable (Int) -> Void) throws {
        let ordered = albumOrder(urls)
        guard !ordered.isEmpty else { throw ExportError.failed("The photos can't be found — is the pendrive plugged in?") }
        let maxPixel = options.highQuality ? 3000 : 1800
        let quality = options.highQuality ? 0.88 : 0.78

        let photos = ordered.map { Photo(url: $0, aspect: aspectRatio(of: $0)) }
        let layouts = plan(photos)

        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("album-\(UUID().uuidString).pdf")
        var box = CGRect(origin: .zero, size: page)
        let title = options.coupleNames.isEmpty ? "Our Wedding" : options.coupleNames
        let info: [CFString: Any] = [kCGPDFContextTitle: "\(title) — Wedding Album", kCGPDFContextCreator: "Wedding Photo Finder"]
        guard let ctx = CGContext(tmp as CFURL, mediaBox: &box, info as CFDictionary) else {
            throw ExportError.failed("Couldn't create the PDF file")
        }
        let previous = NSGraphicsContext.current
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        defer { NSGraphicsContext.current = previous }

        let coverPhoto = photos.first(where: \.portrait) ?? photos[0]
        let royal = options.style == .royal, blush = options.style == .blush
        let enhance = options.enhance
        let coverImage = jpegImage(coverPhoto.url, maxPixel: 1400, quality: 0.85, enhance: enhance)
        if blush {
            Blush.cover(ctx, options: options, photo: coverImage)
            Blush.dedication(ctx, options: options, face: coverFace)
        } else if royal {
            Royal.cover(ctx, options: options, photo: coverImage)
            Royal.dedication(ctx, options: options, face: coverFace)
        } else {
            drawCover(ctx, options: options, photo: coverImage)
            drawDedication(ctx, options: options, face: coverFace)
        }

        var done = 0
        for (n, layout) in layouts.enumerated() {
            if cancel.isCancelled { ctx.closePDF(); try? FileManager.default.removeItem(at: tmp); throw ExportError.cancelled }
            autoreleasepool {
                let imgs = layout.photos.map { jpegImage($0.url, maxPixel: maxPixel, quality: quality, enhance: enhance) }
                if blush { Blush.layout(ctx, layout, images: imgs, pageNumber: n + 1, options: options) }
                else if royal { Royal.layout(ctx, layout, images: imgs, pageNumber: n + 1, options: options) }
                else { drawLayout(ctx, layout, images: imgs, pageNumber: n + 1, options: options) }
            }
            done += layout.photos.count
            progress(done)
        }
        if blush { Blush.closing(ctx, options: options) }
        else if royal { Royal.closing(ctx, options: options) } else { drawClosing(ctx, options: options) }
        ctx.closePDF()

        let fm = FileManager.default
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.moveItem(at: tmp, to: dest)
    }

    /// Width / height as the photo will be shown (EXIF rotation applied), read from the header only.
    static func aspectRatio(of url: URL) -> CGFloat {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let p = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = p[kCGImagePropertyPixelWidth] as? CGFloat, let h = p[kCGImagePropertyPixelHeight] as? CGFloat,
              w > 0, h > 0 else { return 1.5 }
        let o = p[kCGImagePropertyOrientation] as? Int ?? 1
        return o >= 5 ? h / w : w / h
    }

    /// Picks a varied sequence of page layouts, keeping the photos in order.
    static func plan(_ photos: [Photo]) -> [Layout] {
        var out: [Layout] = []
        var i = 0, k = 0, q = 0, wide = 0
        func at(_ j: Int) -> Photo? { photos.indices.contains(j) ? photos[j] : nil }
        while i < photos.count {
            let a = photos[i], b = at(i + 1), c = at(i + 2)
            if a.portrait {
                if let b, let c, b.portrait, c.portrait, k % 3 == 0 {
                    out.append(.triptych(a, b, c)); i += 3
                } else if let b, let c, !b.portrait, !c.portrait {
                    out.append(.bigPlusTwo(a, b, c)); i += 3
                } else if let b, b.portrait {
                    out.append(.portraitPair(a, b)); i += 2
                } else if q < quotes.count, k % 3 == 1 {
                    out.append(.withQuote(a, quotes[q])); q += 1; i += 1
                } else if let b, !b.portrait, k % 3 != 2 {
                    out.append(.mixedPair(a, b)); i += 2
                } else {
                    out.append(.single(a)); i += 1
                }
            } else {
                wide += 1
                if wide % 3 == 1 {
                    out.append(.fullBleed(a)); i += 1
                } else if let b, !b.portrait {
                    out.append(.landscapePair(a, b)); i += 2; wide += 1
                } else if let b, b.portrait {
                    out.append(.mixedPair(a, b)); i += 2
                } else {
                    out.append(.single(a)); i += 1
                }
            }
            k += 1
        }
        return out
    }

    /// Downscaled, upright photo as a JPEG-backed image, so the PDF stores it compressed.
    static func jpegImage(_ url: URL, maxPixel: Int, quality: Double, enhance: Bool = false) -> CGImage? {
        guard var cg = FaceEngine.loadImage(url, maxPixel: maxPixel) else { return nil }
        if enhance { cg = PhotoEnhancer.enhance(cg) }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return cg }
        CGImageDestinationAddImage(dest, cg, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(dest), let provider = CGDataProvider(data: data) else { return cg }
        return CGImage(jpegDataProviderSource: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) ?? cg
    }

    // MARK: Type

    static func font(_ name: String, _ size: CGFloat, fallback: () -> NSFont) -> NSFont {
        NSFont(name: name, size: size) ?? fallback()
    }
    static func didot(_ s: CGFloat) -> NSFont { font("Didot", s) { .systemFont(ofSize: s) } }
    static func script(_ s: CGFloat) -> NSFont { font("SnellRoundhand", s) { didot(s) } }
    static func italic(_ s: CGFloat) -> NSFont { font("Baskerville-Italic", s) { didot(s) } }
    static func caps(_ s: CGFloat) -> NSFont { font("AvenirNext-Medium", s) { .systemFont(ofSize: s, weight: .medium) } }

    @discardableResult
    static func text(_ s: String, _ font: NSFont, _ color: NSColor, centerX: CGFloat, top: CGFloat,
                             kern: CGFloat = 0, width: CGFloat = 420, lineSpacing: CGFloat = 4,
                             align: NSTextAlignment = .center) -> CGFloat {
        let para = NSMutableParagraphStyle()
        para.alignment = align
        para.lineSpacing = lineSpacing
        let attr = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: color, .kern: kern, .paragraphStyle: para])
        let h = ceil(attr.boundingRect(with: CGSize(width: width, height: 1000), options: [.usesLineFragmentOrigin]).height)
        attr.draw(with: CGRect(x: centerX - width / 2, y: top - h, width: width, height: h), options: [.usesLineFragmentOrigin])
        return top - h     // bottom of the text
    }

    /// Thin gold line — small diamond — thin gold line.
    static func ornament(_ ctx: CGContext, centerX: CGFloat, y: CGFloat, half: CGFloat = 56) {
        ctx.saveGState()
        ctx.setStrokeColor(goldCG)
        ctx.setLineWidth(0.6)
        ctx.strokeLineSegments(between: [CGPoint(x: centerX - half, y: y), CGPoint(x: centerX - 9, y: y),
                                         CGPoint(x: centerX + 9, y: y), CGPoint(x: centerX + half, y: y)])
        ctx.setFillColor(goldCG)
        let d: CGFloat = 3.2
        ctx.move(to: CGPoint(x: centerX, y: y + d)); ctx.addLine(to: CGPoint(x: centerX + d, y: y))
        ctx.addLine(to: CGPoint(x: centerX, y: y - d)); ctx.addLine(to: CGPoint(x: centerX - d, y: y))
        ctx.closePath(); ctx.fillPath()
        ctx.restoreGState()
    }

    static func monogram(_ ctx: CGContext, options: AlbumOptions, center: CGPoint, size: CGFloat) {
        let (a, b) = options.initials
        ctx.saveGState()
        ctx.setStrokeColor(goldCG)
        ctx.setLineWidth(0.7)
        ctx.strokeEllipse(in: CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size))
        ctx.setLineWidth(0.4)
        ctx.strokeEllipse(in: CGRect(x: center.x - size / 2 + 4, y: center.y - size / 2 + 4, width: size - 8, height: size - 8))
        if !a.isEmpty && !b.isEmpty {
            // Thin slanted divider between the initials
            ctx.setLineWidth(0.6)
            ctx.strokeLineSegments(between: [CGPoint(x: center.x + size * 0.07, y: center.y + size * 0.24),
                                             CGPoint(x: center.x - size * 0.07, y: center.y - size * 0.24)])
        }
        ctx.restoreGState()
        let f = didot(size * 0.34)
        if !a.isEmpty && !b.isEmpty {
            text(a, f, ink, centerX: center.x - size * 0.17, top: center.y + size * 0.2, width: size * 0.4)
            text(b, f, ink, centerX: center.x + size * 0.17, top: center.y + size * 0.2, width: size * 0.4)
        } else {
            text(a + b, f, ink, centerX: center.x, top: center.y + size * 0.2, width: size)
        }
    }

    // MARK: Pages

    static func beginPage(_ ctx: CGContext) {
        let box = CGRect(origin: .zero, size: page)
        ctx.beginPDFPage([kCGPDFContextMediaBox: box] as CFDictionary)
        ctx.setFillColor(paper)
        ctx.fill(box)
    }

    static func archPath(_ r: CGRect) -> CGPath {
        let p = CGMutablePath()
        let radius = r.width / 2
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY - radius))
        p.addArc(center: CGPoint(x: r.midX, y: r.maxY - radius), radius: radius, startAngle: .pi, endAngle: 0, clockwise: true)
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }

    static func drawCover(_ ctx: CGContext, options: AlbumOptions, photo: CGImage?) {
        beginPage(ctx)
        // Double gold frame
        ctx.setStrokeColor(goldCG)
        ctx.setLineWidth(0.8)
        ctx.stroke(CGRect(origin: .zero, size: page).insetBy(dx: 22, dy: 22))
        ctx.setLineWidth(0.4)
        ctx.stroke(CGRect(origin: .zero, size: page).insetBy(dx: 27, dy: 27))

        // Arch photo on the left
        let arch = CGRect(x: 78, y: 70, width: 290, height: 455)
        if let photo {
            ctx.saveGState()
            ctx.addPath(archPath(arch.insetBy(dx: -7, dy: -7)))
            ctx.setStrokeColor(goldCG); ctx.setLineWidth(0.6); ctx.strokePath()
            ctx.addPath(archPath(arch)); ctx.clip()
            ctx.draw(photo, in: fill(photo, into: arch, topBias: 0.25))
            ctx.restoreGState()
        }

        // Names on the right
        let cx: CGFloat = photo == nil ? page.width / 2 : 600
        var y: CGFloat = 430
        y = text("THE WEDDING OF", caps(9.5), gold, centerX: cx, top: y, kern: 4.5)
        y -= 26
        let bride = options.bride.trimmingCharacters(in: .whitespaces)
        let groom = options.groom.trimmingCharacters(in: .whitespaces)
        if !bride.isEmpty || !groom.isEmpty {
            if !bride.isEmpty { y = text(bride, didot(44), ink, centerX: cx, top: y, width: 380) }
            if !bride.isEmpty && !groom.isEmpty { y = text("&", script(46), gold, centerX: cx, top: y + 6, width: 100) - 4 }
            if !groom.isEmpty { y = text(groom, didot(44), ink, centerX: cx, top: y, width: 380) }
        } else {
            y = text("Our Wedding", didot(44), ink, centerX: cx, top: y, width: 380)
        }
        y -= 24
        ornament(ctx, centerX: cx, y: y)
        y -= 18
        if !options.date.isEmpty { y = text(options.date.uppercased(), caps(10.5), ink, centerX: cx, top: y, kern: 3.5) - 6 }
        if !options.place.isEmpty { y = text(options.place, italic(14), soft, centerX: cx, top: y) }
        ctx.endPDFPage()
    }

    static func drawDedication(_ ctx: CGContext, options: AlbumOptions, face: CGImage?) {
        beginPage(ctx)
        let cx = page.width / 2
        var y: CGFloat = 435
        let who = options.madeFor.trimmingCharacters(in: .whitespaces)
        if let face, !who.isEmpty {
            let d: CGFloat = 92
            let r = CGRect(x: cx - d / 2, y: y - d, width: d, height: d)
            ctx.saveGState()
            ctx.setStrokeColor(goldCG); ctx.setLineWidth(0.7)
            ctx.strokeEllipse(in: r.insetBy(dx: -6, dy: -6))
            ctx.addEllipse(in: r); ctx.clip()
            ctx.draw(face, in: fill(face, into: r, topBias: 0.5))
            ctx.restoreGState()
            y -= d + 34
        } else {
            monogram(ctx, options: options, center: CGPoint(x: cx, y: y - 50), size: 100)
            y -= 100 + 34
        }
        if !who.isEmpty {
            y = text("Specially for", italic(15), soft, centerX: cx, top: y)
            y = text(who, script(40), ink, centerX: cx, top: y + 2, width: 500)
            y -= 16
            ornament(ctx, centerX: cx, y: y)
            y -= 20
            text("These are your moments from our wedding —\nthank you for being there with us.",
                 italic(14), soft, centerX: cx, top: y, width: 460, lineSpacing: 6)
        } else {
            y = text(quotes[0], italic(19), ink, centerX: cx, top: y, width: 460, lineSpacing: 8)
        }
        ctx.endPDFPage()
    }

    static func drawLayout(_ ctx: CGContext, _ layout: Layout, images: [CGImage?], pageNumber: Int, options: AlbumOptions) {
        beginPage(ctx)
        let m: CGFloat = 46, gap: CGFloat = 12
        let area = CGRect(x: m, y: m + 8, width: page.width - m * 2, height: page.height - m * 2 - 8)
        var footer = true

        func put(_ i: Int, _ r: CGRect, fit: Bool = false) {
            guard let img = images[i] else { return }
            ctx.saveGState()
            ctx.clip(to: r)
            ctx.draw(img, in: fit ? aspectFit(img, into: r) : fill(img, into: r, topBias: 0.35))
            ctx.restoreGState()
        }

        switch layout {
        case .fullBleed:
            put(0, CGRect(origin: .zero, size: page))
            footer = false
        case .single(let p):
            let r = aspectFitRect(p.aspect, into: p.portrait ? area.insetBy(dx: 0, dy: 6) : area)
            put(0, r, fit: true)
        case .landscapePair:
            let w = (area.width - gap) / 2, h = w / 1.5
            let y = area.midY - h / 2
            put(0, CGRect(x: area.minX, y: y, width: w, height: h))
            put(1, CGRect(x: area.minX + w + gap, y: y, width: w, height: h))
        case .portraitPair:
            let h = area.height, w = min((area.width - gap) / 2, h * 0.72)
            let x0 = area.midX - w - gap / 2
            put(0, CGRect(x: x0, y: area.minY, width: w, height: h))
            put(1, CGRect(x: x0 + w + gap, y: area.minY, width: w, height: h))
        case .triptych:
            let w = (area.width - gap * 2) / 3
            for i in 0..<3 { put(i, CGRect(x: area.minX + CGFloat(i) * (w + gap), y: area.minY, width: w, height: area.height)) }
        case .bigPlusTwo:
            let lw = area.height * 0.68
            put(0, CGRect(x: area.minX, y: area.minY, width: lw, height: area.height))
            let rw = area.width - lw - gap, rh = (area.height - gap) / 2
            put(1, CGRect(x: area.minX + lw + gap, y: area.minY + rh + gap, width: rw, height: rh))
            put(2, CGRect(x: area.minX + lw + gap, y: area.minY, width: rw, height: rh))
        case .mixedPair(let x, let y):
            // Upright photo full height, wide photo beside it, centred
            let upright = x.portrait ? 0 : 1
            let ph = area.height, pw = ph * 0.68
            let lw = area.width - pw - gap * 2, lh = min(lw / 1.5, ph)
            let total = pw + gap * 2 + lw
            let x0 = area.midX - total / 2
            let pRect = CGRect(x: upright == 0 ? x0 : x0 + lw + gap * 2, y: area.minY, width: pw, height: ph)
            let lRect = CGRect(x: upright == 0 ? x0 + pw + gap * 2 : x0, y: area.minY + (ph - lh) * 0.5, width: lw, height: lh)
            put(upright, pRect)
            put(1 - upright, lRect)
            _ = y
        case .withQuote(let p, let quote):
            let half = (area.width - 30) / 2
            let photoRect = aspectFitRect(p.aspect, into: CGRect(x: area.midX + 15, y: area.minY, width: half, height: area.height))
            put(0, photoRect, fit: true)
            let cx = area.minX + half / 2
            let qa = NSAttributedString(string: quote, attributes: [.font: italic(21)])
            let qh = qa.boundingRect(with: CGSize(width: 330, height: 500), options: [.usesLineFragmentOrigin]).height + 60
            var y = area.midY + qh / 2
            y = text("“", script(54), gold, centerX: cx, top: y + 22, width: 80) + 14
            y = text(quote, italic(21), ink, centerX: cx, top: y, width: 330, lineSpacing: 8)
            ornament(ctx, centerX: cx, y: y - 22, half: 40)
        }

        if footer {
            let (a, b) = options.initials
            let mark = a.isEmpty || b.isEmpty ? "\(pageNumber)" : "\(a) & \(b)   ·   \(pageNumber)"
            text(mark, caps(7.5), soft.withAlphaComponent(0.8), centerX: page.width / 2, top: 30, kern: 2.5)
        }
        ctx.endPDFPage()
    }

    static func drawClosing(_ ctx: CGContext, options: AlbumOptions) {
        beginPage(ctx)
        let cx = page.width / 2
        monogram(ctx, options: options, center: CGPoint(x: cx, y: 400), size: 96)
        var y: CGFloat = 318
        y = text("Thank you for being\npart of our story", italic(24), ink, centerX: cx, top: y, width: 460, lineSpacing: 8)
        y -= 20
        ornament(ctx, centerX: cx, y: y)
        y -= 18
        let names = options.coupleNames
        if !names.isEmpty { y = text(names.uppercased(), caps(10), ink, centerX: cx, top: y, kern: 4) - 4 }
        if !options.date.isEmpty { text(options.date, italic(12.5), soft, centerX: cx, top: y) }
        ctx.endPDFPage()
    }

    // MARK: Geometry

    static func aspectFitRect(_ aspect: CGFloat, into r: CGRect) -> CGRect {
        let k = min(r.width / aspect, r.height)
        let w = k * aspect, h = k
        return CGRect(x: r.midX - w / 2, y: r.midY - h / 2, width: w, height: h)
    }

    static func aspectFit(_ img: CGImage, into r: CGRect) -> CGRect {
        aspectFitRect(CGFloat(img.width) / CGFloat(img.height), into: r)
    }

    /// Fills `r`, cropping the overflow. `topBias` is how much of the overflow is cut from the top:
    /// 0 keeps the very top of the photo, 0.5 centres it. Low values keep faces in view.
    static func fill(_ img: CGImage, into r: CGRect, topBias: CGFloat) -> CGRect {
        let s = CGSize(width: img.width, height: img.height)
        let k = max(r.width / s.width, r.height / s.height)
        let w = s.width * k, h = s.height * k
        let extraY = h - r.height
        // y grows upward: showing the top means pushing the image down by most of the overflow
        let y = r.minY - extraY * (1 - topBias)
        return CGRect(x: r.midX - w / 2, y: y, width: w, height: h)
    }
}

