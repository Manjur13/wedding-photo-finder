import AppKit

/// "Blush Floral" album style, matching the couple's invitation card:
/// blush background with a faint geometric star pattern, ivory arch panels framed by
/// pastel flowers (peach, coral, lavender, blush) and sage leaves, wine-red lettering,
/// bold capital names with a script "with", and an optional Bismillah.
enum Blush {
    typealias A = AlbumMaker
    static let page = CGSize(width: 842, height: 595)

    static let blush = CGColor(red: 0.885, green: 0.800, blue: 0.785, alpha: 1)
    static let blushDeep = CGColor(red: 0.835, green: 0.735, blue: 0.720, alpha: 1)
    static let patternLine = CGColor(red: 0.78, green: 0.64, blue: 0.60, alpha: 0.55)
    static let frameLine = CGColor(red: 0.74, green: 0.58, blue: 0.48, alpha: 0.9)
    static let ivoryTop = CGColor(red: 0.997, green: 0.985, blue: 0.965, alpha: 1)
    static let ivoryEdge = CGColor(red: 0.975, green: 0.950, blue: 0.905, alpha: 1)
    static let stone = CGColor(red: 0.925, green: 0.905, blue: 0.880, alpha: 1)
    static let stoneLine = CGColor(red: 0.76, green: 0.72, blue: 0.68, alpha: 1)
    static let wineCG = CGColor(red: 0.47, green: 0.10, blue: 0.16, alpha: 1)
    static let wine = NSColor(calibratedRed: 0.47, green: 0.10, blue: 0.16, alpha: 1)
    static let wineSoft = NSColor(calibratedRed: 0.47, green: 0.10, blue: 0.16, alpha: 0.78)

    // Flower palette (petal colour, deeper centre tone)
    static let peach = (NSColor(calibratedRed: 0.99, green: 0.82, blue: 0.72, alpha: 1), NSColor(calibratedRed: 0.93, green: 0.58, blue: 0.48, alpha: 1))
    static let coral = (NSColor(calibratedRed: 0.98, green: 0.72, blue: 0.64, alpha: 1), NSColor(calibratedRed: 0.86, green: 0.44, blue: 0.40, alpha: 1))
    static let lavender = (NSColor(calibratedRed: 0.87, green: 0.80, blue: 0.90, alpha: 1), NSColor(calibratedRed: 0.66, green: 0.55, blue: 0.74, alpha: 1))
    static let pink = (NSColor(calibratedRed: 0.98, green: 0.86, blue: 0.86, alpha: 1), NSColor(calibratedRed: 0.88, green: 0.62, blue: 0.66, alpha: 1))
    static let cream = (NSColor(calibratedRed: 1.0, green: 0.96, blue: 0.88, alpha: 1), NSColor(calibratedRed: 0.93, green: 0.82, blue: 0.62, alpha: 1))
    static let sage = NSColor(calibratedRed: 0.64, green: 0.69, blue: 0.54, alpha: 1)
    static let sageDark = NSColor(calibratedRed: 0.48, green: 0.54, blue: 0.40, alpha: 1)

    // Fonts: bold classical capitals for names, script for accents, a soft serif for text
    static func capsBold(_ s: CGFloat) -> NSFont { A.font("Cochin-Bold", s) { .boldSystemFont(ofSize: s) } }
    static func serif(_ s: CGFloat) -> NSFont { A.font("Cochin", s) { A.didot(s) } }
    static func script(_ s: CGFloat) -> NSFont { A.font("SnellRoundhand-Bold", s) { A.script(s) } }
    static func arabic(_ s: CGFloat) -> NSFont { A.font("DiwanThuluth", s) { A.font("GeezaPro-Bold", s) { .systemFont(ofSize: s) } } }

    // MARK: - Background

    static func background(_ ctx: CGContext) {
        let box = CGRect(origin: .zero, size: page)
        ctx.beginPDFPage([kCGPDFContextMediaBox: box] as CFDictionary)
        if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [blush, blushDeep] as CFArray, locations: [0, 1]) {
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: box.midX, y: box.midY), startRadius: 0,
                                   endCenter: CGPoint(x: box.midX, y: box.midY), endRadius: 560, options: [.drawsAfterEndLocation])
        }
        starPattern(ctx, in: box)
        ctx.setStrokeColor(frameLine)
        ctx.setLineWidth(0.8)
        ctx.stroke(box.insetBy(dx: 14, dy: 14))
        ctx.setLineWidth(0.4)
        ctx.stroke(box.insetBy(dx: 18, dy: 18))
    }

    /// Faint eight-point stars (two overlapping squares) in a grid — the invitation's background pattern.
    static func starPattern(_ ctx: CGContext, in r: CGRect) {
        ctx.saveGState()
        ctx.setStrokeColor(patternLine)
        ctx.setLineWidth(0.5)
        let step: CGFloat = 52, half: CGFloat = 11
        var y = r.minY + step / 2
        var row = 0
        while y < r.maxY + step {
            var x = r.minX + (row % 2 == 0 ? step / 2 : step)
            while x < r.maxX + step {
                ctx.stroke(CGRect(x: x - half, y: y - half, width: half * 2, height: half * 2))
                ctx.saveGState()
                ctx.translateBy(x: x, y: y); ctx.rotate(by: .pi / 4)
                ctx.stroke(CGRect(x: -half, y: -half, width: half * 2, height: half * 2))
                ctx.restoreGState()
                ctx.strokeEllipse(in: CGRect(x: x - 3, y: y - 3, width: 6, height: 6))
                x += step
            }
            y += step * 0.866
            row += 1
        }
        ctx.restoreGState()
    }

    // MARK: - Arch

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

    /// Carved stone arch around `r` (the opening), ivory inside, with a keystone ornament.
    static func stoneArch(_ ctx: CGContext, opening r: CGRect, band: CGFloat = 14, fillIvory: Bool = true) {
        let outer = r.insetBy(dx: -band, dy: -band)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 16, color: CGColor(red: 0.35, green: 0.15, blue: 0.15, alpha: 0.22))
        ctx.addPath(archPath(outer))
        ctx.setFillColor(stone)
        ctx.fillPath()
        ctx.restoreGState()
        // subtle carving lines on the band
        ctx.saveGState()
        ctx.setStrokeColor(stoneLine)
        ctx.setLineWidth(0.6)
        ctx.addPath(archPath(outer.insetBy(dx: 2.5, dy: 2.5))); ctx.strokePath()
        ctx.setLineWidth(0.4)
        ctx.addPath(archPath(r.insetBy(dx: -band * 0.45, dy: -band * 0.45))); ctx.strokePath()
        ctx.setLineWidth(0.7)
        ctx.addPath(archPath(r)); ctx.strokePath()
        ctx.restoreGState()
        if fillIvory {
            ctx.saveGState()
            ctx.addPath(archPath(r)); ctx.clip()
            if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [ivoryTop, ivoryEdge] as CFArray, locations: [0, 1]) {
                ctx.drawRadialGradient(g, startCenter: CGPoint(x: r.midX, y: r.midY + r.height * 0.15), startRadius: 0,
                                       endCenter: CGPoint(x: r.midX, y: r.midY), endRadius: max(r.width, r.height) * 0.75,
                                       options: [.drawsAfterEndLocation])
            }
            ctx.restoreGState()
        }
        keystone(ctx, at: CGPoint(x: r.midX, y: outer.maxY - band * 0.4), size: band * 1.5)
    }

    /// Small carved scroll ornament on top of the arch.
    static func keystone(_ ctx: CGContext, at p: CGPoint, size s: CGFloat) {
        ctx.saveGState()
        ctx.setFillColor(stone)
        ctx.setStrokeColor(stoneLine)
        ctx.setLineWidth(0.6)
        let body = CGMutablePath()
        body.move(to: CGPoint(x: p.x - s * 0.55, y: p.y - s * 0.2))
        body.addCurve(to: CGPoint(x: p.x, y: p.y + s * 0.85), control1: CGPoint(x: p.x - s * 0.7, y: p.y + s * 0.5),
                      control2: CGPoint(x: p.x - s * 0.25, y: p.y + s * 0.6))
        body.addCurve(to: CGPoint(x: p.x + s * 0.55, y: p.y - s * 0.2), control1: CGPoint(x: p.x + s * 0.25, y: p.y + s * 0.6),
                      control2: CGPoint(x: p.x + s * 0.7, y: p.y + s * 0.5))
        body.closeSubpath()
        ctx.addPath(body); ctx.drawPath(using: .fillStroke)
        // scrolls
        for dir: CGFloat in [-1, 1] {
            ctx.addArc(center: CGPoint(x: p.x + dir * s * 0.32, y: p.y + s * 0.12), radius: s * 0.13, startAngle: 0, endAngle: .pi * 1.6, clockwise: false)
            ctx.strokePath()
        }
        ctx.fillEllipse(in: CGRect(x: p.x - s * 0.08, y: p.y + s * 0.42, width: s * 0.16, height: s * 0.16))
        ctx.strokeEllipse(in: CGRect(x: p.x - s * 0.08, y: p.y + s * 0.42, width: s * 0.16, height: s * 0.16))
        ctx.restoreGState()
    }

    // MARK: - Flowers

    static func flower(_ ctx: CGContext, _ c: CGPoint, _ r: CGFloat, _ colors: (NSColor, NSColor), rotation: CGFloat = 0) {
        let (light, deep) = colors
        let space = CGColorSpaceCreateDeviceRGB()
        func petalRing(_ n: Int, length: CGFloat, width: CGFloat, offset: CGFloat, from: NSColor, to: NSColor) {
            for i in 0..<n {
                let t = CGFloat(i) / CGFloat(n) * .pi * 2 + offset + rotation
                ctx.saveGState()
                ctx.translateBy(x: c.x, y: c.y)
                ctx.rotate(by: t)
                let petal = CGMutablePath()
                petal.move(to: .zero)
                petal.addCurve(to: CGPoint(x: length, y: 0), control1: CGPoint(x: length * 0.25, y: width), control2: CGPoint(x: length * 0.95, y: width * 0.9))
                petal.addCurve(to: .zero, control1: CGPoint(x: length * 0.95, y: -width * 0.9), control2: CGPoint(x: length * 0.25, y: -width))
                ctx.addPath(petal)
                ctx.clip()
                if let g = CGGradient(colorsSpace: space, colors: [to.cgColor, from.cgColor] as CFArray, locations: [0, 1]) {
                    ctx.drawLinearGradient(g, start: .zero, end: CGPoint(x: length, y: 0), options: [])
                }
                ctx.restoreGState()
                // faint petal edge
                ctx.saveGState()
                ctx.translateBy(x: c.x, y: c.y); ctx.rotate(by: t)
                ctx.setStrokeColor(deep.withAlphaComponent(0.25).cgColor)
                ctx.setLineWidth(0.35)
                ctx.addPath(petal); ctx.strokePath()
                ctx.restoreGState()
            }
        }
        petalRing(7, length: r, width: r * 0.52, offset: 0, from: light, to: light.blended(withFraction: 0.35, of: deep) ?? light)
        petalRing(6, length: r * 0.66, width: r * 0.40, offset: .pi / 6, from: light.blended(withFraction: 0.2, of: .white) ?? light,
                  to: deep)
        petalRing(5, length: r * 0.38, width: r * 0.26, offset: .pi / 5, from: light, to: deep)
        ctx.setFillColor(NSColor(calibratedRed: 0.93, green: 0.72, blue: 0.38, alpha: 1).cgColor)
        ctx.fillEllipse(in: CGRect(x: c.x - r * 0.12, y: c.y - r * 0.12, width: r * 0.24, height: r * 0.24))
        ctx.setFillColor(NSColor(calibratedRed: 0.75, green: 0.50, blue: 0.25, alpha: 1).cgColor)
        for i in 0..<8 {
            let t = CGFloat(i) / 8 * .pi * 2
            ctx.fillEllipse(in: CGRect(x: c.x + cos(t) * r * 0.17 - 0.8, y: c.y + sin(t) * r * 0.17 - 0.8, width: 1.6, height: 1.6))
        }
    }

    static func leaf(_ ctx: CGContext, from p: CGPoint, angle: CGFloat, length l: CGFloat, width w: CGFloat, dark: Bool = false) {
        ctx.saveGState()
        ctx.translateBy(x: p.x, y: p.y)
        ctx.rotate(by: angle)
        let path = CGMutablePath()
        path.move(to: .zero)
        path.addQuadCurve(to: CGPoint(x: l, y: 0), control: CGPoint(x: l * 0.45, y: w))
        path.addQuadCurve(to: .zero, control: CGPoint(x: l * 0.45, y: -w))
        ctx.addPath(path)
        ctx.setFillColor((dark ? sageDark : sage).withAlphaComponent(0.92).cgColor)
        ctx.fillPath()
        ctx.setStrokeColor(sageDark.withAlphaComponent(0.6).cgColor)
        ctx.setLineWidth(0.4)
        ctx.strokeLineSegments(between: [CGPoint(x: l * 0.05, y: 0), CGPoint(x: l * 0.9, y: 0)])
        ctx.restoreGState()
    }

    /// A thin curved stem with small leaves and lavender/pink buds.
    static func sprig(_ ctx: CGContext, from p: CGPoint, to q: CGPoint, bend: CGFloat, buds: NSColor) {
        let mid = CGPoint(x: (p.x + q.x) / 2 + bend, y: (p.y + q.y) / 2)
        ctx.saveGState()
        ctx.setStrokeColor(sageDark.withAlphaComponent(0.8).cgColor)
        ctx.setLineWidth(0.7)
        ctx.move(to: p); ctx.addQuadCurve(to: q, control: mid); ctx.strokePath()
        for k in stride(from: 0.25, through: 0.9, by: 0.16) {
            let t = CGFloat(k)
            let x = (1 - t) * (1 - t) * p.x + 2 * (1 - t) * t * mid.x + t * t * q.x
            let y = (1 - t) * (1 - t) * p.y + 2 * (1 - t) * t * mid.y + t * t * q.y
            let a = atan2(q.y - p.y, q.x - p.x)
            leaf(ctx, from: CGPoint(x: x, y: y), angle: a + (Int(k * 10) % 2 == 0 ? 0.7 : -0.7), length: 9, width: 3)
            ctx.setFillColor(buds.cgColor)
            ctx.fillEllipse(in: CGRect(x: x + cos(a + 1.2) * 5 - 2, y: y + sin(a + 1.2) * 5 - 2, width: 4, height: 4))
        }
        ctx.setFillColor(buds.cgColor)
        ctx.fillEllipse(in: CGRect(x: q.x - 2.6, y: q.y - 2.6, width: 5.2, height: 5.2))
        ctx.restoreGState()
    }

    /// Lush flowers climbing both sides of an arch and gathering in big clusters at its base,
    /// like the invitation card.
    static func garland(_ ctx: CGContext, around r: CGRect, scale k: CGFloat = 1, band: CGFloat = 14) {
        let palette = [peach, lavender, coral, pink, cream, lavender, peach, pink]
        for side: CGFloat in [-1, 1] {
            let x = side < 0 ? r.minX - band * 0.5 : r.maxX + band * 0.5
            let top = r.minY + r.height * 0.74
            // tall wispy sprigs first, so flowers sit on top of them
            sprig(ctx, from: CGPoint(x: x, y: r.minY + r.height * 0.45), to: CGPoint(x: x + side * 18 * k, y: top + 46 * k),
                  bend: side * 20 * k, buds: lavender.1.withAlphaComponent(0.85))
            sprig(ctx, from: CGPoint(x: x, y: r.minY + r.height * 0.5), to: CGPoint(x: x - side * 6 * k, y: top + 26 * k),
                  bend: -side * 12 * k, buds: pink.1.withAlphaComponent(0.85))
            sprig(ctx, from: CGPoint(x: x, y: r.minY + r.height * 0.3), to: CGPoint(x: x + side * 34 * k, y: r.minY + r.height * 0.62),
                  bend: side * 14 * k, buds: cream.1.withAlphaComponent(0.9))
            var y = r.minY + 70 * k
            var i = side < 0 ? 1 : 4
            while y < top {
                let t = (y - r.minY) / (top - r.minY)          // 0 at bottom … 1 at top
                let size = (19 - 8 * t) * k
                leaf(ctx, from: CGPoint(x: x, y: y), angle: side < 0 ? 2.5 : 0.64, length: 30 * k, width: 9 * k, dark: i % 2 == 0)
                leaf(ctx, from: CGPoint(x: x, y: y + 6), angle: side < 0 ? 0.5 : 2.64, length: 24 * k, width: 7 * k)
                leaf(ctx, from: CGPoint(x: x, y: y - 10), angle: side < 0 ? 3.6 : -0.46, length: 22 * k, width: 6.5 * k, dark: true)
                flower(ctx, CGPoint(x: x + side * 6 * k, y: y), size, palette[i % palette.count], rotation: CGFloat(i) * 0.7)
                if i % 2 == 0 {
                    flower(ctx, CGPoint(x: x - side * 9 * k, y: y + 18 * k), size * 0.55, palette[(i + 3) % palette.count], rotation: 1)
                }
                y += (40 + 14 * t) * k
                i += 1
            }
            // big base cluster at each lower corner
            let c = CGPoint(x: x + side * 4, y: r.minY + 10 * k)
            for (ang, len, dark) in [(side < 0 ? 2.9 : 0.24, 46.0, true), (side < 0 ? 2.2 : 0.94, 40.0, false),
                                     (side < 0 ? 1.7 : 1.44, 34.0, true), (side < 0 ? 0.2 : 2.94, 38.0, false)] {
                leaf(ctx, from: c, angle: CGFloat(ang), length: CGFloat(len) * k, width: CGFloat(len) * 0.28 * k, dark: dark)
            }
            flower(ctx, CGPoint(x: c.x - side * 4 * k, y: c.y + 30 * k), 20 * k, side < 0 ? lavender : pink, rotation: 0.9)
            flower(ctx, c, 30 * k, side < 0 ? peach : coral, rotation: 0.2)
            flower(ctx, CGPoint(x: c.x + side * 30 * k, y: c.y - 6 * k), 17 * k, cream, rotation: 1.4)
            flower(ctx, CGPoint(x: c.x - side * 30 * k, y: c.y - 8 * k), 14 * k, side < 0 ? pink : lavender, rotation: 2.1)
        }
        // small flowers along the bottom edge, meeting in the middle
        for (dx, c) in [(-0.22, coral), (0.0, cream), (0.24, peach)] {
            let p = CGPoint(x: r.midX + r.width * CGFloat(dx), y: r.minY - 4)
            leaf(ctx, from: p, angle: .pi * 0.92, length: 24 * k, width: 7 * k, dark: true)
            leaf(ctx, from: p, angle: .pi * 0.08, length: 24 * k, width: 7 * k)
            flower(ctx, p, (dx == 0 ? 11 : 14) * k, c, rotation: 0.4)
        }
    }

    /// Small corner bouquet for photo pages.
    static func cornerBouquet(_ ctx: CGContext, at corner: CGPoint, flip: Bool) {
        ctx.saveGState()
        ctx.translateBy(x: corner.x, y: corner.y)
        ctx.scaleBy(x: 1.45, y: 1.45)
        defer { ctx.restoreGState() }
        let p = CGPoint.zero
        let s: CGFloat = flip ? -1 : 1
        leaf(ctx, from: p, angle: flip ? .pi + 0.3 : 0.3, length: 34, width: 9, dark: true)
        leaf(ctx, from: p, angle: flip ? .pi + 1.1 : 1.1, length: 30, width: 8)
        leaf(ctx, from: p, angle: flip ? -.pi / 2 + 0.2 : .pi / 2 - 0.2, length: 26, width: 7)
        sprig(ctx, from: p, to: CGPoint(x: p.x + s * 44, y: p.y + s * 30), bend: 8, buds: lavender.1)
        flower(ctx, CGPoint(x: p.x + s * 14, y: p.y + s * 10), 17, peach, rotation: 0.3)
        flower(ctx, CGPoint(x: p.x + s * 36, y: p.y + s * 4), 11, lavender, rotation: 1)
        flower(ctx, CGPoint(x: p.x + s * 4, y: p.y + s * 34), 10, pink, rotation: 2)
    }

    /// Wine-coloured flourish: curl — diamond — curl.
    static func flourish(_ ctx: CGContext, centerX cx: CGFloat, y: CGFloat, half: CGFloat = 60) {
        ctx.saveGState()
        ctx.setStrokeColor(wineCG.copy(alpha: 0.85)!)
        ctx.setLineWidth(0.8)
        for dir: CGFloat in [-1, 1] {
            ctx.move(to: CGPoint(x: cx + dir * 10, y: y))
            ctx.addCurve(to: CGPoint(x: cx + dir * half, y: y),
                         control1: CGPoint(x: cx + dir * half * 0.35, y: y + 8),
                         control2: CGPoint(x: cx + dir * half * 0.7, y: y - 7))
            ctx.strokePath()
            ctx.strokeEllipse(in: CGRect(x: cx + dir * (half + 3) - 3, y: y - 3, width: 6, height: 6))
        }
        ctx.setFillColor(wineCG)
        let d: CGFloat = 4
        ctx.move(to: CGPoint(x: cx, y: y + d)); ctx.addLine(to: CGPoint(x: cx + d, y: y))
        ctx.addLine(to: CGPoint(x: cx, y: y - d)); ctx.addLine(to: CGPoint(x: cx - d, y: y)); ctx.closePath(); ctx.fillPath()
        ctx.restoreGState()
    }

    // MARK: - Pages

    static func cover(_ ctx: CGContext, options: AlbumOptions, photo: CGImage?) {
        background(ctx)
        let card = photo == nil ? CGRect(x: page.width / 2 - 165, y: 62, width: 330, height: 440)
                                : CGRect(x: 440, y: 62, width: 320, height: 440)
        if let photo {
            let pr = CGRect(x: 104, y: 70, width: 250, height: 420)
            stoneArch(ctx, opening: pr, band: 12, fillIvory: false)
            ctx.saveGState()
            ctx.addPath(archPath(pr)); ctx.clip()
            ctx.draw(photo, in: A.fill(photo, into: pr, topBias: 0.2))
            ctx.restoreGState()
            ctx.setStrokeColor(stoneLine); ctx.setLineWidth(0.7)
            ctx.addPath(archPath(pr)); ctx.strokePath()
            garland(ctx, around: pr, scale: 0.9, band: 12)
        }
        stoneArch(ctx, opening: card)
        garland(ctx, around: card)

        let cx = card.midX
        var y = card.maxY - 62
        if options.bismillah {
            y = A.text("بِسْمِ ٱللَّٰهِ ٱلرَّحْمَٰنِ ٱلرَّحِيمِ", arabic(34), wine, centerX: cx, top: y + 14, width: 280) - 2
        }
        y = A.text("Wedding Album", script(30), wine, centerX: cx, top: y, width: 280) - 8
        names(ctx, options: options, cx: cx, top: &y, size: 27, width: card.width - 40)
        y -= 16
        flourish(ctx, centerX: cx, y: y, half: 54)
        y -= 16
        if !options.date.isEmpty { y = A.text(options.date, serif(13.5), wine, centerX: cx, top: y, width: card.width - 50) - 2 }
        if !options.place.isEmpty { A.text("(\(options.place))", serif(12.5), wineSoft, centerX: cx, top: y, width: card.width - 50) }
        ctx.endPDFPage()
    }

    /// First name — "with" — second name, like the invitation.
    static func names(_ ctx: CGContext, options: AlbumOptions, cx: CGFloat, top y: inout CGFloat, size: CGFloat, width: CGFloat) {
        let (first, second) = options.orderedNames
        if first.isEmpty && second.isEmpty {
            y = A.text("OUR WEDDING", capsBold(size), wine, centerX: cx, top: y, kern: 1, width: width)
            return
        }
        if !first.isEmpty { y = A.text(first.uppercased(), capsBold(size), wine, centerX: cx, top: y, kern: 1, width: width) - 2 }
        if !first.isEmpty && !second.isEmpty { y = A.text("with", script(24), wine, centerX: cx, top: y + 2, width: 100) - 2 }
        if !second.isEmpty { y = A.text(second.uppercased(), capsBold(size), wine, centerX: cx, top: y, kern: 1, width: width) }
    }

    static func dedication(_ ctx: CGContext, options: AlbumOptions, face: CGImage?) {
        background(ctx)
        let card = CGRect(x: page.width / 2 - 170, y: 62, width: 340, height: 440)
        stoneArch(ctx, opening: card)
        garland(ctx, around: card)
        let cx = card.midX
        var y = card.maxY - 60
        let who = options.madeFor.trimmingCharacters(in: .whitespaces)
        if let face, !who.isEmpty {
            let d: CGFloat = 96
            let r = CGRect(x: cx - d / 2, y: y - d, width: d, height: d)
            ctx.saveGState()
            ctx.setStrokeColor(wineCG.copy(alpha: 0.7)!); ctx.setLineWidth(0.8)
            ctx.strokeEllipse(in: r.insetBy(dx: -5, dy: -5))
            ctx.addEllipse(in: r); ctx.clip()
            ctx.draw(face, in: A.fill(face, into: r, topBias: 0.5))
            ctx.restoreGState()
            y -= d + 26
        } else {
            y -= 30
        }
        if !who.isEmpty {
            y = A.text("Specially for", serif(15), wineSoft, centerX: cx, top: y)
            y = A.text(who, script(36), wine, centerX: cx, top: y + 4, width: card.width - 30) - 6
            flourish(ctx, centerX: cx, y: y - 4, half: 46)
            y -= 24
            A.text("These are your moments from our wedding.\nYour presence made our day complete.",
                   serif(13.5), wine, centerX: cx, top: y, width: card.width - 50, lineSpacing: 6)
        } else {
            A.text(A.quotes[0], serif(19), wine, centerX: cx, top: y - 40, width: card.width - 50, lineSpacing: 8)
        }
        ctx.endPDFPage()
    }

    static func layout(_ ctx: CGContext, _ layout: A.Layout, images: [CGImage?], pageNumber: Int, options: AlbumOptions) {
        let m: CGFloat = 52, gap: CGFloat = 16
        let area = CGRect(x: m, y: m + 4, width: page.width - m * 2, height: page.height - m * 2 - 4)

        func put(_ i: Int, _ r: CGRect, fit: Bool = false) {
            guard let img = images[i] else { return }
            let shown = fit ? A.aspectFit(img, into: r) : r
            // ivory mat with a soft shadow, like a mounted print
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -3), blur: 10, color: CGColor(red: 0.3, green: 0.1, blue: 0.1, alpha: 0.25))
            ctx.setFillColor(ivoryTop)
            ctx.fill(shown.insetBy(dx: -6, dy: -6))
            ctx.restoreGState()
            ctx.saveGState()
            ctx.clip(to: shown)
            ctx.draw(img, in: fit ? shown : A.fill(img, into: shown, topBias: 0.35))
            ctx.restoreGState()
        }

        switch layout {
        case .fullBleed:
            let box = CGRect(origin: .zero, size: page)
            ctx.beginPDFPage([kCGPDFContextMediaBox: box] as CFDictionary)
            if let img = images[0] { ctx.draw(img, in: A.fill(img, into: box, topBias: 0.35)) }
            ctx.endPDFPage()
            return

        case .withQuote(_, let quote):
            background(ctx)
            let card = CGRect(x: 92, y: 96, width: 290, height: 380)
            stoneArch(ctx, opening: card)
            garland(ctx, around: card, scale: 0.85)
            let pr = CGRect(x: 488, y: 70, width: 260, height: 420)
            stoneArch(ctx, opening: pr, band: 12, fillIvory: false)
            if let img = images[0] {
                ctx.saveGState(); ctx.addPath(archPath(pr)); ctx.clip()
                ctx.draw(img, in: A.fill(img, into: pr, topBias: 0.2)); ctx.restoreGState()
            }
            var y = card.midY + 70
            y = A.text("“", script(54), wine, centerX: card.midX, top: y + 10, width: 60) + 12
            y = A.text(quote, serif(19), wine, centerX: card.midX, top: y, width: card.width - 40, lineSpacing: 8)
            flourish(ctx, centerX: card.midX, y: y - 22, half: 44)
            footer(ctx, pageNumber, options)
            ctx.endPDFPage()
            return

        case .single(let p) where p.portrait:
            background(ctx)
            let pr = CGRect(x: page.width / 2 - 145, y: 66, width: 290, height: 430)
            stoneArch(ctx, opening: pr, band: 12, fillIvory: false)
            if let img = images[0] {
                ctx.saveGState(); ctx.addPath(archPath(pr)); ctx.clip()
                ctx.draw(img, in: A.fill(img, into: pr, topBias: 0.2)); ctx.restoreGState()
            }
            garland(ctx, around: pr, band: 12)
            footer(ctx, pageNumber, options)
            ctx.endPDFPage()
            return

        default:
            break
        }

        background(ctx)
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
        // A little bouquet tucked into alternating corners
        if pageNumber % 2 == 1 { cornerBouquet(ctx, at: CGPoint(x: 20, y: 20), flip: false) }
        else { cornerBouquet(ctx, at: CGPoint(x: page.width - 20, y: page.height - 20), flip: true) }
        footer(ctx, pageNumber, options)
        ctx.endPDFPage()
    }

    static func footer(_ ctx: CGContext, _ n: Int, _ options: AlbumOptions) {
        let (a, b) = options.orderedInitials
        let label = a.isEmpty || b.isEmpty ? "\(n)" : "\(a) & \(b)  ·  \(n)"
        A.text(label, serif(9.5), wineSoft, centerX: page.width / 2, top: 36, kern: 1.5, width: 200)
    }

    static func closing(_ ctx: CGContext, options: AlbumOptions) {
        background(ctx)
        let card = CGRect(x: page.width / 2 - 170, y: 62, width: 340, height: 440)
        stoneArch(ctx, opening: card)
        garland(ctx, around: card)
        let cx = card.midX
        var y = card.maxY - 64
        let (a, b) = options.orderedInitials
        if !a.isEmpty || !b.isEmpty {
            let line = [a, b].filter { !$0.isEmpty }
            if line.count == 2 {
                A.text(line[0], capsBold(40), wine, centerX: cx - 34, top: y, width: 60)
                A.text("&", script(34), wine, centerX: cx, top: y - 4, width: 40)
                A.text(line[1], capsBold(40), wine, centerX: cx + 34, top: y, width: 60)
            } else {
                A.text(line[0], capsBold(40), wine, centerX: cx, top: y, width: 80)
            }
            y -= 64
        }
        flourish(ctx, centerX: cx, y: y, half: 50)
        y -= 24
        y = A.text("Thank you for being\npart of our story", script(26), wine, centerX: cx, top: y, width: card.width - 30, lineSpacing: 4)
        y -= 18
        names(ctx, options: options, cx: cx, top: &y, size: 15, width: card.width - 40)
        y -= 8
        if !options.date.isEmpty { A.text(options.date, serif(12.5), wineSoft, centerX: cx, top: y, width: card.width - 40) }
        ctx.endPDFPage()
    }
}
