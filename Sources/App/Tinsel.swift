import AppKit
import ServiceManagement
import IOKit.ps

/// What the user picked, kept between launches.
struct Choices {
    private let store = UserDefaults.standard
    init() {
        store.register(defaults: ["scene": true, "snowfall": Snowfall.steady.rawValue, "alwaysNight": false, "lights": true,
                                  "lightColors": LightColors.classic.rawValue, "bells": false, "caps": true])
    }
    var scene: Bool { get { store.bool(forKey: "scene") } nonmutating set { store.set(newValue, forKey: "scene") } }
    var alwaysNight: Bool { get { store.bool(forKey: "alwaysNight") } nonmutating set { store.set(newValue, forKey: "alwaysNight") } }
    var lights: Bool { get { store.bool(forKey: "lights") } nonmutating set { store.set(newValue, forKey: "lights") } }
    var bells: Bool { get { store.bool(forKey: "bells") } nonmutating set { store.set(newValue, forKey: "bells") } }
    var caps: Bool { get { store.bool(forKey: "caps") } nonmutating set { store.set(newValue, forKey: "caps") } }
    var snowfall: Snowfall {
        get { Snowfall(rawValue: store.integer(forKey: "snowfall")) ?? .steady } nonmutating set { store.set(newValue.rawValue, forKey: "snowfall") }
    }
    var colors: LightColors {
        get { LightColors(rawValue: store.integer(forKey: "lightColors")) ?? .classic } nonmutating set { store.set(newValue.rawValue, forKey: "lightColors") }
    }
}

final class Tinsel: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let choices = Choices()
    private let caps = SnowCaps()
    private let bells = Bells()
    private var item: NSStatusItem?
    private var scenes: [(screen: CGRect, window: SceneWindow)] = []
    private var strings: [(screen: CGRect, window: LightsWindow)] = []
    private var pulse: Timer?
    private var monitors: [Any] = []
    private var countdown = Countdown.on(Date())
    private var asleep = false, covered = false
    private var beats = 0
    private var open: [OpenWindow] = []
    /// When the desktop was last looked at: the pointer moved over it, or it came into view.
    private var lastGlance = Date()
    private var nextWake = Date.distantPast
    private var nextFlight = Date().addingTimeInterval(14)
    private var nextGust = Date().addingTimeInterval(20)

    func applicationDidFinishLaunching(_ note: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item?.button?.image = NSImage(systemSymbolName: "snowflake", accessibilityDescription: "Tinsel")
        let menu = NSMenu()
        menu.delegate = self
        item?.menu = menu

        build()

        let center = NotificationCenter.default, workspace = NSWorkspace.shared.notificationCenter
        center.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
        center.addObserver(self, selector: #selector(look), name: .NSProcessInfoPowerStateDidChange, object: nil)
        workspace.addObserver(self, selector: #selector(spaceChanged), name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
        workspace.addObserver(self, selector: #selector(soon), name: NSWorkspace.didActivateApplicationNotification, object: nil)
        workspace.addObserver(self, selector: #selector(sleep), name: NSWorkspace.screensDidSleepNotification, object: nil)
        workspace.addObserver(self, selector: #selector(wake), name: NSWorkspace.screensDidWakeNotification, object: nil)
        let system = DistributedNotificationCenter.default()
        system.addObserver(self, selector: #selector(sleep), name: .init("com.apple.screenIsLocked"), object: nil)
        system.addObserver(self, selector: #selector(wake), name: .init("com.apple.screenIsUnlocked"), object: nil)

        watchPointer()
        start()
    }

    // MARK: Windows

    private func palette() -> Palette {
        if choices.alwaysNight { return .night }
        let now = Calendar.current.dateComponents([.hour, .minute], from: Date())
        // In steps of five minutes, so the scenery isn't repainted more often than anyone could notice.
        return .at(hour: Double(now.hour ?? 0) + Double((now.minute ?? 0) / 5 * 5) / 60)
    }

    private func build() {
        scenes.forEach { $0.window.view.set(.hidden, rate: 24); $0.window.orderOut(nil) }
        strings.forEach { $0.window.view.setTwinkling(false); $0.window.orderOut(nil) }
        scenes = []; strings = []
        countdown = .on(Date())
        for screen in NSScreen.screens {
            if choices.scene, let window = SceneWindow(screen: screen, palette: palette(), countdown: countdown) {
                window.view.scene.snowfall = choices.snowfall
                window.view.scene.onLanding = { [weak self] id, x in self?.caps.land(on: id, x: screen.frame.minX + CGFloat(x)) }
                window.view.drawOnce()
                window.orderFrontRegardless()
                scenes.append((screen.frame, window))
            }
            if choices.lights {
                let window = LightsWindow(screen: screen, colors: choices.colors)
                window.view.onTouch = { [weak self] in
                    guard let self, self.choices.bells else { return }
                    self.bells.ring()
                }
                window.orderFrontRegardless()
                strings.append((screen.frame, window))
            }
        }
        look()
    }

    @objc private func screensChanged() { caps.clear(); build() }
    @objc private func spaceChanged() { caps.clear(); soon() }
    @objc private func soon() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in self?.look() } }
    @objc private func sleep() { asleep = true; stop() }
    @objc private func wake() { asleep = false; start() }

    // MARK: Once a second

    private func start() {
        guard pulse == nil else { return }
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in self?.beat() }
        timer.tolerance = 0.25
        RunLoop.main.add(timer, forMode: .common)
        pulse = timer
        look()
    }

    private func stop() {
        pulse?.invalidate()
        pulse = nil
        scenes.forEach { $0.window.view.set(.hidden, rate: 24) }
        strings.forEach { $0.window.view.setTwinkling(false) }
    }

    private func beat() {
        look()
        beats += 1
        let now = Date()
        if beats % 20 == 0 {
            let next = Countdown.on(now)
            if next != countdown { countdown = next; scenes.forEach { $0.window.view.scene.show(next) } }
            let colors = palette()
            scenes.forEach { $0.window.view.scene.recolor(colors) }
        }
        if now > nextFlight, let scene = scenes.first?.window.view, scene.isMoving {
            scene.scene.fly()
            nextFlight = now.addingTimeInterval(Countdown.isChristmasEve(now) ? 240 : 720)
        }
        if now > nextGust {
            strings.forEach { $0.window.view.gust() }
            nextGust = now.addingTimeInterval(.random(in: 35...70))
        }
        if beats % 5 == 0, choices.caps, choices.snowfall != .none, !covered, !(scenes.first?.window.view.isMoving ?? false) { caps.drift() }
    }

    /// Looks at which windows are open and makes everything fit around them.
    @objc private func look() {
        guard !asleep else { return }
        let windows = OpenWindow.all()
        open = windows
        var lively = false
        if choices.caps { caps.update(windows) }
        let saving = ProcessInfo.processInfo.isLowPowerModeEnabled
        let wasCovered = covered
        covered = true
        for (screen, window) in scenes {
            let hidden = Self.isCovered(screen, by: windows)
            if covered, !hidden, wasCovered { lastGlance = Date() }
            covered = covered && hidden
            let ledges = SnowCaps.roomy(windows).filter { $0.frame.intersects(screen) }.map {
                Ledge(id: $0.id, minX: Float($0.frame.minX - screen.minX), maxX: Float($0.frame.maxX - screen.minX), y: Float($0.frame.maxY - screen.minY))
            }
            window.view.scene.ledges = ledges
            // Plugged in with nothing open, it keeps moving. Otherwise it moves while you look at
            // the desktop and rests while you work.
            let bare = !windows.contains { $0.frame.intersects(screen) }, plugged = Self.isPluggedIn
            let recent = Date().timeIntervalSince(lastGlance) < (plugged ? 45 : 20)
            let moving = recent || (bare && plugged) || window.view.scene.isFlying
            window.view.set(hidden || saving ? .hidden : moving ? .moving : .resting, rate: 24)
            lively = lively || (moving && !hidden && !saving)
        }
        if scenes.isEmpty { covered = false }
        for (screen, window) in strings {
            let bottom = window.frame.maxY
            let taken = windows.filter { $0.frame.intersects(screen) && $0.frame.maxY > bottom - 30 && $0.frame.minY < bottom - 40 }
                .map { ($0.frame.minX - screen.minX)...($0.frame.maxX - screen.minX) }
            window.view.makeRoom(for: taken)
            // Nothing over full-screen apps: a film should stay a film.
            let fullScreen = windows.contains {
                $0.frame.minX <= screen.minX + 1 && $0.frame.maxX >= screen.maxX - 1 && $0.frame.minY <= screen.minY + 1 && $0.frame.maxY >= bottom - 1
            }
            window.alphaValue = fullScreen ? 0 : 1
            window.view.setTwinkling(!saving && !fullScreen, calm: !lively)
        }
    }

    private static var isPluggedIn: Bool {
        let info = IOPSCopyPowerSourcesInfo().takeRetainedValue()
        return IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? != kIOPMBatteryPowerKey
    }

    /// True when open windows hide (nearly) all of the desktop, so there's no point in moving it.
    private static func isCovered(_ screen: CGRect, by windows: [OpenWindow]) -> Bool {
        var seen = 0
        let columns = 16, rows = 10
        for i in 0..<columns {
            for j in 0..<rows {
                let p = CGPoint(x: screen.minX + screen.width * (CGFloat(i) + 0.5) / CGFloat(columns),
                                y: screen.minY + (screen.height - 40) * (CGFloat(j) + 0.5) / CGFloat(rows))
                if !windows.contains(where: { $0.frame.contains(p) }) { seen += 1 }
            }
        }
        return seen <= 3
    }

    // MARK: Pointer

    private func watchPointer() {
        // Watching the pointer needs no permission. Keys are never watched.
        if let m = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged], handler: { [weak self] event in
            guard let self else { return }
            let p = NSEvent.mouseLocation
            for (screen, window) in self.scenes where screen.contains(p) {
                window.view.scene.pointer = SIMD2(Float((p.x - screen.midX) / screen.width * 2), Float((p.y - screen.midY) / screen.height * 2))
            }
            if !self.open.contains(where: { $0.frame.contains(p) }) {
                self.lastGlance = Date()
                if let scene = self.scenes.first?.window.view, !scene.isMoving, Date() > self.nextWake {
                    self.nextWake = Date().addingTimeInterval(0.5)
                    self.look()
                }
            }
            for (_, window) in self.strings {
                let inside = window.frame.insetBy(dx: 0, dy: -12).contains(p)
                window.view.pointer(at: inside ? CGPoint(x: p.x - window.frame.minX, y: p.y - window.frame.minY) : nil)
            }
            if event.type == .leftMouseDragged, self.choices.caps { self.caps.dragged() }
        }) { monitors.append(m) }
        if let m = NSEvent.addGlobalMonitorForEvents(matching: .leftMouseUp, handler: { [weak self] _ in self?.soon() }) { monitors.append(m) }
    }

    // MARK: Menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let title = NSMenuItem(title: Countdown.on(Date()).sentence, action: nil, keyEquivalent: "")
        title.isEnabled = false
        menu.addItem(title)
        menu.addItem(.separator())
        menu.addItem(Choice("Winter Scene", on: choices.scene) { [unowned self] in choices.scene.toggle(); build() })
        menu.addItem(submenu("Snowfall", Snowfall.allCases.map { level in
            Choice(level.title, on: choices.snowfall == level) { [unowned self] in
                choices.snowfall = level
                scenes.forEach { $0.window.view.scene.snowfall = level }
            }
        }))
        menu.addItem(Choice("Always Night", on: choices.alwaysNight) { [unowned self] in
            choices.alwaysNight.toggle()
            let colors = palette()
            scenes.forEach { $0.window.view.scene.recolor(colors) }
        })
        menu.addItem(.separator())
        menu.addItem(Choice("String Lights", on: choices.lights) { [unowned self] in choices.lights.toggle(); build() })
        menu.addItem(submenu("Light Colors", LightColors.allCases.map { colors in
            Choice(colors.title, on: choices.colors == colors) { [unowned self] in
                choices.colors = colors
                strings.forEach { $0.window.view.use(colors) }
            }
        }))
        menu.addItem(Choice("Ring Bells When Touched", on: choices.bells) { [unowned self] in choices.bells.toggle() })
        menu.addItem(.separator())
        menu.addItem(Choice("Snow on Windows", on: choices.caps) { [unowned self] in
            choices.caps.toggle()
            if !choices.caps { caps.shake() }
        })
        menu.addItem(Choice("Shake Off the Snow") { [unowned self] in caps.shake() })
        menu.addItem(Choice("Send the Sleigh") { [unowned self] in lastGlance = Date(); scenes.forEach { $0.window.view.scene.fly() }; look() })
        menu.addItem(.separator())
        menu.addItem(Choice("Open at Login", on: SMAppService.mainApp.status == .enabled) {
            if SMAppService.mainApp.status == .enabled { try? SMAppService.mainApp.unregister() } else { try? SMAppService.mainApp.register() }
        })
        menu.addItem(NSMenuItem(title: "Quit Tinsel", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
    }

    private func submenu(_ title: String, _ items: [NSMenuItem]) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = NSMenu()
        items.forEach { item.submenu?.addItem($0) }
        return item
    }
}

/// A menu item that runs a closure, with a check mark when it's on.
final class Choice: NSMenuItem {
    private let run: () -> Void
    init(_ title: String, on: Bool = false, run: @escaping () -> Void) {
        self.run = run
        super.init(title: title, action: #selector(pick), keyEquivalent: "")
        target = self
        state = on ? .on : .off
    }
    required init(coder: NSCoder) { fatalError("not used") }
    @objc private func pick() { run() }
}
