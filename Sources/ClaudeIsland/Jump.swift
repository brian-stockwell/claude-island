import AppKit
import IslandCore

/// "Bring this session forward."
/// - Terminal.app / iTerm2: select the tab whose tty matches the Claude process (AppleScript).
/// - Other terminals (Ghostty, WezTerm, kitty, VS Code…): activate the app.
/// - Desktop Code tab: open the desktop app's deep link for that session, else just activate it.
@MainActor
enum Jump {
    static func go(_ s: Session) {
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
