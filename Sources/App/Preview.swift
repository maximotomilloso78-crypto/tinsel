import AppKit
import ImageIO

/// Draws the scene into picture files, without showing anything: `Tinsel --render <folder>`.
enum Preview {
    static func render(into folder: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let size = CGSize(width: 1470, height: 956)
        let day = DateComponents(calendar: .current, year: 2026, month: 12, day: 22, hour: 12).date ?? Date()
        for (name, hour) in [("night", 22.0), ("dawn", 6.5), ("day", 12), ("dusk", 17.5)] {
            guard let scene = SceneRenderer(size: size, scale: 1.5, palette: .at(hour: hour), countdown: .on(day)) else {
                fputs("This Mac can't draw the scene.\n", stderr)
                exit(1)
            }
            if name == "night" { scene.fly(height: 0.61) }
            for _ in 0..<(name == "night" ? 165 : 60) { scene.step(1 / 30) }
            guard let picture = scene.picture() else { continue }
            write(picture, to: folder.appendingPathComponent("scene-\(name).jpg"))
            if name == "night", let desk = desk(picture, size: size) { write(desk, to: folder.appendingPathComponent("desktop.jpg")) }
        }
    }

    /// The scene with the lights and a snowed-in (made-up) window on top.
    private static func desk(_ scene: CGImage, size: CGSize) -> CGImage? {
        let scale = CGFloat(scene.width) / size.width
        guard let c = CGContext(data: nil, width: scene.width, height: scene.height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.scaleBy(x: scale, y: scale)
        c.draw(scene, in: CGRect(origin: .zero, size: size))
        let frame = CGRect(x: 150, y: 235, width: 560, height: 305)
        c.setShadow(offset: CGSize(width: 0, height: -12), blur: 40, color: CGColor(gray: 0, alpha: 0.5))
        c.addPath(CGPath(roundedRect: frame, cornerWidth: 16, cornerHeight: 16, transform: nil))
        c.setFillColor(CGColor(srgbRed: 0.13, green: 0.14, blue: 0.17, alpha: 1))
        c.fillPath()
        c.setShadow(offset: .zero, blur: 0, color: nil)
        for (i, color) in [hex(0xFF5F57), hex(0xFEBC2E), hex(0x28C840)].enumerated() {
            c.setFillColor(color.cg())
            c.fillEllipse(in: CGRect(x: frame.minX + 18 + CGFloat(i) * 20, y: frame.maxY - 30, width: 12, height: 12))
        }
        let cap = SnowCapView(width: frame.width, seed: 4)
        for _ in 0..<900 { cap.land(at: .random(in: 0...frame.width)) }
        c.saveGState()
        c.translateBy(x: frame.minX, y: frame.maxY - SnowCapView.lip)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
        cap.draw(cap.bounds)
        NSGraphicsContext.current = nil
        c.restoreGState()
        c.setFillColor(CGColor(gray: 0, alpha: 1))
        c.addPath(CGPath(roundedRect: CGRect(x: 646, y: size.height - 32, width: 179, height: 60), cornerWidth: 10, cornerHeight: 10, transform: nil))
        c.fillPath()
        let lights = LightsView(width: size.width, notch: 646...825, colors: .classic)
        c.translateBy(x: 0, y: size.height - 33 - LightsView.height)
        c.clip(to: lights.bounds)
        lights.layer?.render(in: c)
        return c.makeImage()
    }

    /// The app icon: one glowing light on a winter night.
    static func icon(into folder: URL) {
        for (size, scale) in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)] {
            let picture = SceneArt.canvas(CGRect(x: 0, y: 0, width: 1024, height: 1024), scale: CGFloat(size * scale) / 1024, draw: icon).image
            write(picture, to: folder.appendingPathComponent("icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"))
        }
    }

    private static func icon(_ c: CGContext) {
        func gradient(_ stops: [(CGColor, CGFloat)]) -> CGGradient {
            CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: stops.map(\.0) as CFArray, locations: stops.map(\.1))!
        }
        let tile = CGPath(roundedRect: CGRect(x: 100, y: 100, width: 824, height: 824), cornerWidth: 186, cornerHeight: 186, transform: nil)
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -10), blur: 26, color: CGColor(gray: 0, alpha: 0.35))
        c.addPath(tile); c.setFillColor(hex(0x0B1F42).cg()); c.fillPath()
        c.restoreGState()
        c.addPath(tile); c.clip()
        c.drawLinearGradient(gradient([(hex(0x07102B).cg(), 0), (hex(0x12305F).cg(), 0.6), (hex(0x2E6A8C).cg(), 1)]), start: CGPoint(x: 0, y: 924), end: CGPoint(x: 0, y: 180), options: [])
        for (x, y, r) in [(230.0, 800.0, 7.0), (330, 660, 5), (780, 830, 6), (820, 610, 8), (225, 520, 6), (700, 700, 4), (300, 870, 4), (860, 740, 4), (180, 660, 4)] {
            c.setFillColor(CGColor(gray: 1, alpha: 0.85)); c.fillEllipse(in: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2))
        }
        // Snowy hills.
        for (y, color, bump) in [(300.0, hex(0x6F92C4), 46.0), (232, hex(0xEAF2FF), -40)] {
            let hill = CGMutablePath()
            hill.move(to: CGPoint(x: 60, y: 60)); hill.addLine(to: CGPoint(x: 60, y: y + bump))
            hill.addCurve(to: CGPoint(x: 964, y: y), control1: CGPoint(x: 380, y: y + 70 - bump), control2: CGPoint(x: 640, y: y - 60 + bump))
            hill.addLine(to: CGPoint(x: 964, y: 60)); hill.closeSubpath()
            c.addPath(hill); c.setFillColor(color.cg()); c.fillPath()
        }
        // The wire and the light.
        c.setStrokeColor(hex(0x2F6A50).cg()); c.setLineWidth(20); c.setLineCap(.round)
        c.move(to: CGPoint(x: 80, y: 860)); c.addQuadCurve(to: CGPoint(x: 944, y: 860), control: CGPoint(x: 512, y: 690)); c.strokePath()
        let red = hex(0xFF3E3A)
        c.drawRadialGradient(gradient([(hex(0xFF6A4A).cg(0.75), 0), (red.cg(0.28), 0.45), (red.cg(0), 1)]), startCenter: CGPoint(x: 512, y: 520), startRadius: 0, endCenter: CGPoint(x: 512, y: 520), endRadius: 430, options: [])
        c.addPath(CGPath(roundedRect: CGRect(x: 452, y: 676, width: 120, height: 116), cornerWidth: 24, cornerHeight: 24, transform: nil))
        c.setFillColor(hex(0x1F4E3A).cg()); c.fillPath()
        let glass = CGMutablePath()
        glass.move(to: CGPoint(x: 512, y: 288))
        glass.addCurve(to: CGPoint(x: 584, y: 690), control1: CGPoint(x: 610, y: 370), control2: CGPoint(x: 694, y: 580))
        glass.addLine(to: CGPoint(x: 440, y: 690))
        glass.addCurve(to: CGPoint(x: 512, y: 288), control1: CGPoint(x: 330, y: 580), control2: CGPoint(x: 414, y: 370))
        c.saveGState()
        c.addPath(glass); c.clip()
        c.drawRadialGradient(gradient([(hex(0xFFF1DC).cg(), 0), (hex(0xFF8A62).cg(), 0.35), (red.cg(), 0.7), (hex(0xC41E2C).cg(), 1)]), startCenter: CGPoint(x: 512, y: 530), startRadius: 0, endCenter: CGPoint(x: 512, y: 510), endRadius: 250, options: .drawsAfterEndLocation)
        c.setFillColor(CGColor(gray: 1, alpha: 0.35))
        c.fillEllipse(in: CGRect(x: 420, y: 560, width: 44, height: 96))
        c.restoreGState()
    }

    static func write(_ image: CGImage, to url: URL) {
        let type = url.pathExtension == "jpg" ? "public.jpeg" : "public.png"
        guard let file = CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(file, image, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        CGImageDestinationFinalize(file)
    }
}
