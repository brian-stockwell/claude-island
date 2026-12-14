import AppKit
import IslandCore

/// "Bring this session forward."
/// - Terminal.app / iTerm2: select the tab whose tty matches the Claude process (AppleScript).
/// - Other terminals (Ghostty, WezTerm, kitty, VS Code…): activate the app.
/// - Desktop Code tab: open the desktop app's deep link for that session, else just activate it.
/// - Task Autopilot run: ask Task Autopilot to bring that run's card forward (it only ever shows a card).
@MainActor
enum Jump {
    /// Task Autopilot's bundle ID (its Support/Info.plist).
    static let taskAutopilotID = "com.markveltre.TaskAutopilot"

    static func go(_ s: Session) {
        if let url = DeepLink.taskAutopilotRun(s.id) {
            // Only to a running Task Autopilot (the link must never be what launches it), and without activating
            // it: Task Autopilot decides itself whether its card takes focus. Still through NSWorkspace, so the
            // event's sender pid is this app's (Task Autopilot checks the sender's bundle ID).
            guard let ta = NSRunningApplication.runningApplications(withBundleIdentifier: taskAutopilotID).first,
                  let app = ta.bundleURL else { return }
            let config = NSWorkspace.OpenConfiguration()
            config.activates = false
            NSWorkspace.shared.open([url], withApplicationAt: app, configuration: config)
            return
        }
        let owner = s.pid.flatMap { ProcessTools.owningApp(of: $0) }
        if s.entrypoint == .desktop || owner?.bundleIdentifier == ClaudeDesktop.bundleID {
            desktop(s); return
        }
        guard let pid = s.pid, let owner else { return }
        let tty = ProcessTools.tty(of: pid)
        switch owner.bundleIdentifier {
        case "com.apple.Terminal":
            if let tty { runScript(terminalScript(tty: tty)); return }
        case "com.googlecode.iterm2":
            if let tty { runScript(itermScript(tty: tty)); return }
        default: break
        }
        owner.activate()
    }

    private static func desktop(_ s: Session) {
        let app = NSRunningApplication.runningApplications(withBundleIdentifier: ClaudeDesktop.bundleID).first
        app?.activate()
        // Verified live (desktop log: "LocalSessions.setFocusedSession: sessionId=local_..."):
        // claude://code/continue?session=local_<uuid> focuses that local session. The app itself only
        // accepts ids matching ^local_[A-Za-z0-9-]{1,64}$ there; claude://code/<id> rejects local ids.
        if let url = DeepLink.desktopSession(s.hostSessionId) {
            NSWorkspace.shared.open(url)
            return
        }
        if app == nil, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: ClaudeDesktop.bundleID) {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    static func terminalScript(tty: String) -> String {
        """
        tell application "Terminal"
          repeat with w in windows
            repeat with t in tabs of w
              if tty of t is "\(tty)" then
                set selected of t to true
                set index of w to 1
                activate
                return
              end if
            end repeat
          end repeat
          activate
        end tell
        """
    }

    static func itermScript(tty: String) -> String {
        """
        tell application "iTerm2"
          repeat with w in windows
            repeat with t in tabs of w
              repeat with s in sessions of t
                if tty of s is "\(tty)" then
                  select w
                  select t
                  select s
                  activate
                  return
                end if
              end repeat
            end repeat
          end repeat
          activate
        end tell
        """
    }

    /// osascript in a child process so a slow Automation prompt never blocks the UI.
    private static func runScript(_ src: String) {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        p.arguments = ["-e", src]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        try? p.run()
    }
}
