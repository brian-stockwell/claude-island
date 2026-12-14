import XCTest
@testable import IslandCore

/// The auditor's turn-boundary scenarios (round 3 review), pinned as assertions. Accepted limits
/// (DECISIONS.md): no prompt = no progress for that turn (1, 6a/6b, 9); a list-tool-first continuation
/// after Stop stays done until a non-list tool (6a); a late task inside the green moment keeps it green (7).
final class AuditTurnProbe: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_000_000)
    func ev(_ k: EventKind, _ dt: TimeInterval, tool: String? = nil, input: JSONObject? = nil, created: String? = nil, origin: EventOrigin = .hook) -> HookEvent {
        var e = HookEvent(kind: k, sessionId: "s", receivedAt: t0.addingTimeInterval(dt), origin: origin)
        e.toolName = tool; e.toolInput = input; e.toolUseId = tool.map { "\($0)-\(dt)" }; e.createdTaskId = created
        return e
    }
    func post(_ st: SessionStore, _ dt: TimeInterval, _ tool: String, _ input: JSONObject, created: String? = nil) {
        st.apply(ev(.preToolUse, dt, tool: tool, input: input)); st.apply(ev(.postToolUse, dt, tool: tool, input: input, created: created))
    }
    func d(_ st: SessionStore, _ dt: TimeInterval) -> String {
        let x = StatusDots.layout([st.session("s")!], width: 60, seenAt: nil, now: t0.addingTimeInterval(dt)).dots[0]
        return "\(st.session("s")!.state) " + (x.progress.map { "\($0.done)/\($0.total) \($0.tone)" } ?? "plain")
    }

    func testScenarios() {
        // 1 session first seen mid-turn (app launched mid-turn / no prompt)
        var st = SessionStore()
        post(st, 1, "TaskCreate", ["subject": "a"], created: "1")
        XCTAssertEqual(d(st, 1.5), "working plain", "1 no-prompt TaskCreate")
        // 2 previous FAIL
        st = SessionStore(); st.apply(ev(.userPromptSubmit, 0))
        post(st, 1, "TaskCreate", ["subject": "a"], created: "1"); post(st, 2, "TaskCreate", ["subject": "b"], created: "2")
        post(st, 3, "TaskUpdate", ["taskId": "1", "status": "completed"]); post(st, 4, "TaskUpdate", ["taskId": "2", "status": "completed"])
        XCTAssertEqual(d(st, 4.5), "working 2/2 complete", "2a turn1 all done"); st.apply(ev(.stop, 5)); XCTAssertEqual(d(st, 6), "done plain", "2b after stop 1s"); XCTAssertEqual(d(st, 8), "done plain", "2c after stop 3s")
        st.apply(ev(.userPromptSubmit, 100)); post(st, 101, "TaskCreate", ["subject": "c"], created: "3")
        XCTAssertEqual(d(st, 101.5), "working 0/1 working", "2d turn2 task3")
        // 3 unknown task id only this turn
        st.apply(ev(.stop, 110)); st.apply(ev(.userPromptSubmit, 120)); post(st, 121, "TaskUpdate", ["taskId": "99", "status": "completed"])
        XCTAssertEqual(d(st, 121.5), "working plain", "3 unknown id")
        // 4 two prompts in a row
        st.apply(ev(.userPromptSubmit, 130)); post(st, 131, "TaskUpdate", ["taskId": "3", "status": "in_progress"])
        st.apply(ev(.userPromptSubmit, 132)); XCTAssertEqual(d(st, 132.5), "working plain", "4 second prompt")
        // 5 subagent: subagent's TaskCreate shares session; SubagentStop
        post(st, 133, "TaskCreate", ["subject": "sub"], created: "4"); st.apply(ev(.subagentStop, 134))
        XCTAssertEqual(d(st, 134.5), "working 0/1 working", "5 after SubagentStop")
        // 6 continuation after Stop without prompt (task-notification), first tool TodoWrite
        st = SessionStore(); st.apply(ev(.userPromptSubmit, 0)); post(st, 1, "TodoWrite", ["todos": [["content": "x", "status": "completed"]]])
        st.apply(ev(.stop, 2))
        post(st, 50, "TodoWrite", ["todos": [["content": "y", "status": "in_progress"], ["content": "z", "status": "pending"]]])
        XCTAssertEqual(d(st, 50.5), "done plain", "6a continuation TodoWrite")
        post(st, 51, "Bash", ["command": "ls"]); post(st, 52, "TodoWrite", ["todos": [["content": "y", "status": "completed"], ["content": "z", "status": "in_progress"]]])
        XCTAssertEqual(d(st, 52.5), "working plain", "6b continuation working")
        // 7 late TaskCreate inside green window after Stop
        st = SessionStore(); st.apply(ev(.userPromptSubmit, 0)); post(st, 1, "TaskCreate", ["subject": "a"], created: "1")
        post(st, 2, "TaskUpdate", ["taskId": "1", "status": "completed"]); st.apply(ev(.stop, 2.2))
        post(st, 2.5, "TaskCreate", ["subject": "late"], created: "2"); XCTAssertEqual(d(st, 2.6), "done 1/2 complete", "7 late create in green window")
        // 8 update_plan done/start w/o items, empty list
        st = SessionStore(); st.apply(ev(.userPromptSubmit, 0)); post(st, 1, "mcp__ccd_turn__update_plan", ["done": [1, 2], "start": 3])
        XCTAssertEqual(d(st, 1.5), "working 2/3 working", "8 update_plan placeholders")
        // 9 Stop without prompt
        st = SessionStore(); st.apply(ev(.stop, 0)); post(st, 1, "TaskCreate", ["subject": "a"], created: "1"); XCTAssertEqual(d(st, 1.5), "done plain", "9 stop w/o prompt then create")
        // 10 transcript fallback: prompt, TaskCreate (no id), stop
        st = SessionStore()
        st.apply(ev(.userPromptSubmit, 0, origin: .transcript))
        st.apply(ev(.preToolUse, 1, tool: "TaskCreate", input: ["subject": "a"], origin: .transcript))
        st.apply(ev(.preToolUse, 2, tool: "TaskCreate", input: ["subject": "b"], origin: .transcript))
        st.apply(ev(.preToolUse, 3, tool: "TaskUpdate", input: ["taskId": "1", "status": "completed"], origin: .transcript))
        XCTAssertEqual(d(st, 3.5), "working 1/2 working", "10a transcript"); st.apply(ev(.stop, 4, origin: .transcript))
        st.apply(ev(.userPromptSubmit, 10, origin: .transcript))
        st.apply(ev(.preToolUse, 11, tool: "TaskCreate", input: ["subject": "c"], origin: .transcript))
        XCTAssertEqual(d(st, 11.5), "working 0/1 working", "10b transcript turn2")
        // 11 a11y label in green window
        XCTAssertEqual(StatusDots.accessibilityLabel([st.session("s")!]), "1 session, 1 working; ? 0 of 1 steps")
    }
}
