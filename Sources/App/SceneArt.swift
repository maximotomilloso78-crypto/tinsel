import AppKit
import CoreText

/// One painted layer of the scene and where it goes, in points from the bottom left of the screen.
struct ArtLayer {
    var image: CGImage
    var frame: CGRect
}

/// The painted parts of the scene, back to front, and the places where light comes from.
struct SceneArt {
    var far, mid, near: ArtLayer
    var treeLights: [(CGPoint, Int)]
    var treeStar: CGPoint
    var windows: [CGPoint]
    var eaves: [(CGPoint, Int)]
    var chimney: CGPoint

    /// The layers are a little wider than the screen so they can shift as the pointer moves.
    static let margin: CGFloat = 26

    static func paint(size: CGSize, scale: CGFloat, palette: Palette) -> SceneArt {
        let W = size.width, H = size.height
        let unit = min(W / 1470, H / 900)  // everything is drawn for a 1470-point-wide screen
        let m = margin
        var treeLights: [(CGPoint, Int)] = [], eaves: [(CGPoint, Int)] = [], windows: [CGPoint] = []
        var treeStar = CGPoint.zero, chimney = CGPoint.zero

        // MARK: Mountains
        let far = canvas(CGRect(x: -m, y: 0, width: W + 2 * m, height: H * 0.66), scale: max(1, scale * 0.75)) { c in
            var random = Seeded(11)
            range(c, W: W, base: H * 0.36, peak: H * 0.25, count: 7, body: palette.mountainFar,
                  snow: palette.snowLit.mixed(palette.mountainFar, 0.45), random: &random)
            haze(c, from: H * 0.30, to: H * 0.50, color: palette.low, alpha: 0.55, W: W)
            random = Seeded(29)
            range(c, W: W, base: H * 0.30, peak: H * 0.17, count: 9, body: palette.mountainNear,
                  snow: palette.snowLit.mixed(palette.mountainNear, 0.3), random: &random)
            haze(c, from: H * 0.22, to: H * 0.40, color: palette.low, alpha: 0.6, W: W)
        }

        // MARK: Forest
        let mid = canvas(CGRect(x: -m, y: 0, width: W + 2 * m, height: H * 0.50), scale: max(1, scale * 0.85)) { c in
            for row in 0..<3 {
                let depth = CGFloat(row) / 2
                var random = Seeded(UInt64(40 + row))
                let base = H * (0.305 - 0.045 * CGFloat(row))
                let hill: (CGFloat) -> CGFloat = { x in
                    base + H * 0.020 * sin(x / W * (4.2 + depth * 2) + CGFloat(row) * 2.1) + H * 0.008 * sin(x / W * 13 + CGFloat(row))
                }
                let body = palette.treeFar.mixed(palette.mountainNear, Float(0.55 - depth * 0.5))
                let lit = palette.snowLit.mixed(palette.low, Float(0.5 - depth * 0.3))
                fillHill(c, W: W, hill: hill, lit: lit.mixed(palette.snowShade, 0.35), shade: palette.snowShade.mixed(palette.mountainNear, 0.4), depth: H * 0.16)
                var x = -m - 10
                while x < W + m + 10 {
                    let tall = random.value(26...58) * (0.75 + depth * 0.75) * unit
                    // Clearings, so the trees stand in groups.
                    if sin(x / W * 11 + CGFloat(row) * 1.7) > -0.55 {
                        pine(c, at: CGPoint(x: x, y: hill(x) - 3), height: tall, body: body, snow: lit,
                             cover: 0.35 + 0.25 * depth, random: &random)
                    }
                    x += random.value(9...26) * (0.8 + depth * 0.6) * unit
                }
                haze(c, from: H * 0.10, to: base + H * 0.02, color: palette.low, alpha: 0.30 - 0.1 * depth, W: W)
            }
        }

        // MARK: The clearing with the cabin
        let near = canvas(CGRect(x: -m, y: 0, width: W + 2 * m, height: H * 0.52), scale: scale) { c in
            let back: (CGFloat) -> CGFloat = { x in H * (0.172 + 0.030 * sin(x / W * 3.0 - 0.9) + 0.007 * sin(x / W * 9)) }
            let front: (CGFloat) -> CGFloat = { x in H * (0.098 + 0.026 * sin(x / W * 4.1 + 2.3) + 0.005 * sin(x / W * 11 + 1)) }
            fillHill(c, W: W, hill: back, lit: palette.snowLit, shade: palette.snowShade, depth: H * 0.17)

            // The cabin.
            let cabinX = W * 0.715
            let ground = back(cabinX) - 9 * unit
            glow(c, at: CGPoint(x: cabinX - 14 * unit, y: ground - 8 * unit), radius: CGSize(width: 190 * unit, height: 42 * unit),
                 color: hex(0xFFB45A), alpha: 0.55 * CGFloat(palette.lamps))
            cabin(c, at: CGPoint(x: cabinX, y: ground), unit: unit, palette: palette, windows: &windows, eaves: &eaves, chimney: &chimney)

            // The tree.
            let treeX = W * 0.588
            let treeBase = CGPoint(x: treeX, y: back(treeX) - 12 * unit)
            glow(c, at: CGPoint(x: treeX, y: treeBase.y + 1), radius: CGSize(width: 120 * unit, height: 24 * unit),
                 color: hex(0xFFC36B), alpha: 0.40 * CGFloat(palette.lamps))
            christmasTree(c, at: treeBase, height: 212 * unit, palette: palette, lights: &treeLights, star: &treeStar)
            present(c, CGRect(x: treeX - 46 * unit, y: treeBase.y - 6 * unit, width: 22 * unit, height: 17 * unit), box: hex(0xB9313B), ribbon: hex(0xF4DDA6), palette: palette)
            present(c, CGRect(x: treeX + 26 * unit, y: treeBase.y - 7 * unit, width: 17 * unit, height: 22 * unit), box: hex(0x2C6A55), ribbon: hex(0xE8E4DA), palette: palette)
            present(c, CGRect(x: treeX - 22 * unit, y: treeBase.y - 11 * unit, width: 26 * unit, height: 13 * unit), box: hex(0xD9A441), ribbon: hex(0xA62B35), palette: palette)
            snowman(c, at: CGPoint(x: W * 0.644, y: back(W * 0.644) - 13 * unit), unit: unit, palette: palette)

            fillHill(c, W: W, hill: front, lit: palette.snowLit.mixed(palette.snowShade, 0.18), shade: palette.snowShade.mixed(palette.mountainNear, 0.35), depth: H * 0.13)

            // Big dark pines at the edges, close to us.
            var random = Seeded(71)
            let edge = palette.treeNear
            let dust = palette.snowLit.mixed(palette.snowShade, 0.35)
            for (x, tall) in [(0.085, 236.0), (0.150, 168), (-0.004, 372), (0.052, 300), (0.905, 188), (0.952, 268), (1.004, 396)] {
                pine(c, at: CGPoint(x: W * x, y: front(W * x) - 12 - tall * 0.07 * unit), height: tall * unit, body: edge, snow: dust, cover: 0.62, random: &random)
            }
        }
        return SceneArt(far: far, mid: mid, near: near, treeLights: treeLights, treeStar: treeStar, windows: windows, eaves: eaves, chimney: chimney)
    }

    // MARK: Tools

    static func canvas(_ frame: CGRect, scale: CGFloat, draw: (CGContext) -> Void) -> ArtLayer {
        let width = Int((frame.width * scale).rounded()), height = Int((frame.height * scale).rounded())
        let info = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
        let c = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: info)!
        c.scaleBy(x: scale, y: scale)
        c.translateBy(x: -frame.minX, y: -frame.minY)
        draw(c)
        return ArtLayer(image: c.makeImage()!, frame: frame)
    }

    private static func gradient(_ stops: [(CGColor, CGFloat)]) -> CGGradient {
        CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: stops.map(\.0) as CFArray, locations: stops.map(\.1))!
    }

    /// Mist lying in the valleys.
    private static func haze(_ c: CGContext, from: CGFloat, to: CGFloat, color: RGB, alpha: CGFloat, W: CGFloat) {
        c.saveGState()
        c.setBlendMode(.sourceAtop)
        c.drawLinearGradient(gradient([(color.cg(alpha), 0), (color.cg(alpha * 0.45), 0.5), (color.cg(0), 1)]),
                             start: CGPoint(x: 0, y: from), end: CGPoint(x: 0, y: to), options: [.drawsBeforeStartLocation])
        c.restoreGState()
    }

    static func glow(_ c: CGContext, at p: CGPoint, radius: CGSize, color: RGB, alpha: CGFloat) {
        c.saveGState()
        c.setBlendMode(.sourceAtop)
        c.translateBy(x: p.x, y: p.y)
        c.scaleBy(x: 1, y: radius.height / radius.width)
        c.drawRadialGradient(gradient([(color.cg(alpha), 0), (color.cg(alpha * 0.4), 0.4), (color.cg(0), 1)]),
                             startCenter: .zero, startRadius: 0, endCenter: .zero, endRadius: radius.width, options: [])
        c.restoreGState()
    }

    private static func fillHill(_ c: CGContext, W: CGFloat, hill: (CGFloat) -> CGFloat, lit: RGB, shade: RGB, depth: CGFloat) {
        let path = CGMutablePath()
        path.move(to: CGPoint(x: -margin, y: -4))
        var top: CGFloat = 0
        for x in stride(from: -margin, through: W + margin + 6, by: 6) {
            let y = hill(x)
            top = max(top, y)
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: W + margin + 6, y: -4))
        path.closeSubpath()
        c.saveGState()
        c.addPath(path)
        c.clip()
        c.drawLinearGradient(gradient([(lit.cg(), 0), (lit.mixed(shade, 0.55).cg(), 0.38), (shade.cg(), 1)]),
                             start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: top - depth), options: [.drawsAfterEndLocation])
        // A thin bright rim along the crest.
        c.addPath(path)
        c.setStrokeColor(lit.mixed(RGB(1, 1, 1), 0.35).cg(0.5))
        c.setLineWidth(2)
        c.strokePath()
        c.restoreGState()
    }

    /// A mountain range: sharp peaks, each with one side in the light.
    private static func range(_ c: CGContext, W: CGFloat, base: CGFloat, peak: CGFloat, count: Int, body: RGB, snow: RGB, random: inout Seeded) {
        let step = (W + 2 * margin) / CGFloat(count)
        var peaks: [CGPoint] = []
        for i in -1...count + 1 {
            peaks.append(CGPoint(x: -margin + (CGFloat(i) + random.value(0.2...0.8)) * step, y: base + peak * random.value(0.38...1)))
        }
        for p in peaks.sorted(by: { $0.y > $1.y }) {
            let tall = p.y
            let half = (p.y - base * 0.5) * random.value(0.80...1.05)
            // The outline, with small breaks so it looks like rock.
            func side(_ sign: CGFloat) -> [CGPoint] {
                var points: [CGPoint] = []
                let steps = 7
                for i in 1...steps {
                    let t = CGFloat(i) / CGFloat(steps)
                    points.append(CGPoint(x: p.x + sign * half * (t + random.value(-0.035...0.035)), y: tall * (1 - t) + random.value(-5...5) * (1 - t)))
                }
                return points
            }
            let left = side(-1), right = side(1)
            let shape = CGMutablePath()
            shape.move(to: p)
            right.forEach { shape.addLine(to: $0) }
            left.reversed().forEach { shape.addLine(to: $0) }
            shape.closeSubpath()
            c.addPath(shape)
            c.setFillColor(body.cg())
            c.fillPath()

            c.saveGState()
            c.addPath(shape)
            c.clip()
            // The lit side (the moon is up on the right) with a ragged edge running down the middle.
            let lit = CGMutablePath()
            lit.move(to: p)
            right.forEach { lit.addLine(to: $0) }
            var ragged: [CGPoint] = []
            for i in 1...9 {
                let t = CGFloat(i) / 9
                ragged.append(CGPoint(x: p.x + half * (0.10 * t + (i % 2 == 0 ? 0.10 : -0.04) * (0.4 + t)), y: tall * (1 - t * 0.95)))
            }
            ragged.reversed().forEach { lit.addLine(to: $0) }
            lit.closeSubpath()
            c.addPath(lit)
            c.clip()
            c.drawLinearGradient(gradient([(snow.cg(), 0), (snow.cg(0.55), 0.3), (body.cg(0), 0.85)]),
                                 start: p, end: CGPoint(x: p.x, y: base * 0.75), options: [])
            c.restoreGState()

            // Snow on the shaded side, only near the top.
            c.saveGState()
            c.addPath(shape)
            c.clip()
            let cap = CGMutablePath()
            let capHeight = (p.y - base) * 0.42
            cap.move(to: CGPoint(x: p.x, y: p.y + 2))
            cap.addLine(to: CGPoint(x: p.x + 6, y: p.y - capHeight * 0.5))
            for i in 0...6 {
                let t = CGFloat(i) / 6
                cap.addLine(to: CGPoint(x: p.x - capHeight * 1.2 * t, y: p.y - capHeight * (i % 2 == 0 ? 0.55 + 0.45 * t : 1.05)))
            }
            cap.closeSubpath()
            c.addPath(cap)
            c.setFillColor(snow.mixed(body, 0.5).cg(0.75))
            c.fillPath()
            c.restoreGState()
        }
        c.setFillColor(body.cg())
        c.fill(CGRect(x: -margin, y: -2, width: W + 2 * margin, height: base * 0.55))
    }

    /// A pine: overlapping skirts of branches with snow lying on each.
    static func pine(_ c: CGContext, at base: CGPoint, height: CGFloat, body: RGB, snow: RGB, cover: CGFloat, random: inout Seeded) {
        let tiers = max(4, min(9, Int(height / 26) + 3))
        let half = height * random.value(0.19...0.24)
        c.setFillColor(body.mixed(RGB(0, 0, 0), 0.25).cg())
        c.fill(CGRect(x: base.x - height * 0.014, y: base.y, width: height * 0.028, height: height * 0.14))
        for i in 0..<tiers {
            let t = CGFloat(i) / CGFloat(tiers)                       // 0 at the bottom skirt
            let y = base.y + height * (0.06 + 0.84 * t)
            let wide = half * pow(1 - t, 0.9) * random.value(0.90...1.08) + height * 0.012
            let tall = height * (0.94 / CGFloat(tiers)) * 1.75
            let tip = CGPoint(x: base.x, y: min(base.y + height, y + tall * (i == tiers - 1 ? 0.8 : 1)))
            let lean = random.value(-0.04...0.04) * wide
            let skirt = CGMutablePath()
            skirt.move(to: tip)
            skirt.addQuadCurve(to: CGPoint(x: base.x + wide + lean, y: y), control: CGPoint(x: base.x + wide * 0.34, y: y + tall * 0.34))
            let teeth = 6
            for k in 1...teeth {
                let u = CGFloat(k) / CGFloat(teeth)
                let x = base.x + wide + lean - 2 * wide * u
                let dip = (k % 2 == 1 ? 0.13 : 0.02) * tall - tall * 0.10 * sin(u * .pi)
                skirt.addLine(to: CGPoint(x: x, y: y + dip))
            }
            skirt.addQuadCurve(to: tip, control: CGPoint(x: base.x - wide * 0.34, y: y + tall * 0.34))
            skirt.closeSubpath()
            c.addPath(skirt)
            c.setFillColor(body.mixed(snow, Float(0.05 * t)).cg())
            c.fillPath()

            // Snow on this skirt, heavier on the side that faces the light.
            c.saveGState()
            c.addPath(skirt)
            c.clip()
            let load = CGMutablePath()
            load.move(to: CGPoint(x: tip.x, y: tip.y + 1))
            load.addQuadCurve(to: CGPoint(x: base.x + wide * 1.05 + lean, y: y - 1), control: CGPoint(x: base.x + wide * 0.40, y: y + tall * 0.36))
            let lumps = 5
            for k in 1...lumps {
                let u = CGFloat(k) / CGFloat(lumps)
                let from = CGPoint(x: base.x + wide * (1.0 - u * (1.0 + 0.45 * cover)), y: y + tall * (0.10 + 0.52 * u * (1.1 - cover * 0.6)))
                load.addQuadCurve(to: from, control: CGPoint(x: from.x + wide * 0.16, y: from.y - tall * 0.16 * cover))
            }
            load.closeSubpath()
            c.addPath(load)
            c.setFillColor(snow.cg(0.30 + 0.60 * cover))
            c.fillPath()
            c.restoreGState()
        }
    }

    private static func christmasTree(_ c: CGContext, at base: CGPoint, height: CGFloat, palette: Palette, lights: inout [(CGPoint, Int)], star: inout CGPoint) {
        var random = Seeded(5)
        let green = hex(0x123B33).mixed(palette.treeNear, 0.35)
        pine(c, at: base, height: height, body: green, snow: palette.snowLit.mixed(palette.snowShade, 0.15), cover: 0.42, random: &random)
        star = CGPoint(x: base.x, y: base.y + height * 0.985)
        // Strings of lights, sagging around the tree.
        for row in 0..<7 {
            let t = CGFloat(row) / 7
            let y = base.y + height * (0.13 + 0.80 * t)
            let half = height * 0.205 * pow(1 - t, 0.92) * 0.90
            let count = max(2, 8 - row)
            for k in 0..<count {
                let u = count == 1 ? 0.5 : CGFloat(k) / CGFloat(count - 1)
                let x = base.x - half + 2 * half * u
                let sag = -height * 0.032 * sin(u * .pi) + height * 0.020 * (u - 0.5)
                lights.append((CGPoint(x: x, y: y + sag + random.value(-1.5...1.5)), row * 3 + k))
            }
        }
    }

    private static func present(_ c: CGContext, _ r: CGRect, box: RGB, ribbon: RGB, palette: Palette) {
        let dim: Float = palette.lamps > 0.9 ? 0.22 : 0.05
        c.setFillColor(box.mixed(palette.snowShade, dim).cg())
        c.addPath(CGPath(roundedRect: r, cornerWidth: 1.5, cornerHeight: 1.5, transform: nil))
        c.fillPath()
        c.setFillColor(ribbon.mixed(palette.snowShade, dim).cg())
        c.fill(CGRect(x: r.midX - 1.6, y: r.minY, width: 3.2, height: r.height))
        c.fillEllipse(in: CGRect(x: r.midX - 6, y: r.maxY - 1, width: 6, height: 4))
        c.fillEllipse(in: CGRect(x: r.midX, y: r.maxY - 1, width: 6, height: 4))
        c.setFillColor(palette.snowLit.cg(0.85))
        c.fillEllipse(in: CGRect(x: r.minX - 3, y: r.minY - 3, width: r.width + 6, height: 5))
    }

    private static func snowman(_ c: CGContext, at p: CGPoint, unit u: CGFloat, palette: Palette) {
        func ball(_ y: CGFloat, _ r: CGFloat) {
            let center = CGPoint(x: p.x, y: p.y + y)
            c.saveGState()
            c.addEllipse(in: CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2))
            c.clip()
            c.drawRadialGradient(gradient([(palette.snowLit.mixed(RGB(1, 1, 1), 0.4).cg(), 0), (palette.snowLit.cg(), 0.5), (palette.snowShade.cg(), 1)]),
                                 startCenter: CGPoint(x: center.x + r * 0.35, y: center.y + r * 0.4), startRadius: 0,
                                 endCenter: center, endRadius: r * 1.35, options: [])
            c.restoreGState()
        }
        ball(10 * u, 13 * u); ball(28 * u, 9.5 * u); ball(42 * u, 7 * u)
        c.setStrokeColor(hex(0xB02A35).cg())
        c.setLineWidth(3.4 * u)
        c.setLineCap(.round)
        c.move(to: CGPoint(x: p.x - 6 * u, y: p.y + 36 * u))
        c.addQuadCurve(to: CGPoint(x: p.x + 6 * u, y: p.y + 36 * u), control: CGPoint(x: p.x, y: p.y + 33 * u))
        c.move(to: CGPoint(x: p.x + 4.5 * u, y: p.y + 35 * u))
        c.addLine(to: CGPoint(x: p.x + 6.5 * u, y: p.y + 25 * u))
        c.strokePath()
        let ink = hex(0x14182A)
        c.setFillColor(ink.cg())
        c.fill(CGRect(x: p.x - 7.5 * u, y: p.y + 47 * u, width: 15 * u, height: 2 * u))
        c.fill(CGRect(x: p.x - 4.8 * u, y: p.y + 48 * u, width: 9.6 * u, height: 9 * u))
        for (x, y) in [(-2.4, 44.0), (2.4, 44)] { c.fillEllipse(in: CGRect(x: p.x + x * u - 0.9 * u, y: p.y + y * u - 0.9 * u, width: 1.8 * u, height: 1.8 * u)) }
        for y in [24.0, 29] { c.fillEllipse(in: CGRect(x: p.x - 0.9 * u, y: p.y + y * u, width: 1.8 * u, height: 1.8 * u)) }
        c.setFillColor(hex(0xEE8434).cg())
        c.move(to: CGPoint(x: p.x, y: p.y + 42.6 * u)); c.addLine(to: CGPoint(x: p.x - 7 * u, y: p.y + 41 * u)); c.addLine(to: CGPoint(x: p.x, y: p.y + 40.6 * u))
        c.fillPath()
        c.setStrokeColor(hex(0x4A3428).cg())
        c.setLineWidth(1.3 * u)
        c.move(to: CGPoint(x: p.x - 8 * u, y: p.y + 30 * u)); c.addLine(to: CGPoint(x: p.x - 20 * u, y: p.y + 38 * u))
        c.move(to: CGPoint(x: p.x - 16 * u, y: p.y + 35.3 * u)); c.addLine(to: CGPoint(x: p.x - 17 * u, y: p.y + 40 * u))
        c.move(to: CGPoint(x: p.x + 8 * u, y: p.y + 30 * u)); c.addLine(to: CGPoint(x: p.x + 19 * u, y: p.y + 35 * u))
        c.strokePath()
    }

    /// The cabin, seen from its corner: the gable end on the left, the long wall on the right.
    private static func cabin(_ c: CGContext, at p: CGPoint, unit u: CGFloat, palette: Palette, windows: inout [CGPoint], eaves: inout [(CGPoint, Int)], chimney: inout CGPoint) {
        func q(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: p.x + x * u, y: p.y + y * u) }
        func fill(_ points: [CGPoint], _ color: RGB, _ alpha: CGFloat = 1) {
            c.beginPath(); c.addLines(between: points); c.closePath(); c.setFillColor(color.cg(alpha)); c.fillPath()
        }
        let night = palette.lamps
        let wood = hex(0x7A4A32).mixed(palette.treeNear, 0.25 + 0.35 * night)
        let woodDark = hex(0x54301F).mixed(palette.treeNear, 0.3 + 0.35 * night)
        let snow = palette.snowLit.mixed(RGB(1, 1, 1), 0.15), snowDim = palette.snowLit.mixed(palette.snowShade, 0.45)

        // Chimney.
        fill([q(48, 70), q(64, 70), q(64, 112), q(48, 112)], hex(0x6B5A5A).mixed(palette.treeNear, 0.4))
        c.setFillColor(snow.cg())
        c.addPath(CGPath(roundedRect: CGRect(x: p.x + 45 * u, y: p.y + 110 * u, width: 22 * u, height: 7 * u), cornerWidth: 3.4 * u, cornerHeight: 3.4 * u, transform: nil))
        c.fillPath()
        chimney = q(56, 119)

        // Walls.
        fill([q(-20, 0), q(92, 0), q(92, 48), q(-20, 48)], woodDark)
        fill([q(-84, 0), q(-20, 0), q(-20, 48), q(-52, 92), q(-84, 48)], wood)
        c.setStrokeColor(palette.treeNear.cg(0.35))
        c.setLineWidth(1 * u)
        for y in stride(from: 8.0, to: 48, by: 8) {
            c.move(to: q(-84, y)); c.addLine(to: q(92, y))
        }
        for y in stride(from: 56.0, to: 88, by: 8) {
            let half = 32 * (92 - y) / 44
            c.move(to: q(-52 - half, y)); c.addLine(to: q(-52 + half, y))
        }
        c.strokePath()

        // Windows and the door, lit from inside.
        func window(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat) {
            let r = CGRect(x: p.x + x * u, y: p.y + y * u, width: w * u, height: h * u)
            c.saveGState()
            c.addRect(r); c.clip()
            c.drawLinearGradient(gradient([(hex(0xFFE9A8).cg(), 0), (hex(0xFFB24D).cg(), 1)]), start: CGPoint(x: r.midX, y: r.minY), end: CGPoint(x: r.midX, y: r.maxY), options: [])
            c.restoreGState()
            c.setStrokeColor(woodDark.mixed(RGB(0, 0, 0), 0.3).cg())
            c.setLineWidth(2 * u)
            c.stroke(r)
            c.setLineWidth(1.2 * u)
            c.move(to: CGPoint(x: r.midX, y: r.minY)); c.addLine(to: CGPoint(x: r.midX, y: r.maxY))
            c.move(to: CGPoint(x: r.minX, y: r.midY)); c.addLine(to: CGPoint(x: r.maxX, y: r.midY))
            c.strokePath()
            c.setFillColor(snow.cg())
            c.addPath(CGPath(roundedRect: CGRect(x: r.minX - 2 * u, y: r.minY - 3 * u, width: r.width + 4 * u, height: 4 * u), cornerWidth: 2 * u, cornerHeight: 2 * u, transform: nil))
            c.fillPath()
            windows.append(CGPoint(x: r.midX, y: r.midY))
        }
        window(0, 16, 22, 20)
        window(44, 16, 22, 20)
        fill([q(-63, 0), q(-41, 0), q(-41, 35), q(-63, 35)], hex(0x8C2B2E).mixed(palette.treeNear, 0.3 * night))
        c.setStrokeColor(hex(0x2F6B4F).cg())
        c.setLineWidth(3 * u)
        c.strokeEllipse(in: CGRect(x: p.x - 57 * u, y: p.y + 18 * u, width: 10 * u, height: 10 * u))
        c.setFillColor(hex(0xD8323C).cg())
        c.fillEllipse(in: CGRect(x: p.x - 53.8 * u, y: p.y + 16 * u, width: 3.6 * u, height: 3.6 * u))
        window(-58, 52, 12, 12)

        // The roof, under a thick blanket of snow.
        let roof = CGMutablePath()
        roof.move(to: q(-54, 97))
        roof.addQuadCurve(to: q(80, 97), control: q(10, 103))
        roof.addQuadCurve(to: q(104, 46), control: q(96, 84))
        for i in 0..<8 {
            let x = 104 - CGFloat(i + 1) * 14.6
            roof.addQuadCurve(to: q(x, 46 + (i % 2 == 0 ? 1.5 : 0)), control: q(x + 7.3, i % 3 == 0 ? 37 : 40))
        }
        roof.addQuadCurve(to: q(-54, 97), control: q(-36, 76))
        roof.closeSubpath()
        c.saveGState()
        c.addPath(roof); c.clip()
        c.drawLinearGradient(gradient([(snow.cg(), 0), (snowDim.cg(), 1)]), start: q(20, 100), end: q(30, 38), options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
        c.restoreGState()
        // Snow along the gable's left edge.
        c.setStrokeColor(snow.cg())
        c.setLineWidth(9 * u)
        c.setLineCap(.round)
        c.setLineJoin(.round)
        c.beginPath()
        c.move(to: q(-93, 45)); c.addLine(to: q(-53, 97)); c.addLine(to: q(-15, 47))
        c.strokePath()
        // Lights along the eaves.
        for i in 0..<11 { eaves.append((q(-8 + CGFloat(i) * 10.4, 37 - (i % 2 == 0 ? 0 : 2)), i)) }
        for i in 0..<5 {
            let t = CGFloat(i + 1) / 6
            eaves.append((q(-90 + 37 * t, 40 + 48 * t), i + 1))
            eaves.append((q(-16 - 36 * t, 41 + 47 * t), i + 2))
        }
        // Snow drifted against the walls.
        let drift = CGMutablePath()
        drift.move(to: q(-104, -8))
        drift.addQuadCurve(to: q(-66, 3), control: q(-86, 9))
        drift.addQuadCurve(to: q(-38, 2), control: q(-52, -3))
        drift.addQuadCurve(to: q(34, 4), control: q(0, 11))
        drift.addQuadCurve(to: q(114, -8), control: q(92, 13))
        drift.closeSubpath()
        c.saveGState()
        c.addPath(drift)
        c.clip()
        let heap = palette.snowLit.mixed(hex(0xFFC98A), 0.25 * night)
        c.drawLinearGradient(gradient([(heap.cg(), 0), (heap.cg(0.9), 0.45), (heap.cg(0), 1)]), start: q(0, 8), end: q(0, -8), options: [.drawsBeforeStartLocation])
        c.restoreGState()
    }

    // MARK: The sleigh

    static let sleighSize = CGSize(width: 300, height: 78)

    /// Four reindeer and a sleigh, flying to the right.
    static func sleigh(scale: CGFloat) -> CGImage {
        canvas(CGRect(origin: .zero, size: sleighSize), scale: scale) { c in
            let ink = hex(0xFFF0CF)
            c.setFillColor(ink.cg()); c.setStrokeColor(ink.cg())
            c.setLineCap(.round); c.setLineJoin(.round)
            // Sleigh.
            c.beginPath()
            c.move(to: CGPoint(x: 14, y: 40))
            c.addCurve(to: CGPoint(x: 30, y: 18), control1: CGPoint(x: 10, y: 28), control2: CGPoint(x: 16, y: 19))
            c.addLine(to: CGPoint(x: 66, y: 18))
            c.addCurve(to: CGPoint(x: 80, y: 34), control1: CGPoint(x: 76, y: 18), control2: CGPoint(x: 80, y: 24))
            c.addCurve(to: CGPoint(x: 60, y: 28), control1: CGPoint(x: 74, y: 34), control2: CGPoint(x: 70, y: 28))
            c.addLine(to: CGPoint(x: 40, y: 28))
            c.addCurve(to: CGPoint(x: 14, y: 40), control1: CGPoint(x: 28, y: 28), control2: CGPoint(x: 26, y: 40))
            c.fillPath()
            c.setLineWidth(2)
            c.move(to: CGPoint(x: 14, y: 10)); c.addLine(to: CGPoint(x: 74, y: 10))
            c.addQuadCurve(to: CGPoint(x: 88, y: 20), control: CGPoint(x: 87, y: 10))
            c.move(to: CGPoint(x: 30, y: 10)); c.addLine(to: CGPoint(x: 32, y: 18))
            c.move(to: CGPoint(x: 62, y: 10)); c.addLine(to: CGPoint(x: 60, y: 18))
            c.strokePath()
            // The sack, and the driver.
            c.fillEllipse(in: CGRect(x: 19, y: 28, width: 25, height: 25))
            c.fillEllipse(in: CGRect(x: 28, y: 48, width: 7, height: 7))
            c.fillEllipse(in: CGRect(x: 46, y: 26, width: 18, height: 21))
            c.fillEllipse(in: CGRect(x: 51, y: 44, width: 11, height: 11))
            c.beginPath()
            c.move(to: CGPoint(x: 51, y: 51)); c.addLine(to: CGPoint(x: 62, y: 53))
            c.addQuadCurve(to: CGPoint(x: 47, y: 61), control: CGPoint(x: 56, y: 64)); c.closePath(); c.fillPath()
            c.fillEllipse(in: CGRect(x: 43.5, y: 58, width: 5, height: 5))
            c.setLineWidth(3.4)
            c.move(to: CGPoint(x: 58, y: 40)); c.addLine(to: CGPoint(x: 72, y: 39)); c.strokePath()
            // Reins.
            c.setLineWidth(0.9)
            c.move(to: CGPoint(x: 72, y: 39)); c.addQuadCurve(to: CGPoint(x: 266, y: 44), control: CGPoint(x: 160, y: 32)); c.strokePath()
            // Reindeer.
            for i in 0..<4 {
                let x = 104 + CGFloat(i) * 46, y = 26 + [2.0, -1, 2.5, 4][i], g: CGFloat = i % 2 == 0 ? 1 : -1
                func r(_ a: CGFloat, _ b: CGFloat) -> CGPoint { CGPoint(x: x + a, y: y + b) }
                c.beginPath()
                c.move(to: r(-13, 8))
                c.addCurve(to: r(9, 7), control1: r(-8, 13), control2: r(3, 11))
                c.addLine(to: r(16, 18)); c.addLine(to: r(20, 19)); c.addLine(to: r(26, 15.5)); c.addLine(to: r(25.5, 13.5)); c.addLine(to: r(19, 13))
                c.addCurve(to: r(9, -1), control1: r(16, 8), control2: r(14, 2))
                c.addCurve(to: r(-13, 0), control1: r(3, 1), control2: r(-6, 0))
                c.addQuadCurve(to: r(-13, 8), control: r(-16, 4)); c.fillPath()
                c.setLineWidth(1.9)
                c.move(to: r(8, 1)); c.addLine(to: r(16, -2 - g)); c.addLine(to: r(20, -8 + 3 * g))
                c.move(to: r(6, 0)); c.addLine(to: r(12, -6)); c.addLine(to: r(17, -11 + 2 * g))
                c.move(to: r(-11, 2)); c.addLine(to: r(-19, -3 + g)); c.addLine(to: r(-25, -7 - g))
                c.move(to: r(-9, 1)); c.addLine(to: r(-13, -6)); c.addLine(to: r(-19, -11 + g))
                c.move(to: r(-14, 6)); c.addLine(to: r(-17, 9))
                c.strokePath()
                c.setLineWidth(1.2)
                c.move(to: r(17, 18)); c.addQuadCurve(to: r(13, 31), control: r(11, 24))
                c.move(to: r(12.6, 24)); c.addLine(to: r(8, 28)); c.move(to: r(12.4, 27)); c.addLine(to: r(16.4, 31))
                c.move(to: r(19, 18)); c.addQuadCurve(to: r(19, 30), control: r(16, 24)); c.move(to: r(17.6, 24.6)); c.addLine(to: r(21.6, 28))
                c.strokePath()
            }
        }.image
    }

    /// Where the lead reindeer's nose is, inside the sleigh picture.
    static let nose = CGPoint(x: 268, y: 45)

    // MARK: Words in the sky

    static func caption(_ text: String, scale: CGFloat) -> ArtLayer {
        let base = NSFont.systemFont(ofSize: 15, weight: .medium)
        let font = base.fontDescriptor.withDesign(.serif).flatMap { NSFont(descriptor: $0, size: 16) } ?? base
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: [
            .font: font, .kern: 2.4, .foregroundColor: NSColor.white]))
        let width = ceil(CTLineGetTypographicBounds(line, nil, nil, nil)) + 12
        return canvas(CGRect(x: 0, y: 0, width: width, height: 28), scale: scale) { c in
            c.textPosition = CGPoint(x: 6, y: 9)
            CTLineDraw(line, c)
        }
    }

    /// Digits as star maps: points in a 0.6 × 1 box, and which of them are joined.
    static let digits: [Character: (points: [CGPoint], lines: [(Int, Int)])] = {
        func p(_ v: [(Double, Double)]) -> [CGPoint] { v.map { CGPoint(x: $0.0, y: $0.1) } }
        func chain(_ n: Int, closed: Bool = false) -> [(Int, Int)] { (1..<n).map { ($0 - 1, $0) } + (closed ? [(n - 1, 0)] : []) }
        return [
            "0": (p([(0.30, 1.0), (0.54, 0.80), (0.58, 0.42), (0.40, 0.04), (0.14, 0.10), (0.02, 0.48), (0.08, 0.84)]), chain(7, closed: true)),
            "1": (p([(0.10, 0.80), (0.34, 1.0), (0.32, 0.52), (0.34, 0.02)]), chain(4)),
            "2": (p([(0.03, 0.78), (0.24, 0.99), (0.52, 0.88), (0.50, 0.60), (0.22, 0.30), (0.02, 0.02), (0.58, 0.05)]), chain(7)),
            "3": (p([(0.04, 0.90), (0.34, 1.0), (0.54, 0.78), (0.26, 0.54), (0.58, 0.32), (0.36, 0.02), (0.02, 0.12)]), chain(7)),
            "4": (p([(0.42, 0.02), (0.44, 0.36), (0.40, 0.99), (0.02, 0.36), (0.62, 0.34)]), [(0, 1), (1, 2), (2, 3), (3, 1), (1, 4)]),
            "5": (p([(0.54, 0.98), (0.12, 0.96), (0.08, 0.58), (0.38, 0.62), (0.58, 0.34), (0.36, 0.03), (0.02, 0.10)]), chain(7)),
            "6": (p([(0.48, 0.98), (0.16, 0.70), (0.03, 0.34), (0.24, 0.02), (0.54, 0.16), (0.52, 0.44), (0.24, 0.52)]), chain(7) + [(6, 2)]),
            "7": (p([(0.02, 0.96), (0.58, 0.99), (0.40, 0.56), (0.22, 0.02)]), chain(4)),
            "8": (p([(0.30, 1.0), (0.54, 0.80), (0.30, 0.54), (0.06, 0.78), (0.58, 0.26), (0.32, 0.01), (0.03, 0.24)]), [(0, 1), (1, 2), (2, 3), (3, 0), (2, 4), (4, 5), (5, 6), (6, 2)]),
            "9": (p([(0.54, 0.62), (0.26, 0.48), (0.05, 0.68), (0.18, 0.96), (0.48, 0.96), (0.50, 0.36), (0.30, 0.02)]), [(0, 1), (1, 2), (2, 3), (3, 4), (4, 0), (0, 5), (5, 6)]),
            // On the day itself: a tree with a star on top.
            "*": (p([(0.50, 1.10), (0.28, 0.72), (0.40, 0.70), (0.14, 0.40), (0.30, 0.38), (0.0, 0.06), (1.0, 0.06), (0.70, 0.38), (0.86, 0.40), (0.60, 0.70), (0.72, 0.72)]), chain(11, closed: true)),
        ]
    }()
}
