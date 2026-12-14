import XCTest
@testable import IslandCore

/// Task Autopilot writes its runs into the spool itself (hook-shaped JSON, no Claude Code hooks involved).
/// The fixture files in Fixtures/TaskAutopilot were written by Task Autopilot's own spool writer
/// (`IslandSpool`, the scenario in its test `writerOutputDrivesARun`), with the pid in their names set to 4242.
final class TaskAutopilotLinkTests: XCTestCase {
    static let runId = "0b7f3c1e-5d2a-4e8b-9c41-7a2f6d3e8b10"

    private func fixtureFiles() throws -> [URL] {
        let dir = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("Fixtures/TaskAutopilot", isDirectory: true)
        let files = try FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
            .filter { $0.lastPathComponent.hasPrefix("ev-") && $0.pathExtension == "json" }
        // Write order: the writer numbers its files 1, 2, 3...
        return files.sorted { seq($0) < seq($1) }
    }

    private func seq(_ u: URL) -> Int {
        Int(u.deletingPathExtension().lastPathComponent.split(separator: "-").last ?? "") ?? 0
    }

    private func events() throws -> [HookEvent] {
        let t0 = Date(timeIntervalSince1970: 5_000_000)
        return try fixtureFiles().enumerated().map { i, u in
            try XCTUnwrap(HookEvent.parseSpooled(try Data(contentsOf: u), fileName: u.lastPathComponent,
                                                 receivedAt: t0.addingTimeInterval(Double(i))), u.lastPathComponent)
        }
    }

    /// The scenario Task Autopilot's test writes: start (2 steps), step 1, step 2, question, answered (step 2 again),
    /// done, card closed.
    func testTaskAutopilotRunDrivesARow() throws {
        let evs = try events()
        XCTAssertEqual(evs.count, 7)
        let sid = "taskautopilot-" + Self.runId
        XCTAssertTrue(evs.allSatisfy { $0.sessionId == sid && $0.origin == .hook })
        let pid = try XCTUnwrap(evs.first?.pid)
        XCTAssertTrue(evs.allSatisfy { $0.pid == pid })

        let st = SessionStore()
        // Start: a working row named after the task.
        st.apply(evs[0])
        var s = try XCTUnwrap(st.session(sid))
        XCTAssertEqual(s.state, .working)
        XCTAssertEqual(s.displayName, "Play lofi music on YouTube")
        XCTAssertEqual(s.folderName, "Task Autopilot")
        XCTAssertEqual(s.pid, pid)

        // Steps: the step text with "Step X of Y", and the progress bar.
        st.apply(evs[1])
        s = try XCTUnwrap(st.session(sid))
        XCTAssertEqual(s.state, .working)
        XCTAssertEqual(s.stepLabel, "Step 1 of 2 \u{00B7} Go to youtube.com")
        XCTAssertEqual(s.progress.label, "0 of 2")
        XCTAssertTrue(s.progress.hasCurrent)
        st.apply(evs[2])
        s = try XCTUnwrap(st.session(sid))
        XCTAssertEqual(s.stepLabel, "Step 2 of 2 \u{00B7} Search YouTube for lofi")
        XCTAssertEqual(s.progress.label, "1 of 2")
        XCTAssertEqual(s.progress.current, "Search YouTube for lofi")

        // Question: needs you, with the question for the preview.
        let changes = st.apply(evs[3])
        s = try XCTUnwrap(st.session(sid))
        XCTAssertEqual(s.state, .needsYou)
        XCTAssertEqual(changes, [StateChange(sessionId: sid, from: .working, to: .needsYou)])
        XCTAssertEqual(s.attentionReason, "Has a question for you")
        XCTAssertEqual(s.question, "Which video should I play?")

        // Answered: working again on the same step.
        st.apply(evs[4])
        s = try XCTUnwrap(st.session(sid))
        XCTAssertEqual(s.state, .working)
        XCTAssertNil(s.question)
        XCTAssertEqual(s.stepLabel, "Step 2 of 2 \u{00B7} Search YouTube for lofi")

        // Done: finished like a Claude session, with the summary line.
        st.apply(evs[5])
        s = try XCTUnwrap(st.session(sid))
        XCTAssertEqual(s.state, .done)
        XCTAssertEqual(LastMessage.summary(lastMessage: s.lastMessage, stepLabel: s.lastStep), "Done: Playing lofi hip hop radio")
        XCTAssertFalse(s.progress.hasCurrent)

        // Card closed: the row goes.
        st.apply(evs[6])
        XCTAssertNil(st.session(sid))
    }

    /// Task Autopilot quitting mid-run: its pid (from the file name) dies and the row goes like a dead Claude session.
    func testQuitMidRunRemovesTheRow() throws {
        let evs = try events()
        let st = SessionStore()
        for e in evs.prefix(3) { st.apply(e) }
        let pid = try XCTUnwrap(evs.first?.pid)
        XCTAssertTrue(st.expireGhosts(now: evs[2].receivedAt) { $0 == pid }.isEmpty)
        XCTAssertEqual(st.expireGhosts(now: evs[2].receivedAt) { _ in false }, ["taskautopilot-" + Self.runId])
        XCTAssertTrue(st.sessions.isEmpty)
    }

    /// Two runs from the same app: two rows, one per run id; ending one leaves the other.
    func testTwoRunsAreTwoRows() {
        let st = SessionStore()
        let a = "taskautopilot-" + Self.runId, b = "taskautopilot-1a2b3c4d-0000-4000-8000-00000000000b"
        for sid in [a, b] {
            st.apply(HookEvent.parseSpooled(Data(#"{"hook_event_name":"UserPromptSubmit","session_id":"\#(sid)","prompt":"Task \#(sid.suffix(1))"}"#.utf8),
                                            fileName: "ev-900-1.json")!)
        }
        XCTAssertEqual(st.sessions.count, 2)
        st.apply(HookEvent.parseSpooled(Data(#"{"hook_event_name":"SessionEnd","session_id":"\#(a)"}"#.utf8), fileName: "ev-900-2.json")!)
        XCTAssertNil(st.session(a))
        XCTAssertNotNil(st.session(b))
    }

    func testStepLabelFieldIsOptionalAndCapped() {
        let plain = #"{"session_id":"a","hook_event_name":"PostToolUse","tool_name":"Bash","tool_input":{"command":"ls"}}"#
        XCTAssertNil(HookEvent.parseSpooled(Data(plain.utf8), fileName: "ev-1-2.json")?.stepLabel)
        let long = String(repeating: "word ", count: 100)
        let s = #"{"session_id":"a","hook_event_name":"PostToolUse","tool_name":"TodoWrite","island_step":"  \#(long)\n next  "}"#
        let label = HookEvent.parseSpooled(Data(s.utf8), fileName: "ev-1-2.json")?.stepLabel
        XCTAssertEqual(label?.count, HookEvent.maxStepLabel)
        XCTAssertEqual(label?.hasPrefix("word word"), true)
        XCTAssertEqual(label?.hasSuffix("\u{2026}"), true)
        XCTAssertFalse(label?.contains("\n") ?? true)
    }

    /// Claude Code's own PostToolUse (no island_step) still goes back to "Thinking…".
    func testHookPostToolUseUnchanged() {
        let st = SessionStore()
        st.apply(HookEvent(kind: .userPromptSubmit, sessionId: "a", prompt: "hi"))
        st.apply(HookEvent(kind: .preToolUse, sessionId: "a", toolName: "Bash", toolInput: ["command": "ls"], toolUseId: "t"))
        st.apply(HookEvent(kind: .postToolUse, sessionId: "a", toolName: "Bash", toolUseId: "t"))
        XCTAssertEqual(st.session("a")?.stepLabel, "Thinking\u{2026}")
    }

    func testShowLinkOnlyForValidRunIds() {
        XCTAssertEqual(DeepLink.taskAutopilotRun("taskautopilot-" + Self.runId)?.absoluteString,
                       "taskautopilot://show?run=" + Self.runId)
        let bad = ["", "taskautopilot-", Self.runId, "taskautopilot-" + Self.runId.uppercased(),
                   "taskautopilot-" + Self.runId + "0", "taskautopilot-" + String(Self.runId.dropLast()),
                   "taskautopilot-0b7f3c1e-5d2a-4e8b-9c41-7a2f6d3e8b1&",
                   "taskautopilot-0b7f3c1e-5d2a-4e8b-9c41-7a2f6d3e8b1g",
                   "taskautopilot-0b7f3c1e45d2a-4e8b-9c41-7a2f6d3e8b10",
                   "taskautopilot-------------------------------------",
                   "taskautopilot-0b7f3c1e-5d2a-4e8b-9c41-7a2f6d3e8b1\u{0661}",
                   "TASKAUTOPILOT-" + Self.runId, "local_" + Self.runId, "136b4f6d-0000-4000-8000-000000000000"]
        for id in bad { XCTAssertNil(DeepLink.taskAutopilotRun(id), id) }
    }
}
