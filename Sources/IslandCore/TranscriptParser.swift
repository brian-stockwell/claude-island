import Foundation

/// Turns lines of a session transcript (~/.claude/projects/<dir>/<session>.jsonl) into synthetic
/// events, for sessions that never reached us through a hook. Subagent (sidechain) lines are ignored.
public enum TranscriptParser {
    public static func events(fromLine line: Data, now: Date = Date()) -> [HookEvent] {
        guard let o = (try? JSONSerialization.jsonObject(with: line)) as? JSONObject,
              let type = o["type"] as? String,
              let sid = o["sessionId"] as? String else { return [] }
        if (o["isSidechain"] as? Bool) == true { return [] }
        let at = (o["timestamp"] as? String).flatMap(parseDate) ?? now
        let cwd = o["cwd"] as? String
        func ev(_ k: EventKind) -> HookEvent {
            HookEvent(kind: k, sessionId: sid, cwd: cwd, receivedAt: at, origin: .transcript)
        }
        switch type {
        case "custom-title":
            return []  // titles come from the session registry
        case "assistant":
            guard let msg = o["message"] as? JSONObject else { return [] }
            let content = msg["content"] as? [JSONObject] ?? []
            var out: [HookEvent] = []
            for c in content where (c["type"] as? String) == "tool_use" {
                var e = ev(.preToolUse)
                e.toolName = c["name"] as? String
                e.toolInput = c["input"] as? JSONObject
                e.toolUseId = c["id"] as? String
                out.append(e)
            }
            if out.isEmpty, (msg["stop_reason"] as? String) == "end_turn" { out.append(ev(.stop)) }
            return out
        case "user":
            if (o["isMeta"] as? Bool) == true { return [] }
            guard let msg = o["message"] as? JSONObject else { return [] }
            if let text = msg["content"] as? String {
                if text.hasPrefix("[Request interrupted") { return [ev(.stop)] }
                guard isRealPrompt(text) else { return [] }
                var e = ev(.userPromptSubmit); e.prompt = text
                return [e]
            }
            let content = msg["content"] as? [JSONObject] ?? []
            var out: [HookEvent] = []
            for c in content {
                switch c["type"] as? String {
                case "tool_result":
                    var e = ev(.postToolUse); e.toolUseId = c["tool_use_id"] as? String
                    e.toolError = (c["is_error"] as? Bool) == true
                    out.append(e)
                case "text":
                    if let t = c["text"] as? String, t.hasPrefix("[Request interrupted") { out.append(ev(.stop)); continue }
                    if out.isEmpty, let t = c["text"] as? String, isRealPrompt(t) {
                        var e = ev(.userPromptSubmit); e.prompt = t
                        out.append(e)
                    }
                default: break
                }
            }
            return out
        default:
            return []
        }
    }

    static func isRealPrompt(_ t: String) -> Bool {
        let s = t.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { return false }
        for tag in ["<command-", "<local-command", "<system-reminder", "<task-notification", "Caveat:", "[Request interrupted"] where s.hasPrefix(tag) {
            return false
        }
        return true
    }

    // ISO8601DateFormatter is thread-safe; build them once.
    nonisolated(unsafe) private static let fractional: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
    nonisolated(unsafe) private static let plain = ISO8601DateFormatter()

    static func parseDate(_ s: String) -> Date? {
        fractional.date(from: s) ?? plain.date(from: s)
    }
}
