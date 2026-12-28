import SwiftUI
import Combine

final class ProcessSettings: ObservableObject {
    @Published var values: [String: String] = [:]
    @Published var tail: [String: [String]] = [:]
    @Published var mode: Int = 0
    @Published var extruder: Int = 0
    @Published var rules: ProcessOptionRules = ProcessOptionRules()
    var committed: [String: String] = [:]
    private var baseline: [String: String] = [:]
    private var baselineTail: [String: [String]] = [:]

    private static let processKeys: Set<String> = {
        var set = Set<String>()
        for page in ProcessSchema.pages {
            for group in page.groups {
                for key in group.options {
                    set.insert(key)
                }
            }
        }
        for (key, def) in OptionDefs.all {
            if def.side == "process" && def.kind != .other {
                set.insert(key)
            }
        }
        return set
    }()

    var isBBL: Bool = false

    init() {
        for (key, def) in OptionDefs.all {
            guard ProcessSettings.processKeys.contains(key) else { continue }
            if let v = def.defaultValue {
                values[key] = v
                committed[key] = v
                baseline[key] = v
            }
        }
    }

    private static func display(_ def: OptionDef, _ s: String) -> String {
        def.kind == .bool ? ((s == "1" || s == "true") ? "true" : "false") : s
    }

    private static func stored(_ def: OptionDef, _ s: String) -> String {
        def.kind == .bool ? (s == "true" ? "1" : "0") : s
    }

    func load(_ config: PresetConfig, printer: Preset? = nil) {
        if let pr = printer {
            isBBL = (pr.vendor == "BBL" || pr.vendor.contains("Bambu"))
        }
        var v: [String: String] = [:]
        var t: [String: [String]] = [:]
        for (key, def) in OptionDefs.all {
            guard ProcessSettings.processKeys.contains(key) else { continue }
            var s: String? = config[key]?.scalar
            if s == nil { s = def.defaultValue }
            guard let str = s else { continue }
            v[key] = ProcessSettings.display(def, str)
            if case .list(let a)? = config[key], a.count > 1 {
                t[key] = a.dropFirst().map { ProcessSettings.display(def, $0) }
            }
        }
        values = v
        tail = t
        committed = v
        baseline = v
        baselineTail = t
    }

    func updateRules(store: PresetStore) {
        if let pr = store.printer {
            isBBL = (pr.vendor == "BBL" || pr.vendor.contains("Bambu"))
        }
        // Evaluate against the live store. A second PresetStore would load a
        // separate profile database and use the wrong printer/process selection.
        rules = OptionDependencies.rules(settings: self, store: store)
    }

    var isModified: Bool { values != baseline || tail != baselineTail }

    func discardChanges() {
        values = baseline
        tail = baselineTail
        committed = baseline
    }

    func changes(from config: PresetConfig) -> PresetConfig {
        var out = PresetConfig()
        for (key, def) in OptionDefs.all {
            guard ProcessSettings.processKeys.contains(key) else { continue }
            guard let now = values[key] else { continue }
            let rest = tail[key] ?? []
            if now == baseline[key] && rest == (baselineTail[key] ?? []) { continue }
            let first = ProcessSettings.stored(def, now)
            let others = rest.map { ProcessSettings.stored(def, $0) }
            if case .list(_)? = config[key] {
                out[key] = .list([first] + others)
            } else if !others.isEmpty {
                out[key] = .list([first] + others)
            } else {
                out[key] = .string(first)
            }
        }
        return out
    }

    func apply(adjustments: [String: String]) {
        for (k, v) in adjustments where values[k] != nil && values[k] != v {
            values[k] = v
            committed[k] = v
        }
    }

    func isVisible(_ def: OptionDef) -> Bool {
        guard def.mode <= mode else { return false }
        if rules.hidden.contains(def.key) { return false }
        return true
    }

    func isEnabled(_ def: OptionDef) -> Bool {
        return !rules.disabled.contains(def.key)
    }

    func resetToDefault(_ def: OptionDef) {
        if let defVal = def.defaultValue {
            values[def.key] = defVal
            committed[def.key] = defVal
        }
    }

    func cycleMode() { mode = (mode + 1) % 3 }

    private func normalized(_ def: OptionDef, _ raw: String) -> String? {
        let r = raw.trimmingCharacters(in: .whitespaces)
        let hasPercent = r.hasSuffix("%")
        let numberText = hasPercent ? String(r.dropLast()) : r
        guard var x = Double(numberText.trimmingCharacters(in: .whitespaces)) else { return nil }
        if let lo = def.min, x < lo { x = lo }
        if let hi = def.max, x > hi { x = hi }
        if def.kind == .int { x = x.rounded() }
        var text = String(format: "%g", x)
        if def.kind == .percent || (def.kind == .floatOrPercent && hasPercent) { text += "%" }
        return text
    }

    func commit(_ def: OptionDef) {
        switch def.kind {
        case .int, .float, .percent, .floatOrPercent:
            if let t = normalized(def, values[def.key] ?? "") {
                values[def.key] = t
                committed[def.key] = t
            } else {
                values[def.key] = committed[def.key] ?? ""
            }
        default:
            committed[def.key] = values[def.key] ?? ""
        }
    }

    func commitTail(_ def: OptionDef, _ i: Int) {
        guard var a = tail[def.key], i < a.count else { return }
        switch def.kind {
        case .int, .float, .percent, .floatOrPercent:
            if let t = normalized(def, a[i]) {
                a[i] = t
            } else {
                let old = baselineTail[def.key] ?? []
                a[i] = i < old.count ? old[i] : ""
            }
            tail[def.key] = a
        default:
            break
        }
    }
}
