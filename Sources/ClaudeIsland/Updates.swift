import AppKit
import Sparkle
import IslandCore

/// Sparkle 2 auto-updates, on only in public release builds (see UpdatePolicy). Local builds are
/// signed with the owner's development identity; letting them update would swap that build for an
/// ad-hoc signed public one and macOS would forget its permissions, so they never start the updater.
@MainActor
final class Updates: NSObject, SPUStandardUserDriverDelegate {
    static let shared = Updates()
    let decision = UpdatePolicy.decide(info: Bundle.main.infoDictionary ?? [:])
    private var controller: SPUStandardUpdaterController?

    var enabled: Bool { controller != nil }
    var menuTitle: String { "Check for Updates\u{2026}" }
    var disabledHelp: String { "Updates are off in this local build. Public releases update themselves." }

    /// Call once at launch.
    func start() {
        switch decision {
        case .enabled:
            controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: self)
            IslandLog.write("updates: on (Sparkle, daily check, feed \(Bundle.main.infoDictionary?["SUFeedURL"] ?? "?"))")
        case .disabled(let why):
            IslandLog.write("updates: off - \(why)")
        }
    }

    func checkForUpdates() {
        guard let controller else { return }
        NSApp.activate(ignoringOtherApps: true)
        controller.checkForUpdates(nil)
    }

    // A menu bar app with no Dock icon: let Sparkle show scheduled update alerts gently.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }
}
