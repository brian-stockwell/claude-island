// Drives the running island with synthetic mouse events and reports what happened. Needs the
// screen unlocked and the posting process trusted for Accessibility (CGEvent posting). Restores the
// cursor afterwards. Mode changes are read from island.log (create <support>/debug, then relaunch).
//   swift scripts/ui-probe.swift
// Checks:
//  1. collapsed: a click in the transparent part of the panel reaches the window underneath
//  2. hover on the strip opens after the dwell; moving away closes after the leave delay
//  3. pinned open: a click inside the shape does NOT reach the window underneath; a click below the
//     shape (transparent, still inside the panel) does, and closes the island
import AppKit

let support = ProcessInfo.processInfo.environment["CLAUDE_ISLAND_SUPPORT"]
    ?? (NSHomeDirectory() + "/Library/Application Support/ClaudeIsland")
let log = support + "/island.log"
let screen = NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main!
let top = screen.frame.maxY, mid = screen.frame.midX
let notchH = screen.safeAreaInsets.top > 0 ? screen.safeAreaInsets.top : 24
let primaryH = NSScreen.screens[0].frame.height

func cg(_ p: NSPoint) -> CGPoint { CGPoint(x: p.x, y: primaryH - p.y) }   // AppKit -> CG coords
func post(_ type: CGEventType, _ p: NSPoint) {
    CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: cg(p), mouseButton: .left)?.post(tap: .cghidEventTap)
}
func move(_ p: NSPoint) { post(.mouseMoved, p) }
func click(_ p: NSPoint) { move(p); pause(0.05); post(.leftMouseDown, p); pause(0.03); post(.leftMouseUp, p) }
/// Waits while dispatching this process's own events (so the catcher window sees its clicks).
func pause(_ s: Double) {
    let end = Date().addingTimeInterval(s)
    while Date() < end {
        if let e = NSApp.nextEvent(matching: .any, until: min(end, Date().addingTimeInterval(0.01)), inMode: .default, dequeue: true) {
            NSApp.sendEvent(e)
        }
    }
}
func logSize() -> Int { (try? FileManager.default.attributesOfItem(atPath: log)[.size] as? Int) ?? 0 }
func newLog(since: Int) -> String {
    guard let d = FileManager.default.contents(atPath: log), d.count > since else { return "" }
    return String(decoding: d[since...], as: UTF8.self)
}
func post(_ name: String) {
    DistributedNotificationCenter.default().postNotificationName(.init("com.markveltre.ClaudeIsland.\(name)"), object: nil, deliverImmediately: true)
}

// A plain window under the island's panel area that counts clicks.
final class Catcher: NSView {
    var clicks = 0
    override func mouseDown(with event: NSEvent) { clicks += 1 }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
let app = NSApplication.shared
app.setActivationPolicy(.accessory)
app.finishLaunching()
let rect = NSRect(x: mid - 260, y: top - 560, width: 520, height: 560 - notchH - 2)   // below the menu bar
let win = NSWindow(contentRect: rect, styleMask: [.borderless], backing: .buffered, defer: false)
win.level = .floating
win.backgroundColor = NSColor.systemBlue.withAlphaComponent(0.25)
let catcher = Catcher(frame: NSRect(origin: .zero, size: rect.size))
win.contentView = catcher
win.orderFrontRegardless()
pause(0.5)

let saved = NSEvent.mouseLocation
var fails = 0
func check(_ ok: Bool, _ msg: String) { print((ok ? "  ok   " : "  FAIL ") + msg); if !ok { fails += 1 } }

post("collapse"); pause(0.6)
print("1. collapsed, click in the panel's transparent area")
var c0 = catcher.clicks
click(NSPoint(x: mid + 150, y: top - 80)); pause(0.3)
check(catcher.clicks == c0 + 1, "window underneath got the click")

print("2. hover open / leave close")
move(NSPoint(x: mid, y: top - 300)); pause(0.3)
var mark = logSize()
move(NSPoint(x: mid - 2, y: top - 8)); pause(0.05)
move(NSPoint(x: mid, y: top - 8)); pause(0.06)
check(!newLog(since: mark).contains("-> expanded"), "not open before the dwell (~60 ms in)")
pause(0.35)
check(newLog(since: mark).contains("collapsed -> expanded"), "open after the dwell")
mark = logSize()
move(NSPoint(x: mid, y: top - 520)); pause(0.15)
check(!newLog(since: mark).contains("-> collapsed"), "still open 150 ms after leaving")
pause(0.5)
check(newLog(since: mark).contains("expanded -> collapsed"), "closed after the leave delay")

print("3. pinned open: inside vs outside the shape")
post("expand"); pause(0.7)
c0 = catcher.clicks
click(NSPoint(x: mid, y: top - notchH - 18)); pause(0.3)   // on the list header, inside the shape
check(catcher.clicks == c0, "click inside the shape stayed with the island")
post("expand"); pause(0.7)    // that click toggled it closed (pinned -> closed); reopen
mark = logSize()
c0 = catcher.clicks
click(NSPoint(x: mid + 218, y: top - 200)); pause(0.5)    // right of the 420 pt shape (edge at +210), inside the 452 pt panel
check(catcher.clicks == c0 + 1, "click beside the shape reached the window underneath")
check(newLog(since: mark).contains("expanded -> collapsed"), "and closed the island")

move(saved)
win.orderOut(nil)
print(fails == 0 ? "PASS" : "\(fails) FAILED")
exit(fails == 0 ? 0 : 1)
