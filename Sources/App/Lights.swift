import AppKit
import QuartzCore

/// The colors of the string lights.
enum LightColors: Int, CaseIterable {
    case classic, warm, candy, ice
    var title: String { ["Classic", "Warm White", "Candy Cane", "Ice"][rawValue] }
    var colors: [RGB] {
        switch self {
        case .classic: return [hex(0xFF453F), hex(0xFFBE3D), hex(0x3FD67C), hex(0x46A8FF)]
        case .warm: return [hex(0xFFC76B), hex(0xFFD48A)]
        case .candy: return [hex(0xFF3B47), hex(0xFFF4EE)]
        case .ice: return [hex(0x7CD3FF), hex(0xF2FAFF), hex(0x5E93FF)]
        }
    }
}

/// A string of lights hanging below the menu bar. It swings when the pointer brushes past, and
/// pulls itself up wherever a window needs the room.
final class LightsView: NSView {
    static let height: CGFloat = 78

    private struct Knot { var x, y, oldX, oldY: CGFloat }
    /// One loop of wire between two hooks.
    private struct Loop {
        var knots: [Knot]
        var rest: CGFloat
        var lift: CGFloat = 0, target: CGFloat = 0
        var wire: CAShapeLayer
        var bulbs: [Bulb]
        var minX: CGFloat, maxX: CGFloat
        var calm = true
    }
    private struct Bulb {
        var holder: CALayer
        var glow: CALayer
        var body: CALayer
        var color: Int
        var touched: TimeInterval = 0
    }

    var onTouch: (() -> Void)?
    private var loops: [Loop] = []
    private var rim: [Bulb] = []            // tiny lights along the bottom of the notch
    private let notch: ClosedRange<CGFloat>?
    private var colors: LightColors
    private var link: CADisplayLink?
    private var twinkle: Timer?
    private var lastPointer: CGPoint?
    private var clock: CFTimeInterval = 0
    private var art: [Int: (body: CGImage, glow: CGImage)] = [:]
    private var beat = 0

    init(width: CGFloat, notch: ClosedRange<CGFloat>?, colors: LightColors) {
        self.notch = notch
        self.colors = colors
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: Self.height))
        wantsLayer = true
        layer?.masksToBounds = true
        hang()
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    // MARK: Hanging the wire

    private func hang() {
        let width = bounds.width
        var spans: [(CGFloat, CGFloat)] = []
        func fill(_ from: CGFloat, _ to: CGFloat) {
            let count = max(1, Int(((to - from) / 132).rounded()))
            let step = (to - from) / CGFloat(count)
            for i in 0..<count { spans.append((from + CGFloat(i) * step, from + CGFloat(i + 1) * step)) }
        }
        if let notch {
            fill(-6, notch.lowerBound); spans.append((notch.lowerBound, notch.upperBound)); fill(notch.upperBound, width + 6)
        } else {
            fill(-6, width + 6)
        }
        var random = Seeded(8)
        var index = 0
        for (from, to) in spans {
            let count = max(5, Int((to - from) / 23))
            let slack = 1 + random.value(0.045...0.085)
            let gap = (to - from) / CGFloat(count - 1)
            let top = Self.height + 1
            var knots = (0..<count).map { i -> Knot in
                let x = from + CGFloat(i) * gap
                return Knot(x: x, y: top, oldX: x, oldY: top)
            }
            let wire = CAShapeLayer()
            wire.fillColor = nil
            wire.strokeColor = hex(0x2C5B45).cg()
            wire.lineWidth = 1.5
            wire.lineCap = .round
            wire.lineJoin = .round
            wire.shadowOpacity = 0.35; wire.shadowRadius = 1.5; wire.shadowOffset = CGSize(width: 0, height: -1)
            layer?.addSublayer(wire)
            let bulbs = (1..<count - 1).map { _ -> Bulb in index += 1; return makeBulb(index, size: 1) }
            // Let it fall into place before anyone sees it.
            for _ in 0..<420 { Self.swing(&knots, rest: gap * slack, damping: 0.94) }
            for i in knots.indices { knots[i].oldX = knots[i].x; knots[i].oldY = knots[i].y }
            loops.append(Loop(knots: knots, rest: gap * slack, wire: wire, bulbs: bulbs, minX: from, maxX: to))
        }
        if let notch {
            let count = 9
            for i in 0..<count {
                var bulb = makeBulb(i, size: 0.42)
                bulb.color = i
                let x = notch.lowerBound + 14 + (notch.upperBound - notch.lowerBound - 28) * CGFloat(i) / CGFloat(count - 1)
                bulb.holder.position = CGPoint(x: x, y: Self.height)
                bulb.holder.opacity = 0
                rim.append(bulb)
            }
        }
        paint()
    }

    private func makeBulb(_ index: Int, size: CGFloat) -> Bulb {
        let holder = CALayer(), glow = CALayer(), body = CALayer()
        holder.bounds = CGRect(x: 0, y: 0, width: 1, height: 1)
        glow.bounds = CGRect(x: 0, y: 0, width: 46 * size, height: 46 * size)
        glow.position = CGPoint(x: 0.5, y: -8 * size)
        body.bounds = CGRect(x: 0, y: 0, width: 12 * size, height: 20 * size)
        body.anchorPoint = CGPoint(x: 0.5, y: 1)
        body.position = CGPoint(x: 0.5, y: 2.5 * size)
        holder.addSublayer(glow)
        holder.addSublayer(body)
        layer?.addSublayer(holder)
        return Bulb(holder: holder, glow: glow, body: body, color: index)
    }

    /// Draws one bulb of each color once and shares the picture.
    private func paint() {
        art = [:]
        for (i, color) in colors.colors.enumerated() {
            let body = SceneArt.canvas(CGRect(x: 0, y: 0, width: 12, height: 20), scale: 3) { c in
                c.setFillColor(hex(0x234A38).cg())
                c.addPath(CGPath(roundedRect: CGRect(x: 4, y: 14.4, width: 4, height: 5), cornerWidth: 1, cornerHeight: 1, transform: nil))
                c.fillPath()
                let glass = CGMutablePath()
                glass.move(to: CGPoint(x: 6, y: 1))
                glass.addCurve(to: CGPoint(x: 8.2, y: 15), control1: CGPoint(x: 9.2, y: 4), control2: CGPoint(x: 11.6, y: 11.4))
                glass.addLine(to: CGPoint(x: 3.8, y: 15))
                glass.addCurve(to: CGPoint(x: 6, y: 1), control1: CGPoint(x: 0.4, y: 11.4), control2: CGPoint(x: 2.8, y: 4))
                c.addPath(glass); c.clip()
                let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [color.mixed(RGB(1, 1, 1), 0.82).cg(), color.mixed(RGB(1, 1, 1), 0.25).cg(), color.mixed(RGB(0, 0, 0), 0.10).cg()] as CFArray, locations: [0, 0.42, 1])!
                c.drawRadialGradient(g, startCenter: CGPoint(x: 6, y: 9.4), startRadius: 0, endCenter: CGPoint(x: 6, y: 8.5), endRadius: 8.6, options: .drawsAfterEndLocation)
            }.image
            let glow = SceneArt.canvas(CGRect(x: 0, y: 0, width: 46, height: 46), scale: 2) { c in
                let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [color.cg(0.62), color.cg(0.20), color.cg(0)] as CFArray, locations: [0, 0.38, 1])!
                c.drawRadialGradient(g, startCenter: CGPoint(x: 23, y: 23), startRadius: 0, endCenter: CGPoint(x: 23, y: 23), endRadius: 23, options: [])
            }.image
            art[i] = (body, glow)
        }
        func dress(_ bulb: Bulb) {
            guard let picture = art[bulb.color % colors.colors.count] else { return }
            bulb.body.contents = picture.body
            bulb.glow.contents = picture.glow
        }
        quietly {
            loops.forEach { $0.bulbs.forEach(dress) }
            rim.forEach(dress)
            for i in loops.indices { place(i) }
        }
    }

    func use(_ next: LightColors) {
        guard next != colors else { return }
        colors = next
        paint()
    }

    // MARK: Swinging

    private static func swing(_ k: inout [Knot], rest: CGFloat, damping: CGFloat) {
        let last = k.count - 1
        for i in 1..<last {
            let vx = (k[i].x - k[i].oldX) * damping, vy = (k[i].y - k[i].oldY) * damping
            k[i].oldX = k[i].x; k[i].oldY = k[i].y
            k[i].x += vx; k[i].y += vy - 0.30
        }
        for _ in 0..<14 {
            for i in 0..<last {
                let dx = k[i + 1].x - k[i].x, dy = k[i + 1].y - k[i].y
                let length = max(0.001, hypot(dx, dy)), pull = (length - rest) / length
                let a: CGFloat = i == 0 ? 0 : (i + 1 == last ? 1 : 0.5), b: CGFloat = i + 1 == last ? 0 : (i == 0 ? 1 : 0.5)
                k[i].x += dx * pull * a; k[i].y += dy * pull * a
                k[i + 1].x -= dx * pull * b; k[i + 1].y -= dy * pull * b
            }
        }
    }

    private func place(_ index: Int) {
        let loop = loops[index], up = loop.lift * 52
        let path = CGMutablePath()
        let p = loop.knots.map { CGPoint(x: $0.x, y: $0.y + up) }
        path.move(to: p[0])
        for i in 1..<p.count {
            let middle = CGPoint(x: (p[i - 1].x + p[i].x) / 2, y: (p[i - 1].y + p[i].y) / 2)
            path.addQuadCurve(to: middle, control: p[i - 1])
        }
        path.addLine(to: p[p.count - 1])
        loop.wire.path = path
        for (i, bulb) in loop.bulbs.enumerated() {
            let k = loop.knots[i + 1], a = p[i], b = p[i + 2]
            bulb.holder.position = p[i + 1]
            // Bulbs hang mostly straight down, leaning with the wire and with their own speed.
            let slope = atan2(b.y - a.y, b.x - a.x), speed = k.x - k.oldX
            let lean = max(-0.9, min(0.9, slope * 0.45 - speed * 0.16 + (i % 2 == 0 ? 0.10 : -0.08)))
            bulb.holder.setAffineTransform(CGAffineTransform(rotationAngle: lean))
        }
    }

    private func quietly(_ work: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        work()
        CATransaction.commit()
    }

    /// The pointer moved, in this view's coordinates (or left it).
    func pointer(at p: CGPoint?) {
        defer { lastPointer = p }
        guard let p, let last = lastPointer else { return }
        let dx = max(-16, min(16, p.x - last.x)), dy = max(-10, min(10, p.y - last.y))
        guard dx != 0 || dy != 0 else { return }
        let now = CACurrentMediaTime()
        var hit = false
        for l in loops.indices where p.x > loops[l].minX - 14 && p.x < loops[l].maxX + 14 && loops[l].lift < 0.4 {
            for i in 1..<loops[l].knots.count - 1 {
                let k = loops[l].knots[i]
                // Distance from the pointer's path to the bulb, which hangs a little below its knot.
                let near = Self.distance(CGPoint(x: k.x, y: k.y - 8), last, p)
                guard near < 15 else { continue }
                let push = 1 - near / 15
                loops[l].knots[i].oldX -= dx * 0.34 * push
                loops[l].knots[i].oldY -= dy * 0.30 * push
                loops[l].calm = false
                hit = true
                if near < 9, now - loops[l].bulbs[i - 1].touched > 0.45 {
                    loops[l].bulbs[i - 1].touched = now
                    flash(loops[l].bulbs[i - 1])
                    onTouch?()
                }
            }
        }
        if hit { run() }
    }

    private static func distance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y, length = dx * dx + dy * dy
        let t = length == 0 ? 0 : max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / length))
        return hypot(p.x - a.x - t * dx, p.y - a.y - t * dy)
    }

    private func flash(_ bulb: Bulb) {
        let pop = CAKeyframeAnimation(keyPath: "transform.scale")
        pop.values = [1, 2.0, 1]
        pop.keyTimes = [0, 0.18, 1]
        pop.duration = 0.55
        bulb.glow.add(pop, forKey: "pop")
    }

    /// A breath of wind.
    func gust() {
        guard window?.occlusionState.contains(.visible) == true else { return }
        let push = CGFloat.random(in: 0.5...1.1) * (Bool.random() ? 1 : -1)
        for l in loops.indices where loops[l].lift < 0.5 {
            for i in 1..<loops[l].knots.count - 1 { loops[l].knots[i].oldX -= push * CGFloat.random(in: 0.6...1.2) }
            loops[l].calm = false
        }
        run()
    }

    /// Which stretches of the menu bar have a window right below them.
    func makeRoom(for taken: [ClosedRange<CGFloat>]) {
        var changed = false
        for i in loops.indices {
            let covered = taken.contains { $0.upperBound > loops[i].minX + 10 && $0.lowerBound < loops[i].maxX - 10 }
            let target: CGFloat = covered ? 1 : 0
            if loops[i].target != target { loops[i].target = target; loops[i].calm = false; changed = true }
            if let notch, loops[i].minX == notch.lowerBound, loops[i].maxX == notch.upperBound {
                CATransaction.begin()
                CATransaction.setAnimationDuration(0.35)
                rim.forEach { $0.holder.opacity = covered ? 1 : 0 }
                CATransaction.commit()
            }
        }
        if changed { run() }
    }

    private func run() {
        guard link == nil else { return }
        let link = displayLink(target: self, selector: #selector(tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 40, maximum: 60, preferred: 60)
        link.add(to: .main, forMode: .common)
        self.link = link
        clock = 0
    }

    @objc private func tick(_ link: CADisplayLink) {
        // Two steps per frame at 60, more if a frame was late.
        let steps = clock == 0 ? 1 : max(1, min(4, Int(((link.timestamp - clock) * 60).rounded())))
        clock = link.timestamp
        var busy = false
        quietly {
            for i in loops.indices where !loops[i].calm {
                for _ in 0..<steps {
                    Self.swing(&loops[i].knots, rest: loops[i].rest, damping: 0.985)
                    loops[i].lift += (loops[i].target - loops[i].lift) * 0.13
                }
                let moving = loops[i].knots.reduce(CGFloat(0)) { max($0, abs($1.x - $1.oldX) + abs($1.y - $1.oldY)) }
                if moving < 0.035, abs(loops[i].lift - loops[i].target) < 0.004 {
                    loops[i].calm = true
                    loops[i].lift = loops[i].target
                    for k in loops[i].knots.indices { loops[i].knots[k].oldX = loops[i].knots[k].x; loops[i].knots[k].oldY = loops[i].knots[k].y }
                }
                place(i)
                busy = busy || !loops[i].calm
            }
        }
        if !busy { link.invalidate(); self.link = nil }
    }

    // MARK: Twinkling

    /// `calm` twinkles less often, for while you work.
    func setTwinkling(_ on: Bool, calm: Bool = false) {
        let pause = calm ? 6 : 1.6
        if on ? twinkle?.timeInterval == pause : twinkle == nil { return }
        twinkle?.invalidate()
        twinkle = nil
        guard on else { return }
        let timer = Timer(timeInterval: pause, repeats: true) { [weak self] _ in self?.sparkle() }
        timer.tolerance = 0.3
        RunLoop.main.add(timer, forMode: .common)
        twinkle = timer
    }

    /// Every third light dims and comes back; the next beat it's the next one's turn. It's done in
    /// a few quick steps: a running animation would keep the whole screen redrawing.
    private func sparkle() {
        guard window?.occlusionState.contains(.visible) == true else { return }
        beat += 1
        let turn = beat % 3
        let all = loops.filter { $0.lift < 0.9 }.flatMap(\.bulbs) + rim.filter { $0.holder.opacity > 0 }
        let chosen = all.enumerated().filter { $0.offset % 3 == turn }.map(\.element)
        for (delay, glow, body) in [(0.0, 0.60, 0.85), (0.07, 0.18, 0.60), (0.55, 0.55, 0.80), (0.62, 1.0, 1.0)] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                self?.quietly { chosen.forEach { $0.glow.opacity = Float(glow); $0.body.opacity = Float(body) } }
            }
        }
    }
}

/// The see-through window that holds the lights. Clicks go straight through it.
final class LightsWindow: NSPanel {
    let view: LightsView

    init(screen: NSScreen, colors: LightColors) {
        let bar = Self.barHeight(screen)
        let notch: ClosedRange<CGFloat>?
        if screen.safeAreaInsets.top > 0, let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea {
            notch = (left.maxX - screen.frame.minX)...(right.minX - screen.frame.minX)
        } else {
            notch = nil
        }
        view = LightsView(width: screen.frame.width, notch: notch, colors: colors)
        let frame = CGRect(x: screen.frame.minX, y: screen.frame.maxY - bar - LightsView.height, width: screen.frame.width, height: LightsView.height)
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        contentView = view
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue - 1)  // under menus and the notch drawer
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        setFrame(frame, display: false)
    }

    static func barHeight(_ screen: NSScreen) -> CGFloat {
        let bar = screen.frame.maxY - screen.visibleFrame.maxY
        return bar > 10 ? bar : max(24, screen.safeAreaInsets.top)
    }
}
