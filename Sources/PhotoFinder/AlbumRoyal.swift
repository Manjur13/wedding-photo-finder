import AppKit

/// "Indian Royal" album style: deep maroon and antique gold with ivory photo pages.
/// Traditional motifs (jharokha arch, mandala, lotus) are drawn as clean, thin line art
/// so the album feels modern rather than heavy.
enum Royal {
    typealias A = AlbumMaker

    static let maroonTop = CGColor(red: 0.42, green: 0.07, blue: 0.14, alpha: 1)
    static let maroonBottom = CGColor(red: 0.25, green: 0.03, blue: 0.08, alpha: 1)
    static let goldCG = CGColor(red: 0.86, green: 0.69, blue: 0.42, alpha: 1)
    static let gold = NSColor(calibratedRed: 0.86, green: 0.69, blue: 0.42, alpha: 1)
    static let ivoryCG = CGColor(red: 0.985, green: 0.955, blue: 0.905, alpha: 1)
    static let ivory = NSColor(calibratedRed: 0.985, green: 0.955, blue: 0.905, alpha: 1)
    static let ink = NSColor(calibratedRed: 0.30, green: 0.07, blue: 0.11, alpha: 1)
    static let page = CGSize(width: 842, height: 595)

    // MARK: - Backgrounds

    static func maroonPage(_ ctx: CGContext) {
        let box = CGRect(origin: .zero, size: page)
        ctx.beginPDFPage([kCGPDFContextMediaBox: box] as CFDictionary)
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [maroonTop, maroonBottom] as CFArray, locations: [0, 1]) {
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: box.midX, y: box.midY + 60), startRadius: 0,
                                   endCenter: CGPoint(x: box.midX, y: box.midY), endRadius: 560, options: [.drawsAfterEndLocation])
        }
    }

    static func ivoryPage(_ ctx: CGContext) {
        let box = CGRect(origin: .zero, size: page)
        ctx.beginPDFPage([kCGPDFContextMediaBox: box] as CFDictionary)
        ctx.setFillColor(ivoryCG)
        ctx.fill(box)
    }

    /// Double gold frame with small mandala quarters tucked into the corners.
    static func frame(_ ctx: CGContext, inset: CGFloat = 16, alpha: CGFloat = 1) {
        let box = CGRect(origin: .zero, size: page)
        ctx.saveGState()
        ctx.setStrokeColor(goldCG.copy(alpha: alpha)!)
        ctx.setLineWidth(0.9)
        ctx.stroke(box.insetBy(dx: inset, dy: inset))
        ctx.setLineWidth(0.4)
        ctx.stroke(box.insetBy(dx: inset + 4, dy: inset + 4))
        ctx.restoreGState()
        let r: CGFloat = 34
        for (x, y) in [(inset + 4, inset + 4), (page.width - inset - 4, inset + 4),
                       (inset + 4, page.height - inset - 4), (page.width - inset - 4, page.height - inset - 4)] {
            ctx.saveGState()
            ctx.clip(to: box.insetBy(dx: inset + 4, dy: inset + 4))
            mandala(ctx, center: CGPoint(x: x, y: y), radius: r, alpha: 0.75 * alpha, simple: true)
            ctx.restoreGState()
        }
    }

    // MARK: - Motifs

    /// Line-art mandala: rings of petals, dots and circles.
    static func mandala(_ ctx: CGContext, center c: CGPoint, radius r: CGFloat, alpha: CGFloat, simple: Bool = false) {
        ctx.saveGState()
        let col = goldCG.copy(alpha: alpha)!
        ctx.setStrokeColor(col)
        ctx.setFillColor(col)
        ctx.setLineWidth(simple ? 0.5 : 0.6)

        func circle(_ k: CGFloat) {
            ctx.strokeEllipse(in: CGRect(x: c.x - r * k, y: c.y - r * k, width: r * k * 2, height: r * k * 2))
        }
        func petals(_ n: Int, from a: CGFloat, to b: CGFloat, width w: CGFloat, offset: CGFloat = 0) {
            for i in 0..<n {
                let t = CGFloat(i) / CGFloat(n) * .pi * 2 + offset
                let p0 = CGPoint(x: c.x + cos(t) * r * a, y: c.y + sin(t) * r * a)
                let p1 = CGPoint(x: c.x + cos(t) * r * b, y: c.y + sin(t) * r * b)
                let mid = (a + b) / 2 * r
                let side = w * r
                let l = CGPoint(x: c.x + cos(t) * mid + cos(t + .pi / 2) * side, y: c.y + sin(t) * mid + sin(t + .pi / 2) * side)
                let rr = CGPoint(x: c.x + cos(t) * mid - cos(t + .pi / 2) * side, y: c.y + sin(t) * mid - sin(t + .pi / 2) * side)
                ctx.move(to: p0)
                ctx.addQuadCurve(to: p1, control: l)
                ctx.addQuadCurve(to: p0, control: rr)
            }
            ctx.strokePath()
        }
        func dots(_ n: Int, at k: CGFloat, size: CGFloat) {
            for i in 0..<n {
                let t = CGFloat(i) / CGFloat(n) * .pi * 2
                let p = CGPoint(x: c.x + cos(t) * r * k, y: c.y + sin(t) * r * k)
                ctx.fillEllipse(in: CGRect(x: p.x - size / 2, y: p.y - size / 2, width: size, height: size))
            }
        }

        circle(0.16)
        petals(8, from: 0.16, to: 0.36, width: 0.07)
        circle(0.40)
        petals(16, from: 0.40, to: 0.70, width: 0.075)
        if !simple {
            petals(16, from: 0.44, to: 0.62, width: 0.045, offset: .pi / 16)
        }
        circle(0.74)
        dots(simple ? 24 : 48, at: 0.80, size: simple ? 1.1 : 1.6)
        petals(simple ? 12 : 24, from: 0.84, to: 1.0, width: 0.05, offset: .pi / 24)
        ctx.restoreGState()
    }

    /// Mughal "jharokha" window: straight sides and a pointed (ogee-style) top.
    static func jharokha(_ r: CGRect) -> CGPath {
        let p = CGMutablePath()
        let spring = r.maxY - r.width * 0.62
        p.move(to: CGPoint(x: r.minX, y: r.minY))
        p.addLine(to: CGPoint(x: r.minX, y: spring))
        p.addCurve(to: CGPoint(x: r.midX, y: r.maxY),
                   control1: CGPoint(x: r.minX, y: spring + r.width * 0.42),
                   control2: CGPoint(x: r.midX - r.width * 0.10, y: r.maxY - r.width * 0.16))
        p.addCurve(to: CGPoint(x: r.maxX, y: spring),
                   control1: CGPoint(x: r.midX + r.width * 0.10, y: r.maxY - r.width * 0.16),
                   control2: CGPoint(x: r.maxX, y: spring + r.width * 0.42))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.closeSubpath()
        return p
    }

    /// Photo inside a jharokha with a double gold outline and a small finial on top.
    static func archPhoto(_ ctx: CGContext, _ img: CGImage?, in r: CGRect) {
        ctx.saveGState()
        ctx.setStrokeColor(goldCG)
        ctx.setLineWidth(0.9)
        ctx.addPath(jharokha(r.insetBy(dx: -9, dy: -9)))
        ctx.strokePath()
        ctx.setLineWidth(0.45)
        ctx.addPath(jharokha(r.insetBy(dx: -4, dy: -4)))
        ctx.strokePath()
        // finial: a short stem with a small bud
        let top = CGPoint(x: r.midX, y: r.maxY + 9)
        ctx.setLineWidth(0.7)
        ctx.strokeLineSegments(between: [top, CGPoint(x: top.x, y: top.y + 10)])
        ctx.setFillColor(goldCG)
        ctx.fillEllipse(in: CGRect(x: top.x - 2.2, y: top.y + 10, width: 4.4, height: 4.4))
        ctx.restoreGState()
        if let img {
            ctx.saveGState()
            ctx.addPath(jharokha(r))
            ctx.clip()
            ctx.draw(img, in: A.fill(img, into: r, topBias: 0.2))
            ctx.restoreGState()
        }
    }

    /// Small line-art lotus.
    static func lotus(_ ctx: CGContext, center c: CGPoint, size s: CGFloat, color: CGColor = goldCG) {
        ctx.saveGState()
        ctx.setStrokeColor(color)
        ctx.setLineWidth(0.7)
        func petal(_ angle: CGFloat, _ len: CGFloat, _ w: CGFloat) {
            let tip = CGPoint(x: c.x + sin(angle) * len, y: c.y + cos(angle) * len)
            let n = CGPoint(x: cos(angle) * w, y: -sin(angle) * w)
            let mid = CGPoint(x: c.x + sin(angle) * len * 0.55, y: c.y + cos(angle) * len * 0.55)
            ctx.move(to: c)
            ctx.addQuadCurve(to: tip, control: CGPoint(x: mid.x + n.x, y: mid.y + n.y))
            ctx.addQuadCurve(to: c, control: CGPoint(x: mid.x - n.x, y: mid.y - n.y))
        }
        petal(0, s, s * 0.32)
        petal(-0.62, s * 0.85, s * 0.26)
        petal(0.62, s * 0.85, s * 0.26)
        petal(-1.2, s * 0.62, s * 0.2)
        petal(1.2, s * 0.62, s * 0.2)
        ctx.strokePath()
        ctx.move(to: CGPoint(x: c.x - s * 0.9, y: c.y))
        ctx.addQuadCurve(to: CGPoint(x: c.x + s * 0.9, y: c.y), control: CGPoint(x: c.x, y: c.y - s * 0.28))
        ctx.strokePath()
        ctx.restoreGState()
    }

    /// Gold line — lotus — gold line.
    static func divider(_ ctx: CGContext, centerX: CGFloat, y: CGFloat, half: CGFloat = 70) {
        ctx.saveGState()
        ctx.setStrokeColor(goldCG)
        ctx.setLineWidth(0.6)
        ctx.strokeLineSegments(between: [CGPoint(x: centerX - half, y: y + 2), CGPoint(x: centerX - 16, y: y + 2),
                                         CGPoint(x: centerX + 16, y: y + 2), CGPoint(x: centerX + half, y: y + 2)])
        ctx.setFillColor(goldCG)
        for dx in [-half - 4, half + 4] {
            ctx.fillEllipse(in: CGRect(x: centerX + dx - 1.5, y: y + 0.5, width: 3, height: 3))
        }
        ctx.restoreGState()
        lotus(ctx, center: CGPoint(x: centerX, y: y - 3), size: 11)
    }

    static func monogram(_ ctx: CGContext, options: AlbumOptions, center: CGPoint, size: CGFloat, color: NSColor) {
        let (a, b) = options.initials
        let f = A.didot(size * 0.36)
        if !a.isEmpty && !b.isEmpty {
            A.text(a, f, color, centerX: center.x - size * 0.2, top: center.y + size * 0.22, width: size * 0.5)
            A.text("&", A.script(size * 0.28), gold, centerX: center.x, top: center.y + size * 0.08, width: size * 0.3)
            A.text(b, f, color, centerX: center.x + size * 0.2, top: center.y + size * 0.22, width: size * 0.5)
        } else {
            A.text(a + b, f, color, centerX: center.x, top: center.y + size * 0.22, width: size)
        }
    }

    // MARK: - Pages

    static func cover(_ ctx: CGContext, options: AlbumOptions, photo: CGImage?) {
        maroonPage(ctx)
        // Large faint mandala behind the names
        let cx: CGFloat = photo == nil ? page.width / 2 : 590
        mandala(ctx, center: CGPoint(x: cx, y: page.height / 2), radius: 250, alpha: 0.16)
        frame(ctx)
        if photo != nil {
            archPhoto(ctx, photo, in: CGRect(x: 88, y: 66, width: 270, height: 420))
        }

        var y: CGFloat = 440
        if options.bismillah {
            y = A.text("بِسْمِ ٱللَّٰهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ", Blush.arabic(30), gold, centerX: cx, top: y + 40, width: 300) - 8
        }
        y = A.text("THE WEDDING CELEBRATION OF", A.caps(9), gold, centerX: cx, top: y, kern: 4)
        y -= 26
        let bride = options.bride.trimmingCharacters(in: .whitespaces)
        let groom = options.groom.trimmingCharacters(in: .whitespaces)
        if !bride.isEmpty || !groom.isEmpty {
            if !bride.isEmpty { y = A.text(bride, A.didot(48), ivory, centerX: cx, top: y, width: 400) }
            if !bride.isEmpty && !groom.isEmpty { y = A.text("&", A.script(50), gold, centerX: cx, top: y + 8, width: 100) - 6 }
            if !groom.isEmpty { y = A.text(groom, A.didot(48), ivory, centerX: cx, top: y, width: 400) }
        } else {
            y = A.text("Our Wedding", A.didot(48), ivory, centerX: cx, top: y, width: 400)
        }
        y -= 30
        divider(ctx, centerX: cx, y: y)
        y -= 26
        if !options.date.isEmpty {
            y = A.text(options.date.uppercased(), A.caps(10.5), gold, centerX: cx, top: y, kern: 3.5) - 6
        }
        if !options.place.isEmpty {
            A.text(options.place, A.italic(14), ivory.withAlphaComponent(0.85), centerX: cx, top: y)
        }
        ctx.endPDFPage()
    }

    static func dedication(_ ctx: CGContext, options: AlbumOptions, face: CGImage?) {
        maroonPage(ctx)
        frame(ctx, alpha: 0.8)
        let cx = page.width / 2
        let who = options.madeFor.trimmingCharacters(in: .whitespaces)
        let ringCenter = CGPoint(x: cx, y: 382)
        mandala(ctx, center: ringCenter, radius: 96, alpha: 0.7)
        if let face, !who.isEmpty {
            let d: CGFloat = 104
            let r = CGRect(x: ringCenter.x - d / 2, y: ringCenter.y - d / 2, width: d, height: d)
            ctx.saveGState()
            ctx.setFillColor(maroonBottom)
            ctx.fillEllipse(in: r.insetBy(dx: -4, dy: -4))
            ctx.addEllipse(in: r); ctx.clip()
            ctx.draw(face, in: A.fill(face, into: r, topBias: 0.5))
            ctx.restoreGState()
            ctx.setStrokeColor(goldCG); ctx.setLineWidth(1)
            ctx.strokeEllipse(in: r)
        } else {
            ctx.setFillColor(maroonTop)
            ctx.fillEllipse(in: CGRect(x: ringCenter.x - 30, y: ringCenter.y - 30, width: 60, height: 60))
            monogram(ctx, options: options, center: ringCenter, size: 70, color: ivory)
        }
        var y: CGFloat = 260
        if !who.isEmpty {
            y = A.text("Specially for", A.italic(15), ivory.withAlphaComponent(0.8), centerX: cx, top: y)
            y = A.text(who, A.script(42), gold, centerX: cx, top: y + 2, width: 520)
            y -= 14
            divider(ctx, centerX: cx, y: y, half: 54)
            y -= 22
            A.text("These are your moments from our wedding —\nthank you for celebrating with us.",
                   A.italic(14), ivory.withAlphaComponent(0.85), centerX: cx, top: y, width: 460, lineSpacing: 6)
        } else {
            A.text(A.quotes[0], A.italic(19), ivory, centerX: cx, top: y, width: 460, lineSpacing: 8)
        }
        ctx.endPDFPage()
    }

    static func layout(_ ctx: CGContext, _ layout: A.Layout, images: [CGImage?], pageNumber: Int, options: AlbumOptions) {
        func put(_ i: Int, _ r: CGRect, fit: Bool = false) {
            guard let img = images[i] else { return }
            ctx.saveGState()
            // thin gold keyline around each photo
            ctx.setStrokeColor(goldCG); ctx.setLineWidth(0.5)
            let shown = fit ? A.aspectFit(img, into: r) : r
            ctx.stroke(shown.insetBy(dx: -3.5, dy: -3.5))
            ctx.clip(to: r)
            ctx.draw(img, in: fit ? shown : A.fill(img, into: r, topBias: 0.35))
            ctx.restoreGState()
        }
        let m: CGFloat = 54, gap: CGFloat = 14
        let area = CGRect(x: m, y: m + 6, width: page.width - m * 2, height: page.height - m * 2 - 6)

        switch layout {
        case .fullBleed:
            ivoryPage(ctx)
            if let img = images[0] { ctx.draw(img, in: A.fill(img, into: CGRect(origin: .zero, size: page), topBias: 0.35)) }
            ctx.endPDFPage()
            return

        case .withQuote(_, let quote):
            // Maroon page: photo in a jharokha, quote beside it
            maroonPage(ctx)
            frame(ctx, alpha: 0.8)
            let archRect = CGRect(x: 500, y: 70, width: 260, height: 400)
            mandala(ctx, center: CGPoint(x: 250, y: page.height / 2), radius: 190, alpha: 0.12)
            archPhoto(ctx, images[0], in: archRect)
            let cx: CGFloat = 250
            var y: CGFloat = 372
            y = A.text("“", A.script(60), gold, centerX: cx, top: y, width: 80) + 10
            y = A.text(quote, A.italic(22), ivory, centerX: cx, top: y, width: 340, lineSpacing: 9)
            divider(ctx, centerX: cx, y: y - 28, half: 50)
            footer(ctx, pageNumber, options, color: gold)
            ctx.endPDFPage()
            return

        case .single(let p) where p.portrait:
            // Lone upright photo becomes a jharokha window on ivory
            ivoryPage(ctx)
            frame(ctx)
            mandala(ctx, center: CGPoint(x: page.width / 2, y: page.height / 2), radius: 270, alpha: 0.10)
            archPhoto(ctx, images[0], in: CGRect(x: page.width / 2 - 150, y: 58, width: 300, height: 450))
            footer(ctx, pageNumber, options, color: ink)
            ctx.endPDFPage()
            return

        default:
            break
        }

        ivoryPage(ctx)
        frame(ctx)
        switch layout {
        case .single(let p):
            put(0, A.aspectFitRect(p.aspect, into: area), fit: true)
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
        case .mixedPair(let x, _):
            let upright = x.portrait ? 0 : 1
            let ph = area.height, pw = ph * 0.68
            let lw = area.width - pw - gap * 2, lh = min(lw / 1.5, ph)
            let x0 = area.midX - (pw + gap * 2 + lw) / 2
            put(upright, CGRect(x: upright == 0 ? x0 : x0 + lw + gap * 2, y: area.minY, width: pw, height: ph))
            put(1 - upright, CGRect(x: upright == 0 ? x0 + pw + gap * 2 : x0, y: area.minY + (ph - lh) / 2, width: lw, height: lh))
        case .fullBleed, .withQuote:
            break
        }
        footer(ctx, pageNumber, options, color: ink)
        ctx.endPDFPage()
    }

    static func footer(_ ctx: CGContext, _ n: Int, _ options: AlbumOptions, color: NSColor) {
        let (a, b) = options.initials
        let cx = page.width / 2
        lotus(ctx, center: CGPoint(x: cx, y: 31), size: 7)
        if !a.isEmpty && !b.isEmpty {
            A.text("\(a) & \(b)", A.caps(7.5), color.withAlphaComponent(0.75), centerX: cx - 40, top: 37, kern: 2.5, width: 60)
        }
        A.text("\(n)", A.caps(7.5), color.withAlphaComponent(0.75), centerX: cx + 40, top: 37, kern: 2.5, width: 60)
    }

    static func closing(_ ctx: CGContext, options: AlbumOptions) {
        maroonPage(ctx)
        frame(ctx)
        let cx = page.width / 2
        let c = CGPoint(x: cx, y: 392)
        mandala(ctx, center: c, radius: 110, alpha: 0.75)
        ctx.setFillColor(maroonTop)
        ctx.fillEllipse(in: CGRect(x: c.x - 40, y: c.y - 40, width: 80, height: 80))
        monogram(ctx, options: options, center: c, size: 84, color: ivory)

        var y: CGFloat = 256
        y = A.text("Thank you for being\npart of our story", A.italic(24), ivory, centerX: cx, top: y, width: 460, lineSpacing: 8)
        y -= 26
        divider(ctx, centerX: cx, y: y, half: 54)
        y -= 24
        let names = options.coupleNames
        if !names.isEmpty { y = A.text(names.uppercased(), A.caps(10), gold, centerX: cx, top: y, kern: 4) - 4 }
        if !options.date.isEmpty { A.text(options.date, A.italic(12.5), ivory.withAlphaComponent(0.8), centerX: cx, top: y) }
        ctx.endPDFPage()
    }
}
