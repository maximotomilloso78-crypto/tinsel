import AppKit

@main
enum Main {
    static func main() {
        let arguments = CommandLine.arguments
        if let i = arguments.firstIndex(of: "--render"), i + 1 < arguments.count {
            Preview.render(into: URL(fileURLWithPath: arguments[i + 1]))
            return
        }
        if let i = arguments.firstIndex(of: "--icon"), i + 1 < arguments.count {
            Preview.icon(into: URL(fileURLWithPath: arguments[i + 1]))
            return
        }
        let app = NSApplication.shared
        let tinsel = Tinsel()
        app.delegate = tinsel
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(tinsel) { app.run() }
    }
}
