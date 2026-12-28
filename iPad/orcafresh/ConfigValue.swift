import Foundation
import Combine
// OrcaSlicer JSON presets store every option as a string or an array of strings.
enum ConfigValue: Equatable {
    case string(String)
    case list([String])

    init?(json: Any) {
        if let s = json as? String { self = .string(s) }
        else if let a = json as? [Any] { self = .list(a.map { ConfigValue.text($0) }) }
        else if let n = json as? NSNumber { self = .string(n.stringValue) }
        else { return nil }
    }

    private static func text(_ x: Any) -> String {
        if let s = x as? String { return s }
        if let n = x as? NSNumber { return n.stringValue }
        return ""
    }

    var scalar: String {
        switch self {
        case .string(let s): return s
        case .list(let a): return a.first ?? ""
        }
    }

    var listValues: [String] {
        switch self {
        case .string(let s): return s.isEmpty ? [] : [s]
        case .list(let a): return a
        }
    }

    var jsonObject: Any {
        switch self {
        case .string(let s): return s
        case .list(let a): return a
        }
    }
}

typealias PresetConfig = [String: ConfigValue]
