import Foundation

/// A JSON value that keeps object key order, so editing someone's settings.json moves nothing they
/// wrote. Serialisation matches Python's `json.dumps(indent=n, ensure_ascii=False)` byte for byte
/// for ordinary files, so the in-app installer and `scripts/hooks_config.py` produce identical files.
public indirect enum OJSON: Sendable {
    case object([Member])
    case array([OJSON])
    case string(String)
    /// The number's literal text from the file (re-emitted the way Python would).
    case number(String)
    case bool(Bool)
    case null

    public struct Member: Sendable {
        public var key: String
        public var value: OJSON
        public init(_ key: String, _ value: OJSON) { self.key = key; self.value = value }
    }

    public struct ParseError: Error, CustomStringConvertible, Sendable {
        public let description: String
    }

    // MARK: access

    public var members: [Member]? { if case .object(let m) = self { return m }; return nil }
    public var items: [OJSON]? { if case .array(let a) = self { return a }; return nil }
    public var stringValue: String? { if case .string(let s) = self { return s }; return nil }
    public var boolValue: Bool? { if case .bool(let b) = self { return b }; return nil }

    /// Last value for `key` (Python's dict keeps the last duplicate).
    public subscript(key: String) -> OJSON? {
        members?.last(where: { $0.key == key })?.value
    }

    public func has(_ key: String) -> Bool { members?.contains { $0.key == key } ?? false }

    /// Sets `key` in place if present (first occurrence, later duplicates dropped), else appends it.
    public mutating func set(_ key: String, _ value: OJSON) {
        guard case .object(var m) = self else { return }
        if let i = m.firstIndex(where: { $0.key == key }) {
            m[i].value = value
            m = m.enumerated().filter { $0.offset == i || $0.element.key != key }.map(\.element)
        } else {
            m.append(Member(key, value))
        }
        self = .object(m)
    }

    public mutating func remove(_ key: String) {
        guard case .object(let m) = self else { return }
        self = .object(m.filter { $0.key != key })
    }

    /// Python `==` on the parsed values: objects ignore key order, 1 == 1.0.
    public func same(as other: OJSON) -> Bool {
        switch (self, other) {
        case (.object, .object):
            let a = dedup, b = other.dedup
            guard a.count == b.count else { return false }
            for (k, v) in a { guard let w = b[k], v.same(as: w) else { return false } }
            return true
        case (.array(let a), .array(let b)):
            return a.count == b.count && zip(a, b).allSatisfy { $0.same(as: $1) }
        case (.string(let a), .string(let b)): return a == b
        case (.number(let a), .number(let b)): return a == b || (Double(a).flatMap { x in Double(b).map { x == $0 } } ?? false)
        case (.bool(let a), .bool(let b)): return a == b
        case (.null, .null): return true
        default: return false
        }
    }

    private var dedup: [String: OJSON] {
        var d: [String: OJSON] = [:]
        for m in members ?? [] { d[m.key] = m.value }
        return d
    }

    // MARK: parse

    public static func parse(_ text: String) throws -> OJSON {
        var p = Parser(Array(text.unicodeScalars))
        p.skipSpace()
        let v = try p.value()
        p.skipSpace()
        guard p.i == p.s.count else { throw p.fail("extra data") }
        return v
    }

    private struct Parser {
        let s: [Unicode.Scalar]
        var i = 0
        init(_ s: [Unicode.Scalar]) { self.s = s }

        func fail(_ what: String) -> ParseError { ParseError(description: "\(what) at character \(i)") }

        mutating func skipSpace() {
            while i < s.count, [" ", "\t", "\n", "\r"].contains(s[i]) { i += 1 }
        }

        mutating func value() throws -> OJSON {
            guard i < s.count else { throw fail("unexpected end") }
            switch s[i] {
            case "{": return try object()
            case "[": return try array()
            case "\"": return .string(try string())
            case "t": try word("true"); return .bool(true)
            case "f": try word("false"); return .bool(false)
            case "n": try word("null"); return .null
            case "N": try word("NaN"); return .number("NaN")
            case "I": try word("Infinity"); return .number("Infinity")
            default: return try number()
            }
        }

        mutating func word(_ w: String) throws {
            for c in w.unicodeScalars {
                guard i < s.count, s[i] == c else { throw fail("expected \(w)") }
                i += 1
            }
        }

        mutating func object() throws -> OJSON {
            i += 1
            var m: [Member] = []
            skipSpace()
            if i < s.count, s[i] == "}" { i += 1; return .object(m) }
            while true {
                skipSpace()
                guard i < s.count, s[i] == "\"" else { throw fail("expected a key") }
                let k = try string()
                skipSpace()
                guard i < s.count, s[i] == ":" else { throw fail("expected ':'") }
                i += 1
                skipSpace()
                m.append(Member(k, try value()))
                skipSpace()
                guard i < s.count else { throw fail("unterminated object") }
                if s[i] == "," { i += 1; continue }
                if s[i] == "}" { i += 1; return .object(m) }
                throw fail("expected ',' or '}'")
            }
        }

        mutating func array() throws -> OJSON {
            i += 1
            var a: [OJSON] = []
            skipSpace()
            if i < s.count, s[i] == "]" { i += 1; return .array(a) }
            while true {
                skipSpace()
                a.append(try value())
                skipSpace()
                guard i < s.count else { throw fail("unterminated array") }
                if s[i] == "," { i += 1; continue }
                if s[i] == "]" { i += 1; return .array(a) }
                throw fail("expected ',' or ']'")
            }
        }

        mutating func hex4() throws -> UInt32 {
            guard i + 4 <= s.count else { throw fail("bad \\u escape") }
            var v: UInt32 = 0
            for _ in 0..<4 {
                guard let d = Int(String(s[i]), radix: 16) else { throw fail("bad \\u escape") }
                v = v * 16 + UInt32(d); i += 1
            }
            return v
        }

        mutating func string() throws -> String {
            i += 1
            var out = String.UnicodeScalarView()
            while true {
                guard i < s.count else { throw fail("unterminated string") }
                let c = s[i]
                if c == "\"" { i += 1; return String(out) }
                if c.value < 0x20 { throw fail("control character in string") }
                if c != "\\" { out.append(c); i += 1; continue }
                i += 1
                guard i < s.count else { throw fail("bad escape") }
                let e = s[i]; i += 1
                switch e {
                case "\"": out.append("\"")
                case "\\": out.append("\\")
                case "/": out.append("/")
                case "b": out.append("\u{08}")
                case "f": out.append("\u{0C}")
                case "n": out.append("\n")
                case "r": out.append("\r")
                case "t": out.append("\t")
                case "u":
                    var v = try hex4()
                    if (0xD800..<0xDC00).contains(v), i + 1 < s.count, s[i] == "\\", s[i + 1] == "u" {
                        let save = i
                        i += 2
                        let lo = try hex4()
                        if (0xDC00..<0xE000).contains(lo) { v = 0x10000 + ((v - 0xD800) << 10) + (lo - 0xDC00) } else { i = save }
                    }
                    guard let u = Unicode.Scalar(v) else { throw fail("lone surrogate in string") }
                    out.append(u)
                default: throw fail("bad escape")
                }
            }
        }

        mutating func number() throws -> OJSON {
            let start = i
            if i < s.count, s[i] == "-" {
                i += 1
                if i < s.count, s[i] == "I" { try word("Infinity"); return .number("-Infinity") }
            }
            func digits() -> Int { var n = 0; while i < s.count, ("0"..."9").contains(s[i]) { i += 1; n += 1 }; return n }
            guard i < s.count else { throw fail("expected a value") }
            if s[i] == "0" { i += 1 } else if digits() == 0 { throw fail("expected a value") }
            if i < s.count, s[i] == "." {
                i += 1
                guard digits() > 0 else { throw fail("bad number") }
            }
            if i < s.count, s[i] == "e" || s[i] == "E" {
                i += 1
                if i < s.count, s[i] == "+" || s[i] == "-" { i += 1 }
                guard digits() > 0 else { throw fail("bad number") }
            }
            return .number(String(String.UnicodeScalarView(s[start..<i])))
        }
    }

    // MARK: serialise (Python json.dumps, ensure_ascii=False)

    public func dumps(indent: Int) -> String {
        var out = ""
        write(&out, indent: indent, level: 0)
        return out
    }

    private func write(_ out: inout String, indent: Int, level: Int) {
        let pad = String(repeating: " ", count: indent * (level + 1))
        let close = String(repeating: " ", count: indent * level)
        switch self {
        case .object(let m):
            if m.isEmpty { out += "{}"; return }
            out += "{\n"
            // Python dict: one entry per key, at the first key's position with the last value.
            var seen = Set<String>()
            let entries = m.compactMap { e -> Member? in
                guard seen.insert(e.key).inserted else { return nil }
                return Member(e.key, self[e.key] ?? e.value)
            }
            for (n, e) in entries.enumerated() {
                out += pad + Self.quote(e.key) + ": "
                e.value.write(&out, indent: indent, level: level + 1)
                out += n == entries.count - 1 ? "\n" : ",\n"
            }
            out += close + "}"
        case .array(let a):
            if a.isEmpty { out += "[]"; return }
            out += "[\n"
            for (n, v) in a.enumerated() {
                out += pad
                v.write(&out, indent: indent, level: level + 1)
                out += n == a.count - 1 ? "\n" : ",\n"
            }
            out += close + "]"
        case .string(let s): out += Self.quote(s)
        case .number(let n): out += Self.pythonNumber(n)
        case .bool(let b): out += b ? "true" : "false"
        case .null: out += "null"
        }
    }

    static func quote(_ s: String) -> String {
        var o = "\""
        for u in s.unicodeScalars {
            switch u {
            case "\"": o += "\\\""
            case "\\": o += "\\\\"
            case "\n": o += "\\n"
            case "\r": o += "\\r"
            case "\t": o += "\\t"
            case "\u{08}": o += "\\b"
            case "\u{0C}": o += "\\f"
            default:
                if u.value < 0x20 { o += String(format: "\\u%04x", u.value) } else { o.unicodeScalars.append(u) }
            }
        }
        return o + "\""
    }

    /// Python re-emits ints as written (minus a sign on zero) and floats as `repr(float)`.
    static func pythonNumber(_ lit: String) -> String {
        if ["NaN", "Infinity", "-Infinity"].contains(lit) { return lit }
        let isFloat = lit.contains(where: { $0 == "." || $0 == "e" || $0 == "E" })
        if !isFloat { return lit == "-0" ? "0" : lit }
        guard let d = Double(lit) else { return lit }
        if d.isInfinite { return d < 0 ? "-Infinity" : "Infinity" }
        return "\(d)"   // shortest round-trip, same switch to exponent form as Python's repr
    }
}
