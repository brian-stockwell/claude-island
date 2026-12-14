import Foundation

/// Tiny append-only log at ~/Library/Application Support/ClaudeIsland/island.log (capped at 256 KB).
/// Records alert decisions so behaviour can be checked after the fact. No prompt text is written.
enum IslandLog {
    private static let url = AppPaths.support.appendingPathComponent("island.log")
    private static let q = DispatchQueue(label: "island.log")
    nonisolated(unsafe) private static let formatter = ISO8601DateFormatter()

    static func write(_ line: String) {
        let stamp = formatter.string(from: Date())
        let data = Data("\(stamp) \(line)\n".utf8)
        q.async {
            let fm = FileManager.default
            if let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 256 * 1024 {
                try? fm.removeItem(at: url)
            }
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(data); try? h.close()
            } else {
                try? data.write(to: url)
            }
        }
    }
}
