import AppKit
import QuartzCore
import simd

/// Shows the scene and keeps it moving only while someone can see it.
///
/// The menu bar and the Dock are made of glass, and macOS has to blur it again whenever something
/// behind it changes. So only the middle of the scene moves; the strips behind them hold still.
final class SceneView: NSView {
    let scene: SceneRenderer
    private var parts: [(layer: CAMetalLayer, region: CGRect)] = []  // the moving part first
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var stripsShift = SIMD2<Float>(0, 0), stripsDrawn: CFTimeInterval = 0

    /// `open` is the part of the screen between the menu bar and the Dock, from the bottom left.
    init?(size: CGSize, open: CGRect, scale: CGFloat, palette: Palette, countdown: Countdown) {
        guard let scene = SceneRenderer(size: size, scale: scale, palette: palette, countdown: countdown) else { return nil }
        self.scene = scene
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true
        let middle = open.integral
        let strips = [CGRect(x: 0, y: 0, width: size.width, height: middle.minY),
                      CGRect(x: 0, y: middle.maxY, width: size.width, height: size.height - middle.maxY),
                      CGRect(x: 0, y: middle.minY, width: middle.minX, height: middle.height),
                      CGRect(x: middle.maxX, y: middle.minY, width: size.width - middle.maxX, height: middle.height)]
        for region in [middle] + strips where region.width >= 1 && region.height >= 1 {
            let metal = CAMetalLayer()
            metal.device = scene.metalDevice
            metal.pixelFormat = .bgra8Unorm
            metal.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
            metal.isOpaque = true
            metal.framebufferOnly = true
            metal.maximumDrawableCount = 2
            metal.contentsScale = scale
            metal.frame = region
            metal.drawableSize = CGSize(width: region.width * scale, height: region.height * scale)
            layer?.addSublayer(metal)
            parts.append((metal, region))
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    /// Moving now, or still easing to a stop.
    var isMoving: Bool { link != nil }
    private var pace: Float = 0, wantsMotion = false

    enum Motion { case moving, resting, hidden }

    /// `resting` eases to a stop over a second or two; `hidden` stops at once.
    func set(_ motion: Motion, rate: Float) {
        wantsMotion = motion == .moving
        switch motion {
        case .hidden:
            stop()
        case .resting:
            break  // the next frames slow down and then stop by themselves
        case .moving:
            if link == nil {
                let link = displayLink(target: self, selector: #selector(tick(_:)))
                link.add(to: .main, forMode: .common)
                self.link = link
                last = 0
            }
            link?.preferredFrameRateRange = CAFrameRateRange(minimum: min(rate, 15), maximum: rate, preferred: rate)
        }
    }

    private func stop() {
        link?.invalidate()
        link = nil
        pace = 0
    }

    @objc private func tick(_ link: CADisplayLink) {
        let dt = last == 0 ? 1.0 / 30 : min(0.1, link.timestamp - last)
        last = link.timestamp
        pace += ((wantsMotion ? 1 : 0) - pace) * Float(min(1, dt * (wantsMotion ? 4 : 1.7)))
        scene.step(Float(dt) * pace)
        draw(parts[0], snow: true)
        let moved = simd_length(scene.shift - stripsShift)
        if moved > 0.6 || link.timestamp - stripsDrawn > 20 { drawStrips() }
        if !wantsMotion, pace < 0.03 { stop() }
    }

    /// Draws everything once, moving or not.
    func drawOnce() {
        draw(parts[0], snow: true)
        drawStrips()
    }

    private func drawStrips() {
        stripsShift = scene.shift
        stripsDrawn = CACurrentMediaTime()
        for part in parts.dropFirst() { draw(part, snow: false) }
    }

    private func draw(_ part: (layer: CAMetalLayer, region: CGRect), snow: Bool) {
        autoreleasepool {
            guard let drawable = part.layer.nextDrawable() else { return }
            scene.draw(to: drawable.texture, region: part.region, snow: snow, present: { $0.present(drawable) })
        }
    }
}

/// The window behind everything: above the wallpaper, below the desktop's icons and widgets.
final class SceneWindow: NSWindow {
    let view: SceneView

    init?(screen: NSScreen, palette: Palette, countdown: Countdown) {
        var open = screen.visibleFrame.offsetBy(dx: -screen.frame.minX, dy: -screen.frame.minY)
        // From macOS 26 the menu bar's blur reaches 48 points further down.
        if #available(macOS 26, *) { open.size.height -= 48 }
        guard let view = SceneView(size: screen.frame.size, open: open, scale: screen.backingScaleFactor, palette: palette, countdown: countdown) else { return nil }
        self.view = view
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        contentView = view
        isOpaque = true
        backgroundColor = .black
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopWindow)) + 3)
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        setFrame(screen.frame, display: false)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
