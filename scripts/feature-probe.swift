// Evidence for the hover preview, the finished summary and the quick key, against a scratch
// instance (own support dir, empty Claude home, no Focus prompt). Quit the real app first (two
// islands would overlap and only one can own the quick key); relaunch it afterwards.
//   swift scripts/feature-probe.swift <outdir>
// Needs the screen unlocked; posts synthetic mouse / key events and restores the cursor.
import AppKit

let out = CommandLine.arguments.dropFirst().first ?? "."
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().path
let hook = root + "/hooks/island-hook"
let T = NSTemporaryDirectory() + "island-feature-probe-\(getpid())"
let support = T + "/support", home = T + "/claude"
let fm = FileManager.default
try! fm.createDirectory(atPath: support, withIntermediateDirectories: true)
try! fm.createDirectory(atPath: home, withIntermediateDirectories: true)
fm.createFile(atPath: support + "/debug", contents: nil)

func run(_ path: String, _ args: [String], env: [String: String] = [:], wait: Bool = true) -> Process {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: path)
    p.arguments = args
    p.environment = ProcessInfo.processInfo.environment.merging(env) { $1 }
    try! p.run()
    if wait { p.waitUntilExit() }
    return p
}
func pause(_ s: Double) {
    let end = Date().addingTimeInterval(s)
    while Date() < end {
        if let e = NSApp.nextEvent(matching: .any, until: min(end, Date().addingTimeInterval(0.01)), inMode: .default, dequeue: true) { NSApp.sendEvent(e) }
    }
}
func jsonString(_ o: Any) -> String { String(decoding: try! JSONSerialization.data(withJSONObject: o), as: UTF8.self) }

// Fake transcripts (what Claude "said").
func transcript(_ name: String, _ text: String) -> String {
    let path = T + "/\(name).jsonl"
    let lines = [
        ["type": "user", "sessionId": name, "timestamp": "2026-12-13T10:00:00.000Z", "message": ["role": "user", "content": "go"]],
        ["type": "assistant", "sessionId": name, "timestamp": ISO8601DateFormatter().string(from: Date().addingTimeInterval(-180)),
         "message": ["role": "assistant", "content": [["type": "text", "text": text]]]],
        ["type": "assistant", "sessionId": name, "timestamp": ISO8601DateFormatter().string(from: Date().addingTimeInterval(-170)),
         "message": ["role": "assistant", "content": [["type": "tool_use", "id": "t9", "name": "Bash", "input": ["command": "ls"]]]]],
    ].map(jsonString).joined(separator: "\n") + "\n"
    fm.createFile(atPath: path, contents: Data(lines.utf8))
    return path
}
let tA = transcript("probe-a", "## Plan\nI read **SpoolReader** and found the race: the hook renames the file *before* `close()` returns, so the reader sometimes sees an empty file. Next I will add a retry with a 50 ms back-off, then re-run the 30-session soak test to confirm nothing is dropped.")
let tC = transcript("probe-c", "**Fixed the flaky spool test** by waiting for the writer to close the file. All 71 tests pass now; details below.\n\n- one\n- two")

// Each session's events come from a long-lived shell, so its $PPID (the session pid) stays alive.
func payload(_ sid: String, _ event: String, _ extra: [String: Any] = [:], transcript: String = "/dev/null") -> String {
    var p: [String: Any] = ["session_id": sid, "hook_event_name": event, "cwd": "/Users/me/Projects/\(sid)", "transcript_path": transcript]
    p.merge(extra) { $1 }
    return jsonString(p)
}
var holders: [Process] = []
func session(_ payloads: [String], thenHold: Double = 300) {
    let file = T + "/feed-\(holders.count).txt"
    fm.createFile(atPath: file, contents: Data(payloads.joined(separator: "\n").utf8 + [0x0A]))
    let script = "while IFS= read -r l; do printf '%s' \"$l\" | '\(hook)'; done < '\(file)'; sleep \(Int(thenHold))"
    holders.append(run("/bin/sh", ["-c", script], env: ["CLAUDE_ISLAND_SUPPORT": support], wait: false))
}
func send(_ sid: String, _ payloads: [String]) {   // more events for a session from a fresh shell is a different pid; reuse via file trick
    for p in payloads {
        let s = "printf '%s' '\(p.replacingOccurrences(of: "'", with: "'\\''"))' | '\(hook)'"
        _ = run("/bin/sh", ["-c", s], env: ["CLAUDE_ISLAND_SUPPORT": support])
    }
}
func logText() -> String { (try? String(contentsOfFile: support + "/island.log", encoding: .utf8)) ?? "" }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()

// Launch the scratch instance.
_ = run("/usr/bin/open", ["-n", "-g", "--env", "CLAUDE_ISLAND_NO_FOCUS_PROMPT=1", "--env", "CLAUDE_ISLAND_SUPPORT=\(support)",
                          "--env", "CLAUDE_ISLAND_CLAUDE_HOME=\(home)",
                          // The user's Claude window is usually full screen (alerts held): record them anyway.
                          "--env", "CLAUDE_ISLAND_FORCE_QUIET=0", root + "/build/Claude Island.app"])
var tries = 0
while !fm.fileExists(atPath: support + "/app.pid") && tries < 100 { pause(0.1); tries += 1 }
pause(1.5)
let appPid = Int32((try? String(contentsOfFile: support + "/app.pid", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
print("scratch app pid \(appPid), support \(support)")

// Something other than Claude in front (alerts are skipped while Claude is frontmost).
let win = NSWindow(contentRect: NSRect(x: 40, y: 200, width: 200, height: 80), styleMask: [.titled], backing: .buffered, defer: false)
win.title = "probe"
win.orderFrontRegardless()
app.activate(ignoringOtherApps: true)
pause(0.5)

let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main!
let primaryH = NSScreen.screens[0].frame.height
let mid = screen.frame.midX, top = screen.frame.maxY
let notchH = screen.safeAreaInsets.top > 0 ? screen.safeAreaInsets.top : 24
let shotRect = "\(Int(mid - 260)),\(Int(primaryH - top)),520,\(Int(notchH + 34 + 64 * 3 + 80 + 40))"
func shot(_ name: String) { _ = run("/usr/sbin/screencapture", ["-x", "-R", shotRect, out + "/" + name]); print("saved \(name)") }
func move(_ x: CGFloat, _ yFromTop: CGFloat) {
    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: x, y: primaryH - top + yFromTop), mouseButton: .left)?.post(tap: .cghidEventTap)
}
func post(_ name: String) {
    DistributedNotificationCenter.default().postNotificationName(.init("com.markveltre.ClaudeIsland.\(name)"), object: nil, deliverImmediately: true)
}
let saved = NSEvent.mouseLocation
var fails = 0
func check(_ ok: Bool, _ msg: String) { print((ok ? "  ok   " : "  FAIL ") + msg); if !ok { fails += 1 } }

// Sessions: B needs you (question), A working (transcript with a long last message), C will finish.
session([payload("probe-b", "UserPromptSubmit", ["prompt": "Release prep"]),
         payload("probe-b", "PreToolUse", ["tool_name": "AskUserQuestion", "tool_use_id": "q1",
                                           "tool_input": ["questions": [["question": "Should I bump the version to 1.3.0 and tag the release, or wait for the audit?"]]]])])
session([payload("probe-a", "UserPromptSubmit", ["prompt": "Fix the spool race"], transcript: tA),
         payload("probe-a", "PreToolUse", ["tool_name": "Bash", "tool_use_id": "b1", "tool_input": ["command": "swift test"]], transcript: tA)])
let cFeed = T + "/c-stop.txt"
fm.createFile(atPath: cFeed, contents: Data((payload("probe-c", "Stop", [:], transcript: tC) + "\n").utf8))
// C: works, then (on a signal file) stops - from the same shell, so the pid stays the same.
let cScript = """
printf '%s' '\(payload("probe-c", "UserPromptSubmit", ["prompt": "Fix the flaky test"], transcript: tC))' | '\(hook)'
printf '%s' '\(payload("probe-c", "PreToolUse", ["tool_name": "Bash", "tool_use_id": "c1", "tool_input": ["command": "swift test"]], transcript: tC))' | '\(hook)'
while [ ! -f '\(T)/go-c' ]; do sleep 0.1; done
printf '%s' "$(cat '\(cFeed)')" | '\(hook)'
sleep 300
"""
holders.append(run("/bin/sh", ["-c", cScript], env: ["CLAUDE_ISLAND_SUPPORT": support], wait: false))
pause(2.5)

print("1. done bulge shows a summary")
app.activate(ignoringOtherApps: true)
fm.createFile(atPath: T + "/go-c", contents: nil)
pause(0.9)
shot("16-done-bulge-summary.png")
let alertLine = logText().components(separatedBy: "\n").first { $0.contains("alert session=probe-c") } ?? "(no alert line)"
check(alertLine.contains("decision=show"), "done alert was shown: \(alertLine.components(separatedBy: " alert ").last ?? "")")
pause(3.5)

print("2. hover preview of rows")
post("expand"); pause(0.8)
let rowY = { (i: Int) in notchH + 34 + 64 * CGFloat(i) + 32 }
move(mid, rowY(1)); pause(0.15); move(mid + 2, rowY(1)); pause(0.9)
shot("17-preview-row-last-message.png")
move(mid, rowY(0)); pause(0.15); move(mid + 2, rowY(0)); pause(0.9)
shot("18-preview-row-question.png")
move(mid + 300, rowY(2)); pause(0.3)       // off the list: B's preview closes
move(mid, rowY(2)); pause(0.15); move(mid + 2, rowY(2)); pause(0.9)
shot("19-done-row-summary.png")
move(saved.x, primaryH - saved.y); pause(0.6)
post("collapse"); pause(0.6)

print("3. quick key (⌃⌥Space) cycles needs-you sessions, oldest first")
session([payload("probe-d", "UserPromptSubmit", ["prompt": "Deploy"]),
         payload("probe-d", "PermissionRequest", ["tool_name": "Bash"])])
pause(1.5)
func quickKey() {
    let src = CGEventSource(stateID: .hidSystemState)
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: src, virtualKey: 49, keyDown: down)
        e?.flags = [.maskControl, .maskAlternate]
        e?.post(tap: .cghidEventTap)
    }
}
var mark = logText().count
quickKey(); pause(0.5)
var new = String(logText().dropFirst(mark))
check(new.contains("quickkey jump session=probe-b"), "1st press -> probe-b (waiting longest)")
mark = logText().count
quickKey(); pause(0.5)
new = String(logText().dropFirst(mark))
check(new.contains("quickkey jump session=probe-d"), "2nd press within 3 s -> probe-d")
mark = logText().count
quickKey(); pause(0.5)
new = String(logText().dropFirst(mark))
check(new.contains("quickkey jump session=probe-b"), "3rd press -> wraps to probe-b")
check(logText().contains("quick key \u{2303}\u{2325}Space registered"), "hot key registered at launch")
check(!logText().contains("Should I bump") && !logText().contains("SpoolReader"), "no message text in island.log")

print("4. all-done celebration (two sessions finish)")
move(mid + 400, 400)   // keep the cursor away from the island (hover would open it)
app.activate(ignoringOtherApps: true)
// Resolve the needs-you sessions and A, then finish them all: B and D answer (working), then stop.
for h in holders { h.terminate() }
send("end", ["probe-a", "probe-b", "probe-c", "probe-d"].map { payload($0, "SessionEnd", ["reason": "other"]) })
pause(0.5)
holders.removeAll()
let cFile = T + "/go-done"
func finisher(_ sid: String) {
    let w = payload(sid, "UserPromptSubmit", ["prompt": "Work \(sid)"])
    let stop = payload(sid, "Stop", ["last_assistant_message": "Wrapped up \(sid). More text."])
    let script = "printf '%s' '\(w)' | '\(hook)'; while [ ! -f '\(cFile)' ]; do sleep 0.05; done; printf '%s' '\(stop)' | '\(hook)'; sleep 300"
    holders.append(run("/bin/sh", ["-c", script], env: ["CLAUDE_ISLAND_SUPPORT": support], wait: false))
}
finisher("probe-x"); finisher("probe-y")
pause(2.0)
mark = logText().count
fm.createFile(atPath: cFile, contents: nil)
pause(0.45); shot("20-celebration-a.png")
pause(0.35); shot("20-celebration-b.png")
pause(0.35); shot("20-celebration-c.png")
pause(1.5)
new = String(logText().dropFirst(mark))
check(new.contains("celebration decision=show"), "celebration fired once and was shown")
pause(3)
shot("21-after-celebration-sleepy.png")
check(!logText().contains("mode bulge -> expanded"), "island stayed collapsed (no hover-open during the shots)")

print("5. mute")
DistributedNotificationCenter.default().postNotificationName(.init("com.markveltre.ClaudeIsland.mute"), object: "oneHour", deliverImmediately: true)
pause(0.8)
shot("22-muted-indicator.png")
mark = logText().count
session([payload("probe-z", "UserPromptSubmit", ["prompt": "Muted test"]),
         payload("probe-z", "PermissionRequest", ["tool_name": "Bash"])])
pause(1.5)
new = String(logText().dropFirst(mark))
check(new.contains("alert session=probe-z to=needsYou decision=skip muted=true"), "needs-you while muted: no bulge, not held")
mark = logText().count
quickKey(); pause(0.5)
check(String(logText().dropFirst(mark)).contains("quickkey jump session=probe-z"), "quick key still works while muted (jumps to probe-z)")
DistributedNotificationCenter.default().postNotificationName(.init("com.markveltre.ClaudeIsland.mute"), object: "off", deliverImmediately: true)
pause(0.5)
check(logText().contains("mute until=off"), "unmuted (scratch defaults suite only)")

// Clean up: scratch app, holders, temp dir.
move(saved.x, primaryH - saved.y)
kill(appPid, SIGTERM)
for h in holders { h.terminate() }
pause(0.5)
if ProcessInfo.processInfo.environment["KEEP"] == nil { try? fm.removeItem(atPath: T) } else { print(logText().components(separatedBy: "\n").filter { $0.contains("row hover") || $0.contains("mode ") }.joined(separator: "\n")) }
print(fails == 0 ? "PASS" : "\(fails) FAILED")
exit(fails == 0 ? 0 : 1)
