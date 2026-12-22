import AppKit
import QuartzCore

/// An open window of some other app, as the window server reports it. Only its place and size
/// are read, never what's in it.
struct OpenWindow: Equatable {
    var id: Int
    var frame: CGRect

    /// Ordinary windows on screen, front to back.
    static func all() -> [OpenWindow] {
        let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        let me = Int(ProcessInfo.processInfo.processIdentifier)
        return list.compactMap { info in
            guard info[kCGWindowLayer as String] as? Int == 0, info[kCGWindowOwnerPID as String] as? Int != me,
                  (info[kCGWindowAlpha as String] as? Double ?? 1) > 0.5 else { return nil }
            return parse(info)
        }.filter { $0.frame.width >= 200 && $0.frame.height >= 110 }
    }

    static func frame(of id: Int) -> CGRect? {
        guard let list = CGWindowListCreateDescriptionFromArray([UInt32(id)].withUnsafeBufferPointer { ids -> CFArray in
            var values: [UnsafeRawPointer?] = ids.map { UnsafeRawPointer(bitPattern: UInt($0)) }
            return CFArrayCreate(nil, &values, values.count, nil)
        }) as? [[String: Any]], let info = list.first else { return nil }
        return parse(info)?.frame
    }

    private static func parse(_ info: [String: Any]) -> OpenWindow? {
        guard let id = info[kCGWindowNumber as String] as? Int, let box = info[kCGWindowBounds as String],
              let rect = CGRect(dictionaryRepresentation: box as! CFDictionary) else { return nil }
        // The window server counts from the top left of the main screen, AppKit from the bottom left.
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        return OpenWindow(id: id, frame: CGRect(x: rect.minX, y: top - rect.maxY, width: rect.width, height: rect.height))
    }
}

/// The snow lying on one window.
final class SnowCapView: NSView {
    static let step: CGFloat = 7, lip: CGFloat = 6, height: CGFloat = 26
    private(set) var depth: [CGFloat]
    private let limit: [CGFloat]
    private var dirty = false

    init(width: CGFloat, seed: Int) {
        let count = max(4, Int(width / Self.step) + 1)
        depth = Array(repeating: 0, count: count)
        var random = Seeded(UInt64(abs(seed) + 1))
        let a = random.value(0...6), b = random.value(0...6)
        limit = (0..<count).map { i in
            let x = CGFloat(i) * Self.step, edge = min(x, width - x)
            let taper = pow(max(0, min(1, (edge - 5) / 46)), 0.65)
            return taper * (10.5 + 3.0 * sin(x / 61 + a) + 2.0 * sin(x / 23 + b))
        }
        super.init(frame: CGRect(x: 0, y: 0, width: width, height: Self.height))
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    var amount: CGFloat { depth.reduce(0, +) / CGFloat(depth.count) }

    /// A flake lands `x` points from the window's left edge.
    func land(at x: CGFloat, size: CGFloat = 1) {
        let i = Int((x / Self.step).rounded()), before = depth
        for (offset, share) in [(0, 1.15), (-1, 0.8), (1, 0.8), (-2, 0.35), (2, 0.35)] {
            let k = i + offset
            guard depth.indices.contains(k) else { continue }
            depth[k] = min(limit[k], depth[k] + share * size)
        }
        // Steep heaps slide to the sides.
        for k in 1..<depth.count where abs(depth[k] - depth[k - 1]) > 2.4 {
            let extra = (depth[k] - depth[k - 1]) * 0.25
            depth[k] = min(limit[k], depth[k] - extra); depth[k - 1] = min(limit[k - 1], depth[k - 1] + extra)
        }
        if depth != before { dirty = true }
    }

    func refresh() {
        guard dirty else { return }
        dirty = false
        needsDisplay = true
    }

    override func draw(_ rect: NSRect) {
        guard let c = NSGraphicsContext.current?.cgContext, amount > 0.05 else { return }
        let r: CGFloat = 15
        func base(_ x: CGFloat) -> CGFloat {  // the window's rounded top edge
            let edge = min(x, bounds.width - x)
            guard edge < r else { return Self.lip }
            return Self.lip - (r - sqrt(max(0, r * r - (r - edge) * (r - edge))))
        }
        var top: [CGPoint] = [], bottom: [CGPoint] = []
        for (i, d) in depth.enumerated() where limit[i] > 0 {
            let x = CGFloat(i) * Self.step
            top.append(CGPoint(x: x, y: base(x) + d))
            // The snow hangs over the edge a little, more in some places.
            let hang = min(d * 0.40, 1.6 + 1.7 * (0.5 + 0.5 * sin(x / 9.5 + CGFloat(depth.count))))
            bottom.append(CGPoint(x: x, y: base(x) - hang))
        }
        guard top.count > 2, let first = bottom.first, let last = bottom.last else { return }
        func smooth(_ path: CGMutablePath, _ p: [CGPoint]) {
            for i in 1..<p.count { path.addQuadCurve(to: CGPoint(x: (p[i - 1].x + p[i].x) / 2, y: (p[i - 1].y + p[i].y) / 2), control: p[i - 1]) }
            path.addLine(to: p[p.count - 1])
        }
        let path = CGMutablePath()
        path.move(to: first)
        path.addLine(to: top[0])
        smooth(path, top)
        path.addLine(to: last)
        smooth(path, bottom.reversed())
        path.closeSubpath()
        c.saveGState()
        c.setShadow(offset: CGSize(width: 0, height: -1), blur: 2.5, color: CGColor(srgbRed: 0.05, green: 0.10, blue: 0.25, alpha: 0.40))
        c.addPath(path)
        c.setFillColor(hex(0xF4F8FF).cg())
        c.fillPath()
        c.restoreGState()
        c.saveGState()
        c.addPath(path)
        c.clip()
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [hex(0xB9CDED).cg(), hex(0xEEF4FF).cg(), hex(0xFFFFFF).cg()] as CFArray, locations: [0, 0.42, 1])!
        c.drawLinearGradient(g, start: CGPoint(x: 0, y: Self.lip - 4), end: CGPoint(x: 0, y: Self.lip + 11), options: [.drawsAfterEndLocation, .drawsBeforeStartLocation])
        c.restoreGState()
    }
}

/// Puts snow on open windows, and lets it slide off when they move.
final class SnowCaps {
    private final class Cap {
        let panel: NSPanel, view: SnowCapView
        var frame: CGRect
        init(_ window: OpenWindow) {
            frame = window.frame
            view = SnowCapView(width: window.frame.width, seed: window.id)
            panel = SnowCaps.panel(CGRect(x: frame.minX, y: frame.maxY - SnowCapView.lip, width: frame.width, height: SnowCapView.height))
            panel.contentView = view
        }
    }

    private var caps: [Int: Cap] = [:]
    private var order: [Int] = []
    private var places: [Int: CGRect] = [:]
    private var quietUntil = Date.distantPast
    private var lastDragCheck: TimeInterval = 0

    fileprivate static func panel(_ frame: CGRect) -> NSPanel {
        let panel = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.level = .normal
        panel.collectionBehavior = [.transient, .ignoresCycle]
        return panel
    }

    /// Windows with open sky above them, where snow can lie.
    static func roomy(_ windows: [OpenWindow]) -> [OpenWindow] {
        windows.filter { window in
            guard let screen = NSScreen.screens.first(where: { $0.frame.intersects(window.frame) }) else { return false }
            let bar = screen.frame.maxY - LightsWindow.barHeight(screen)
            return window.frame.maxY < bar - 20 && window.frame.maxY > screen.frame.minY + 90
        }
    }

    /// Matches the snow to the windows that are open now.
    func update(_ windows: [OpenWindow]) {
        let open = Self.roomy(windows)
        let ids = Set(open.map(\.id))
        for (id, cap) in caps where !ids.contains(id) {
            drop(cap, burst: Date() > quietUntil && !windows.contains { $0.id == id })
            caps[id] = nil
        }
        for window in open {
            if let cap = caps[window.id] {
                if cap.frame != window.frame {
                    drop(cap, burst: true)
                    caps[window.id] = nil
                }
            } else if places[window.id] == window.frame {  // still since the last look
                let cap = Cap(window)
                caps[window.id] = cap
                cap.panel.order(.above, relativeTo: window.id)
            }
        }
        places = Dictionary(open.map { ($0.id, $0.frame) }, uniquingKeysWith: { a, _ in a })
        let now = windows.map(\.id)
        if now != order {  // something came forward: put each window's snow right above it again
            order = now
            for window in open.reversed() { caps[window.id]?.panel.order(.above, relativeTo: window.id) }
        }
        caps.values.forEach { $0.view.refresh() }
    }

    func land(on id: Int, x: CGFloat) {
        guard let cap = caps[id] else { return }
        cap.view.land(at: x - cap.frame.minX)
    }

    /// A few seconds' worth of snow at once, for while the scene rests or is off.
    func drift() {
        for cap in caps.values {
            for _ in 0..<16 { cap.view.land(at: .random(in: 0...cap.frame.width)) }
        }
    }

    /// The pointer is dragging something: if it's a snowy window, the snow slides off at once.
    func dragged() {
        let now = ProcessInfo.processInfo.systemUptime
        guard !caps.isEmpty, now - lastDragCheck > 0.035 else { return }
        lastDragCheck = now
        for (id, cap) in caps {
            guard let frame = OpenWindow.frame(of: id), frame != cap.frame else { continue }
            drop(cap, burst: true)
            caps[id] = nil
            places[id] = nil
        }
    }

    func shake() {
        caps.values.forEach { drop($0, burst: true) }
        caps = [:]
        places = [:]
    }

    /// Takes the snow away without a show, e.g. when switching to another space.
    func clear() {
        quietUntil = Date().addingTimeInterval(1.5)
        caps.values.forEach { drop($0, burst: false) }
        caps = [:]
        places = [:]
    }

    private func drop(_ cap: Cap, burst: Bool) {
        cap.panel.orderOut(nil)
        if burst, cap.view.amount > 0.6 { Self.fall(from: cap.frame, amount: cap.view.amount) }
    }

    private static let clump: CGImage = SceneArt.canvas(CGRect(x: 0, y: 0, width: 24, height: 24), scale: 2) { c in
        let g = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!, colors: [hex(0xFFFFFF).cg(), hex(0xF1F6FF).cg(0.96), hex(0xDCE8FB).cg(0)] as CFArray, locations: [0, 0.62, 1])!
        for (x, y, r) in [(12.0, 12.0, 9.0), (8, 9, 6), (16, 10, 6), (12, 17, 5)] {
            c.drawRadialGradient(g, startCenter: CGPoint(x: x, y: y), startRadius: 0, endCenter: CGPoint(x: x, y: y), endRadius: r, options: [])
        }
    }.image

    /// Clumps and powder tumbling down from a window's top edge.
    private static func fall(from frame: CGRect, amount: CGFloat) {
        let reach: CGFloat = 420
        let panel = panel(CGRect(x: frame.minX - 60, y: frame.maxY - reach, width: frame.width + 120, height: reach + 70))
        panel.level = .floating
        let view = NSView(frame: CGRect(origin: .zero, size: panel.frame.size))
        view.wantsLayer = true
        panel.contentView = view
        let emitter = CAEmitterLayer()
        emitter.frame = view.bounds
        emitter.emitterShape = .line
        emitter.emitterPosition = CGPoint(x: view.bounds.midX, y: reach + 4)
        emitter.emitterSize = CGSize(width: frame.width - 24, height: 1)
        emitter.beginTime = CACurrentMediaTime()
        func cell(_ rate: CGFloat, _ scale: CGFloat, _ life: Float, _ speed: CGFloat, _ gravity: CGFloat) -> CAEmitterCell {
            let cell = CAEmitterCell()
            cell.contents = clump
            cell.contentsScale = 2
            cell.birthRate = Float(rate)
            cell.lifetime = life; cell.lifetimeRange = life * 0.35
            cell.scale = scale; cell.scaleRange = scale * 0.7; cell.scaleSpeed = -scale * 0.35
            cell.velocity = speed; cell.velocityRange = speed
            cell.emissionLongitude = .pi / 2; cell.emissionRange = .pi * 0.9
            cell.yAcceleration = -gravity
            cell.spin = 0; cell.spinRange = 5
            cell.alphaSpeed = -0.75 / life
            return cell
        }
        let much = frame.width / 900 * min(1.4, amount / 6 + 0.25)
        emitter.emitterCells = [cell(900 * much, 0.34, 1.0, 46, 620), cell(1500 * much, 0.13, 1.5, 62, 240)]
        view.layer?.addSublayer(emitter)
        panel.orderFrontRegardless()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.16) { emitter.birthRate = 0 }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.1) { panel.orderOut(nil) }
    }
}
