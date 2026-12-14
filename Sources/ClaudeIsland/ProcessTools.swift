import AppKit
import Darwin

/// Process lookups via sysctl (no subprocesses, no permissions needed).
enum ProcessTools {
    static func isAlive(_ pid: Int32) -> Bool {
        guard pid > 1 else { return false }
        return kill(pid, 0) == 0 || errno == EPERM
    }

    private static func kinfo(_ pid: Int32) -> kinfo_proc? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
        guard sysctl(&mib, 4, &info, &size, nil, 0) == 0, size > 0 else { return nil }
        return info
    }

    static func parent(of pid: Int32) -> Int32? {
        guard let k = kinfo(pid) else { return nil }
        let pp = k.kp_eproc.e_ppid
        return pp > 0 ? pp : nil
    }

    /// "/dev/ttys003" for a process attached to a terminal, else nil.
    static func tty(of pid: Int32) -> String? {
        guard let k = kinfo(pid) else { return nil }
        let dev = k.kp_eproc.e_tdev
        guard dev != -1, dev != 0, let name = devname(dev, S_IFCHR) else { return nil }
        return "/dev/" + String(cString: name)
    }

    /// Walks up the parent chain to the first GUI app (Terminal, iTerm2, Ghostty, Claude, VS Code…).
    static func owningApp(of pid: Int32) -> NSRunningApplication? {
        var cur: Int32? = pid
        var hops = 0
        while let p = cur, p > 1, hops < 30 {
            if let app = NSRunningApplication(processIdentifier: p), app.bundleIdentifier != nil,
               app.activationPolicy != .prohibited {
                return app
            }
            cur = parent(of: p)
            hops += 1
        }
        return nil
    }
}
