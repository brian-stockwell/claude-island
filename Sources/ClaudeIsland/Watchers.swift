import Foundation
import CoreServices
import IslandCore

/// Thin FSEvents wrapper: calls back with changed file paths. Kernel-driven, no polling.
final class FileWatcher {
    private var stream: FSEventStreamRef?
    private let handler: ([String]) -> Void
    private let queue: DispatchQueue

    init(paths: [String], queue: DispatchQueue, latency: CFTimeInterval = 0.25, handler: @escaping ([String]) -> Void) {
        self.handler = handler
        self.queue = queue
        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                       retain: nil, release: nil, copyDescription: nil)
        let cb: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let me = Unmanaged<FileWatcher>.fromOpaque(info).takeUnretainedValue()
            let arr = Unmanaged<CFArray>.fromOpaque(paths).takeUnretainedValue() as? [String] ?? []
            me.handler(Array(arr.prefix(count)))
        }
        let flags = UInt32(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer)
        stream = FSEventStreamCreate(nil, cb, &ctx, paths as CFArray,
                                     FSEventStreamEventId(kFSEventStreamEventIdSinceNow), latency, flags)
        if let stream {
            FSEventStreamSetDispatchQueue(stream, queue)
            FSEventStreamStart(stream)
        }
    }

    deinit {
        if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) }
    }
}

/// Fallback data source for sessions that never send hook events (e.g. hooks not installed yet):
/// tails ~/.claude/projects/<dir>/<session>.jsonl and ~/.claude/sessions/<pid>.json.
final class FallbackWatcher {
    private let queue = DispatchQueue(label: "island.fallback")
    private var watcher: FileWatcher?
    private var offsets: [String: UInt64] = [:]
    private let projects: String
    private let registry: String
    /// Session id -> skip its transcript while the file is not modified after this date
    /// (SessionStore.transcriptSkip, pushed from main; read only on `queue`).
    private var skip: [String: Date] = [:]
    private let deliver: ([HookEvent], _ replay: Bool) -> Void
    private let deliverRegistry: ([RegistryEntry]) -> Void
    static let freshWindow: TimeInterval = 10 * 60
    static let replayBytes: UInt64 = 256 * 1024

    init(deliver: @escaping ([HookEvent], Bool) -> Void,
         deliverRegistry: @escaping ([RegistryEntry]) -> Void) {
        projects = AppPaths.claudeHome.appendingPathComponent("projects").path
        registry = AppPaths.claudeHome.appendingPathComponent("sessions").path
        self.deliver = deliver
        self.deliverRegistry = deliverRegistry
    }

    func setSkip(_ m: [String: Date]) {
        queue.async { [self] in skip = m }
    }

    func start() {
        queue.async { [self] in
            scanRegistry()
            initialTranscriptScan()
            watcher = FileWatcher(paths: [projects, registry], queue: queue) { [weak self] paths in
                self?.changed(paths)
            }
        }
    }

    /// Bound `offsets`: forget transcripts that have been quiet for a day (re-adopted only if fresh).
    private func pruneOffsets() {
        guard offsets.count > 200 else { return }
        let cutoff = Date().addingTimeInterval(-24 * 3600)
        for p in offsets.keys {
            let m = (try? FileManager.default.attributesOfItem(atPath: p))?[.modificationDate] as? Date
            if m == nil || m! < cutoff { offsets.removeValue(forKey: p) }
        }
    }

    private func changed(_ paths: [String]) {
        pruneOffsets()
        var registryTouched = false
        for p in Set(paths) {
            if p.hasPrefix(registry + "/") { registryTouched = true; continue }
            if isTopLevelTranscript(p) { tail(p, fresh: false) }
        }
        if registryTouched { scanRegistry() }
    }

    private func isTopLevelTranscript(_ p: String) -> Bool {
        guard p.hasSuffix(".jsonl"), p.hasPrefix(projects + "/") else { return false }
        let rel = p.dropFirst(projects.count + 1)
        return rel.split(separator: "/").count == 2   // <dir>/<session>.jsonl, not subagents
    }

    private func initialTranscriptScan() {
        let fm = FileManager.default
        guard let dirs = try? fm.contentsOfDirectory(atPath: projects) else { return }
        let cutoff = Date().addingTimeInterval(-Self.freshWindow)
        for d in dirs {
            let dir = projects + "/" + d
            guard let files = try? fm.contentsOfDirectory(atPath: dir) else { continue }
            for f in files where f.hasSuffix(".jsonl") {
                let p = dir + "/" + f
                if let m = (try? fm.attributesOfItem(atPath: p))?[.modificationDate] as? Date, m > cutoff {
                    tail(p, fresh: true)
                }
            }
        }
    }

    private func tail(_ path: String, fresh: Bool) {
        let sid = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        let mtime = { (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date }
        // Hook-owned or ended sessions (no activity since the end): not worth reading. The store
        // applies the same rule again on main, so a not-yet-pushed update only costs a parse.
        if let until = skip[sid], until == .distantFuture || (mtime() ?? .distantPast) <= until {
            offsets.removeValue(forKey: path); return
        }
        guard let fh = FileHandle(forReadingAtPath: path) else { return }
        defer { try? fh.close() }
        let size = (try? fh.seekToEnd()) ?? 0
        var replay = false
        var start: UInt64
        if let o = offsets[path] {
            start = o > size ? 0 : o   // truncated/rewritten: start over
        } else {
            // First sight: only adopt recently active sessions, and replay just the tail.
            if !fresh {
                guard let m = mtime(), Date().timeIntervalSince(m) < Self.freshWindow else { return }
            }
            start = size > Self.replayBytes ? size - Self.replayBytes : 0
            replay = true
        }
        guard size > start else { offsets[path] = size; return }
        try? fh.seek(toOffset: start)
        guard var chunk = try? fh.read(upToCount: Int(size - start)) else { return }
        var base = start
        if replay && start > 0, let nl = chunk.firstIndex(of: 0x0A) {   // drop the partial first line
            let dropped = nl - chunk.startIndex + 1
            chunk = chunk.subdata(in: chunk.index(after: nl)..<chunk.endIndex)
            base += UInt64(dropped)
        }
        // Only consume whole lines; a half-written last line is re-read next time.
        guard let lastNL = chunk.lastIndex(of: 0x0A) else { return }
        let whole = chunk[chunk.startIndex...lastNL]
        offsets[path] = base + UInt64(whole.count)
        var events: [HookEvent] = []
        for line in whole.split(separator: 0x0A) where !line.isEmpty {
            events += TranscriptParser.events(fromLine: Data(line)).map { var e = $0; e.transcriptPath = path; return e }
        }
        if !events.isEmpty {
            DispatchQueue.main.async { [deliver] in deliver(events, replay) }
        }
    }

    private func scanRegistry() {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(atPath: registry) else { return }
        var entries: [RegistryEntry] = []
        for f in files where f.hasSuffix(".json") {
            if let d = fm.contents(atPath: registry + "/" + f), let e = RegistryEntry.parse(d),
               ProcessTools.isAlive(e.pid) {
                entries.append(e)
            }
        }
        DispatchQueue.main.async { [deliverRegistry] in deliverRegistry(entries) }
    }
}
