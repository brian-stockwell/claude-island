import AppKit
import IslandCore

// Command-line modes (no window, no Dock icon, no menu bar item), for tests and docs:
//   ClaudeIsland --hooks status|install|uninstall <settings.json> <support dir> [<hook source>]
//   ClaudeIsland --render-onboarding <dir>      every tour page to PNG (offscreen ImageRenderer)
let args = CommandLine.arguments
if args.count >= 2, let code = CLI.run(Array(args.dropFirst())) {
    exit(code)
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)   // no Dock icon (LSUIElement=1 in the bundle too)
    app.run()
}

enum CLI {
    /// nil: not a CLI invocation (launch the app normally).
    static func run(_ a: [String]) -> Int32? {
        switch a.first {
        case "--hooks":
            guard a.count >= 4 else { return usage() }
            let inst = HookInstaller(settings: URL(fileURLWithPath: a[2]), support: URL(fileURLWithPath: a[3], isDirectory: true))
            do {
                switch a[1] {
                case "status":
                    print(inst.status())
                case "install":
                    guard a.count >= 5 else { return usage() }
                    let r = try inst.install(hookSource: URL(fileURLWithPath: a[4]))
                    if let b = r.backup { print("backup: \(b.path)") }
                    print(r.message)
                case "uninstall":
                    let r = try inst.uninstall()
                    if let b = r.backup { print("backup: \(b.path)") }
                    print(r.message)
                default: return usage()
                }
                return 0
            } catch {
                FileHandle.standardError.write(Data("ClaudeIsland: \(error)\n".utf8))
                return 1
            }
        case "--render-onboarding":
            guard a.count >= 2 else { return usage() }
            return MainActor.assumeIsolated {
                NSApplication.shared.setActivationPolicy(.prohibited)   // never shows anything
                return OnboardingWindow.render(to: URL(fileURLWithPath: a[1], isDirectory: true))
            }
        default:
            return nil   // e.g. -NSDocumentRevisionsDebugMode from Xcode: just launch
        }
    }

    static func usage() -> Int32 {
        FileHandle.standardError.write(Data("""
        usage: ClaudeIsland --hooks status|install|uninstall <settings.json> <support dir> [<hook source>]
               ClaudeIsland --render-onboarding <dir>

        """.utf8))
        return 2
    }
}
