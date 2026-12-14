// Round 3 evidence (mascot personality + clearing) against a scratch instance: own support dir,
// empty Claude home, no Focus prompt, never quiet, surprise timer every 4 s. Quit the real app
// first (two islands overlap; one owns the quick key); relaunch it afterwards.
//   swift scripts/personality-probe.swift <outdir>
import AppKit

let out = CommandLine.arguments.dropFirst().first ?? "."
let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().path
let hook = root + "/hooks/island-hook"
let T = NSTemporaryDirectory() + "island-personality-probe-\(getpid())"
let support = T + "/support", home = T + "/claude"
let fm = FileManager.default
try! fm.createDirectory(atPath: support, withIntermediateDirectories: true)
try! fm.createDirectory(atPath: home, withIntermediateDirectories: true)
fm.createFile(atPath: support + "/debug", contents: nil)

@discardableResult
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
func payload(_ sid: String, _ event: String, _ extra: [String: Any] = [:]) -> String {
    var p: [String: Any] = ["session_id": sid, "hook_event_name": event, "cwd": "/Users/me/Projects/\(sid)", "transcript_path": "/dev/null"]
    p.merge(extra) { $1 }
    return jsonString(p)
}
// A session = a long-lived shell (its pid stays alive) that feeds the hook, then waits for more
// lines in its own feed file (so later events come from the same pid).
var holders: [Process] = []
func session(_ sid: String, _ payloads: [String]) {
    let feed = T + "/feed-\(sid).txt"
    fm.createFile(atPath: feed, contents: Data((payloads.joined(separator: "\n") + "\n").utf8))
    let script = "n=0; while true; do total=$(wc -l < '\(feed)'); while [ $n -lt $total ]; do n=$((n+1)); sed -n \"${n}p\" '\(feed)' | tr -d '\\n' | '\(hook)'; done; sleep 0.1; done"
    holders.append(run("/bin/sh", ["-c", script], env: ["CLAUDE_ISLAND_SUPPORT": support], wait: false))
}
func more(_ sid: String, _ payloads: [String]) {
    let h = FileHandle(forWritingAtPath: T + "/feed-\(sid).txt")!
    h.seekToEndOfFile(); h.write(Data((payloads.joined(separator: "\n") + "\n").utf8)); h.closeFile()
}
func logText() -> String { (try? String(contentsOfFile: support + "/island.log", encoding: .utf8)) ?? "" }
var mark = 0
func since() -> String { String(logText().dropFirst(mark)) }

let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()

func launch() -> Int32 {
    try? fm.removeItem(atPath: support + "/app.pid")
    run("/usr/bin/open", ["-n", "-g", "--env", "CLAUDE_ISLAND_NO_FOCUS_PROMPT=1", "--env", "CLAUDE_ISLAND_SUPPORT=\(support)",
                          "--env", "CLAUDE_ISLAND_CLAUDE_HOME=\(home)", "--env", "CLAUDE_ISLAND_FORCE_QUIET=0",
                          "--env", "CLAUDE_ISLAND_SURPRISE_EVERY=4", root + "/build/Claude Island.app"])
    var tries = 0
    while !fm.fileExists(atPath: support + "/app.pid") && tries < 100 { pause(0.1); tries += 1 }
    pause(1.5)
    return Int32((try? String(contentsOfFile: support + "/app.pid", encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "") ?? 0
}
var appPid = launch()
print("scratch app pid \(appPid), support \(support)")

let win = NSWindow(contentRect: NSRect(x: 40, y: 200, width: 200, height: 80), styleMask: [.titled], backing: .buffered, defer: false)
win.title = "probe"; win.orderFrontRegardless()
app.activate(ignoringOtherApps: true)
pause(0.5)

let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main!
let primaryH = NSScreen.screens[0].frame.height
let mid = screen.frame.midX, top = screen.frame.maxY
let notchH = screen.safeAreaInsets.top > 0 ? screen.safeAreaInsets.top : 24
let wingRect = "\(Int(mid - 170)),\(Int(primaryH - top)),340,\(Int(notchH + 8))"
let listRect = "\(Int(mid - 230)),\(Int(primaryH - top)),460,\(Int(notchH + 34 + 64 * 3 + 40))"
func shot(_ name: String, _ rect: String = wingRect) { run("/usr/sbin/screencapture", ["-x", "-R", rect, out + "/" + name]); print("  saved \(name)") }
func move(_ x: CGFloat, _ yFromTop: CGFloat) {
    CGEvent(mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: CGPoint(x: x, y: primaryH - top + yFromTop), mouseButton: .left)?.post(tap: .cghidEventTap)
}
func click(_ x: CGFloat, _ yFromTop: CGFloat) {
    let p = CGPoint(x: x, y: primaryH - top + yFromTop)
    for t in [CGEventType.leftMouseDown, .leftMouseUp] {
        CGEvent(mouseEventSource: nil, mouseType: t, mouseCursorPosition: p, mouseButton: .left)?.post(tap: .cghidEventTap)
        pause(0.05)
    }
}
func post(_ name: String, _ object: String? = nil) {
    DistributedNotificationCenter.default().postNotificationName(.init("com.markveltre.ClaudeIsland.\(name)"), object: object, deliverImmediately: true)
}
let saved = NSEvent.mouseLocation
var fails = 0
func check(_ ok: Bool, _ msg: String) { print((ok ? "  ok   " : "  FAIL ") + msg); if !ok { fails += 1 } }
let away = { move(mid + 420, 420) }
away()

let rare = ["backflip", "moonwalk", "peek", "juggle", "yawnStretch", "sneeze", "rainbow"]
func rareActs(_ s: String) -> [String] {
    s.components(separatedBy: "\n").compactMap { l in rare.first { l.hasSuffix("act \($0)") } }
}

let only = ProcessInfo.processInfo.environment["ONLY"]
if only == nil {
print("1. scheduler: idle -> surprises; working -> none")
session("done1", [payload("done1", "UserPromptSubmit", ["prompt": "x"]), payload("done1", "Stop")])
pause(1.0)
post("wear", "seasonal=off")   // a bare Clawd for the act shots
mark = logText().count
pause(9.5)
let idleActs = rareActs(since())
check(!idleActs.isEmpty, "surprise played while idle + collapsed: \(idleActs)")
session("work1", [payload("work1", "UserPromptSubmit", ["prompt": "y"]),
                  payload("work1", "PreToolUse", ["tool_name": "Bash", "tool_use_id": "w1", "tool_input": ["command": "make"]])])
pause(4.5)   // any surprise in flight (<= 3.2 s) has ended
mark = logText().count
pause(9)
check(rareActs(since()).isEmpty, "no surprise while a session is working")

post("wear", "surprises=off")
print("2. sweat on a failed tool, stops after a successful one")
more("work1", [payload("work1", "PostToolUseFailure", ["tool_name": "Bash", "tool_use_id": "w1", "error": "Exit code 2", "is_interrupt": false])])
pause(1.0); shot("30-sweat-on-error.png")
more("work1", [payload("work1", "PreToolUse", ["tool_name": "Bash", "tool_use_id": "w2", "tool_input": ["command": "make"]]),
               payload("work1", "PostToolUse", ["tool_name": "Bash", "tool_use_id": "w2"])])
pause(1.0); shot("31-sweat-cleared.png")
more("work1", [payload("work1", "Stop")])
pause(4.0)

print("3. each accessory in the collapsed island, real size")
post("wardrobe"); pause(1.0)
if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]],
   let w = list.first(where: { ($0[kCGWindowOwnerPID as String] as? Int32) == appPid && ($0[kCGWindowName as String] as? String) == "Wardrobe" }),
   let id = w[kCGWindowNumber as String] as? Int {
    run("/usr/sbin/screencapture", ["-x", "-o", "-l", "\(id)", out + "/39-wardrobe-locked.png"]); print("  saved 39-wardrobe-locked.png")
}
post("wear", "unlock=all"); pause(0.3)
app.activate(ignoringOtherApps: true); pause(0.3)
for hat in ["party", "santa", "crown", "beanie", "wizard", "cowboy", "propeller", "pumpkin"] {
    post("wear", "hat=\(hat)"); pause(0.5); shot("32-hat-\(hat).png")
}
post("wear", "hat=none")
for f in ["sunglasses", "monocle", "mustache"] { post("wear", "face=\(f)"); pause(0.5); shot("33-face-\(f).png") }
post("wear", "face=none")
post("wear", "held=coffee"); pause(0.5); shot("34-held-coffee.png")
post("wear", "held=none"); pause(0.3)
check(logText().components(separatedBy: "\n").filter { $0.contains("act ") }.count >= 1, "acts logged")

print("4. celebrations and moves, mid-frame")
func act(_ name: String, at: [Double]) {
    mark = logText().count
    post("act", name)
    var t = 0.0
    for (i, a) in at.enumerated() { pause(a - t); t = a; shot("35-act-\(name)-\(i).png") }
    check(since().contains("act \(name)"), "\(name) played")
}
act("party", at: [0.5, 1.2])
pause(2); act("bigParty", at: [0.6])
pause(3); act("fistPump", at: [0.3])
pause(1.5); act("backflip", at: [0.35, 0.55])
pause(1.5); act("moonwalk", at: [1.2])
pause(2); act("peek", at: [1.4])
pause(2); act("juggle", at: [0.9])
pause(2); act("yawnStretch", at: [0.8])
pause(2); act("sneeze", at: [0.6])
pause(2); act("rainbow", at: [1.0])
pause(3); act("waveHello", at: [0.3])
pause(2)

print("5. quick key: attention jump")
func quickKey() {
    let src = CGEventSource(stateID: .hidSystemState)
    for down in [true, false] {
        let e = CGEvent(keyboardEventSource: src, virtualKey: 49, keyDown: down)
        e?.flags = [.maskControl, .maskAlternate]
        e?.post(tap: .cghidEventTap)
    }
}
mark = logText().count
quickKey(); pause(0.15); shot("36-attention.png")
check(since().contains("act attention"), "quick key -> attention")
pause(0.8); post("collapse"); pause(1.0)

print("6. natural all-done celebration -> party")
session("fin1", [payload("fin1", "UserPromptSubmit", ["prompt": "a"])])
session("fin2", [payload("fin2", "UserPromptSubmit", ["prompt": "b"])])
pause(1.5)
mark = logText().count
more("fin1", [payload("fin1", "Stop")]); more("fin2", [payload("fin2", "Stop")])
pause(0.9); shot("37-all-done-party.png")
pause(2.5)
check(since().contains("act=party") || since().contains("act=bigParty"), "all done -> party: \(since().components(separatedBy: "\n").first { $0.contains("celebration") } ?? "-")")

print("7. eyes follow the pointer near the island")
move(mid - 230, 12); pause(0.4); shot("38-eyes-left.png")
move(mid + 230, 12); pause(0.4); shot("38-eyes-right.png")
away(); pause(0.4)

print("8. wardrobe window")
post("wear", "seasonal=on"); post("wear", "hat=santa"); post("wear", "held=coffee")
post("wardrobe"); pause(1.5)
check(true, "(locked-state wardrobe shot taken before unlock=all)")
if let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]],
   let w = list.first(where: { ($0[kCGWindowOwnerPID as String] as? Int32) == appPid && ($0[kCGWindowName as String] as? String) == "Wardrobe" }),
   let id = w[kCGWindowNumber as String] as? Int {
    run("/usr/sbin/screencapture", ["-x", "-o", "-l", "\(id)", out + "/39-wardrobe.png"]); print("  saved 39-wardrobe.png")
    check(true, "wardrobe window open")
} else { check(false, "wardrobe window found") }
post("wear", "hat=auto"); post("wear", "held=auto")
app.activate(ignoringOtherApps: true)
pause(0.5)

} else {
    session("done1", [payload("done1", "UserPromptSubmit", ["prompt": "x"]), payload("done1", "Stop")])
    session("fin1", [payload("fin1", "UserPromptSubmit", ["prompt": "a"]), payload("fin1", "Stop")])
    pause(1.0)
    if let w = ProcessInfo.processInfo.environment["WARD"] {
        post("wardrobe"); pause(1.0); app.activate(ignoringOtherApps: true); pause(0.3)
        if w == "close" { post("wardrobe", "close"); pause(0.5) }
    }
}
print("9. clearing: ✕ on a row, Clear -> Clear All? -> cleared, reappear, persistence")
session("live1", [payload("live1", "UserPromptSubmit", ["prompt": "keep"]),
                  payload("live1", "PreToolUse", ["tool_name": "Bash", "tool_use_id": "l1", "tool_input": ["command": "make"]])])
pause(1.5)
post("expand"); pause(0.9)
shot("40-clear-before.png", listRect)
let rowTop = { (i: Int) in notchH + 34 + 64 * CGFloat(i) }
/// Hover a point (two moves, so the island's monitor sees it), optionally shoot, click, and retry
/// until the log shows `expect` (synthetic events occasionally race the island's hover machine).
func hoverClick(_ x: CGFloat, _ y: CGFloat, expect: String, shotName: String? = nil, settle: Double = 0.5) -> Bool {
    for attempt in 0..<3 {
        move(x + 3, y); pause(0.15); move(x, y); pause(settle)
        if attempt == 0, let shotName { shot(shotName, listRect) }
        let m = logText().count
        click(x, y); pause(0.6)
        if String(logText().dropFirst(m)).contains(expect) { return true }
        post("expand"); pause(0.6)
    }
    return false
}
mark = logText().count
_ = hoverClick(mid - 210 + 10, rowTop(1) + 8, expect: "cleared row session=", shotName: "41-row-hover-x.png")
check(since().contains("cleared row session="), "✕ removed one row: \(since().components(separatedBy: "\n").first { $0.contains("cleared row") } ?? "-")")
pause(0.4)
shot("42-after-row-clear.png", listRect)
let clearX = mid + 128
_ = hoverClick(clearX, notchH + 17, expect: "clear button tap confirming=false")
shot("43-clear-confirm.png", listRect)
mark = logText().count
_ = hoverClick(clearX, notchH + 17, expect: "idle/done rows", settle: 0.3)
pause(0.5)
shot("44-clear-after.png", listRect)
check(since().contains("idle/done rows"), "Clear All? confirmed -> cleared: \(since().components(separatedBy: "\n").first { $0.contains("idle/done rows") } ?? "-")")
let clearedJSON = (try? String(contentsOfFile: support + "/cleared.json", encoding: .utf8)) ?? ""
check(clearedJSON.contains("done1") && !clearedJSON.contains("live1"), "cleared.json persisted; working session never cleared")
// relaunch: cleared rows stay hidden
away(); post("collapse"); pause(0.5)
kill(appPid, SIGTERM); pause(1.0)
appPid = launch()
post("expand"); pause(0.9)
shot("45-after-relaunch.png", listRect)
mark = logText().count
// a cleared session with new activity comes back
more("done1", [payload("done1", "UserPromptSubmit", ["prompt": "again"])])
pause(1.2)
shot("46-reappears-on-activity.png", listRect)
let cj2 = (try? String(contentsOfFile: support + "/cleared.json", encoding: .utf8)) ?? ""
check(!cj2.contains("done1"), "done1 reappeared after a new event (clear forgotten)")
post("collapse")

print("10. 8 sessions: footer / header clicks never open an off-screen row (also scrolled)")
for i in 0..<8 { session("many\(i)", [payload("many\(i)", "UserPromptSubmit", ["prompt": "m\(i)"]), payload("many\(i)", "Stop")]) }
pause(2.0)
post("expand"); pause(1.0)
shot("47-eight-rows.png", "\(Int(mid - 230)),\(Int(primaryH - top)),460,\(Int(notchH + 34 + 64 * 6 + 8 + 20 + 30))")
let footerY = notchH + 34 + 64 * 6 + 8 + 10
func esc() {
    for down in [true, false] { CGEvent(keyboardEventSource: nil, virtualKey: 53, keyDown: down)?.post(tap: .cghidEventTap) }
}
mark = logText().count
move(mid + 150, footerY); pause(0.3); click(mid + 150, footerY); pause(0.6); esc(); pause(0.4)   // Mute menu
check(!since().contains("open row"), "Mute (footer) did not open a row")
mark = logText().count
// scroll the list down, then click the "…" menu in the header (rows now sit under it)
move(mid, notchH + 34 + 64 * 3); pause(0.3)
for _ in 0..<6 { CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -60, wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap); pause(0.05) }
pause(0.5)
shot("48-eight-rows-scrolled.png", "\(Int(mid - 230)),\(Int(primaryH - top)),460,\(Int(notchH + 34 + 64 * 6 + 8 + 20 + 30))")
move(mid + 192, notchH + 17); pause(0.3); click(mid + 192, notchH + 17); pause(0.6); esc(); pause(0.4)
check(!since().contains("open row"), "… (header, scrolled) did not open a row")
mark = logText().count
move(mid, notchH + 34 + 64 * 2 + 32); pause(0.3); click(mid, notchH + 34 + 64 * 2 + 32); pause(0.6)
check(since().contains("open row session=many"), "a visible row still opens: \(since().components(separatedBy: "\n").first { $0.contains("open row") } ?? "-")")
post("collapse"); pause(0.5)

print("11. privacy: stats are counts only")
let stats = (try? String(contentsOfFile: support + "/stats.json", encoding: .utf8)) ?? ""
print("  stats.json: \(stats)")
check(stats.contains("finishedSessions") && !stats.contains("Projects"), "stats.json has counts, no paths or text")

move(saved.x, primaryH - saved.y)
kill(appPid, SIGTERM)
for h in holders { h.terminate() }
pause(0.5)
if ProcessInfo.processInfo.environment["KEEP"] == nil { try? fm.removeItem(atPath: T) } else { print("kept \(T)") }
print(fails == 0 ? "PASS" : "\(fails) FAILED")
exit(fails == 0 ? 0 : 1)
