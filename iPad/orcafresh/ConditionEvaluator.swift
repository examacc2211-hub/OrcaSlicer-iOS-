import Foundation
import Combine
// Evaluates compatible_printers_condition / compatible_prints_condition.
// Covers the syntax used by the official profiles (comparisons, =~ and !~ regex full match,
// indexing, and/or/not, parentheses). As in Preset.cpp, a condition that fails to evaluate
// counts as "compatible".
enum ConditionEvaluator {
    private enum Value { case num(Double), str(String), bool(Bool), regex(String) }
    private struct Failure: Error {}

    static func evaluate(_ text: String, lookup: @escaping (String) -> ConfigValue?) -> Bool {
        var p = Parser(c: Array(text), lookup: lookup)
        do {
            let v = try p.parseOr()
            p.skip()
            guard p.i >= p.c.count else { return true }
            return try ConditionEvaluator.truth(v)
        } catch {
            return true
        }
    }

    private static func truth(_ v: Value) throws -> Bool {
        switch v {
        case .bool(let b): return b
        case .num(let n): return n != 0
        case .str(let s): return s == "1" || s.lowercased() == "true"
        case .regex: throw Failure()
        }
    }

    private static func number(_ v: Value) -> Double? {
        switch v {
        case .num(let n): return n
        case .str(let s): return Double(s)
        case .bool(let b): return b ? 1 : 0
        case .regex: return nil
        }
    }

    private static func text(_ v: Value) -> String {
        switch v {
        case .str(let s): return s
        case .num(let n): return String(format: "%g", n)
        case .bool(let b): return b ? "1" : "0"
        case .regex(let r): return r
        }
    }

    private static func compare(_ op: String, _ l: Value, _ r: Value) throws -> Value {
        if op == "=~" || op == "!~" {
            guard case .regex(let pattern) = r,
                  let re = try? NSRegularExpression(pattern: "\\A(?:" + pattern + ")\\z",
                                                    options: [.dotMatchesLineSeparators]) else { throw Failure() }
            let s = text(l)
            let matched = re.firstMatch(in: s, options: [], range: NSRange(location: 0, length: (s as NSString).length)) != nil
            return .bool(op == "=~" ? matched : !matched)
        }
        if let a = number(l), let b = number(r) {
            switch op {
            case "==": return .bool(a == b)
            case "!=": return .bool(a != b)
            case "<": return .bool(a < b)
            case "<=": return .bool(a <= b)
            case ">": return .bool(a > b)
            case ">=": return .bool(a >= b)
            default: throw Failure()
            }
        }
        let a = text(l), b = text(r)
        switch op {
        case "==": return .bool(a == b)
        case "!=": return .bool(a != b)
        default: throw Failure()
        }
    }

    private struct Parser {
        let c: [Character]
        var i = 0
        let lookup: (String) -> ConfigValue?

        init(c: [Character], lookup: @escaping (String) -> ConfigValue?) {
            self.c = c
            self.lookup = lookup
        }

        mutating func skip() {
            while i < c.count && c[i].isWhitespace { i += 1 }
        }

        mutating func eat(_ s: String) -> Bool {
            skip()
            let a = Array(s)
            guard i + a.count <= c.count, Array(c[i..<(i + a.count)]) == a else { return false }
            i += a.count
            return true
        }

        mutating func eatWord(_ w: String) -> Bool {
            skip()
            let a = Array(w)
            guard i + a.count <= c.count, Array(c[i..<(i + a.count)]) == a else { return false }
            let j = i + a.count
            if j < c.count && (c[j].isLetter || c[j].isNumber || c[j] == "_") { return false }
            i = j
            return true
        }

        mutating func parseOr() throws -> Value {
            var l = try parseAnd()
            while eatWord("or") || eat("||") {
                let r = try parseAnd()
                let a = try ConditionEvaluator.truth(l)
                let b = try ConditionEvaluator.truth(r)
                l = .bool(a || b)
            }
            return l
        }

        mutating func parseAnd() throws -> Value {
            var l = try parseNot()
            while eatWord("and") || eat("&&") {
                let r = try parseNot()
                let a = try ConditionEvaluator.truth(l)
                let b = try ConditionEvaluator.truth(r)
                l = .bool(a && b)
            }
            return l
        }

        mutating func parseNot() throws -> Value {
            if eatWord("not") {
                let v = try parseNot()
                return .bool(!(try ConditionEvaluator.truth(v)))
            }
            skip()
            if i < c.count, c[i] == "!", !(i + 1 < c.count && (c[i + 1] == "=" || c[i + 1] == "~")) {
                i += 1
                let v = try parseNot()
                return .bool(!(try ConditionEvaluator.truth(v)))
            }
            return try parseCmp()
        }

        mutating func parseCmp() throws -> Value {
            let l = try parsePrimary()
            for op in ["==", "!=", "<=", ">=", "=~", "!~", "<", ">"] {
                if eat(op) {
                    let r = try parsePrimary()
                    return try ConditionEvaluator.compare(op, l, r)
                }
            }
            return l
        }

        mutating func parsePrimary() throws -> Value {
            skip()
            guard i < c.count else { throw Failure() }
            let ch = c[i]
            if ch == "(" {
                i += 1
                let v = try parseOr()
                guard eat(")") else { throw Failure() }
                return v
            }
            if ch == "\"" {
                i += 1
                var s = ""
                while i < c.count && c[i] != "\"" {
                    if c[i] == "\\" && i + 1 < c.count { i += 1 }
                    s.append(c[i])
                    i += 1
                }
                guard i < c.count else { throw Failure() }
                i += 1
                return .str(s)
            }
            if ch == "/" {
                i += 1
                var s = ""
                while i < c.count && c[i] != "/" {
                    if c[i] == "\\" && i + 1 < c.count {
                        if c[i + 1] != "/" { s.append("\\") }
                        s.append(c[i + 1])
                        i += 2
                    } else {
                        s.append(c[i])
                        i += 1
                    }
                }
                guard i < c.count else { throw Failure() }
                i += 1
                return .regex(s)
            }
            if ch.isNumber || (ch == "-" && i + 1 < c.count && c[i + 1].isNumber) {
                var s = String(ch)
                i += 1
                while i < c.count && (c[i].isNumber || c[i] == ".") { s.append(c[i]); i += 1 }
                guard let n = Double(s) else { throw Failure() }
                return .num(n)
            }
            if ch.isLetter || ch == "_" {
                var word = ""
                while i < c.count && (c[i].isLetter || c[i].isNumber || c[i] == "_") { word.append(c[i]); i += 1 }
                if word == "true" { return .bool(true) }
                if word == "false" { return .bool(false) }
                var idx: Int? = nil
                if i < c.count && c[i] == "[" {
                    i += 1
                    var n = ""
                    while i < c.count && c[i].isNumber { n.append(c[i]); i += 1 }
                    guard i < c.count, c[i] == "]", let k = Int(n) else { throw Failure() }
                    i += 1
                    idx = k
                }
                guard let v = lookup(word) else { throw Failure() }
                switch v {
                case .string(let s):
                    return .str(s)
                case .list(let a):
                    let k = idx ?? 0
                    guard k >= 0 && k < a.count else { throw Failure() }
                    return .str(a[k])
                }
            }
            throw Failure()
        }
    }
}
