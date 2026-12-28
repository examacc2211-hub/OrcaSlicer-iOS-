import SwiftUI
import Combine

// State of the Printer / Filament settings editors (the iPad counterpart of TabPrinter / TabFilament).
// All values are kept as lists of strings, exactly like the preset JSON files. Only the options that
// differ from the loaded preset are written back when saving.
final class PresetEditorModel: ObservableObject {
    let kind: PresetKind                  // .machine or .filament
    let slot: Int                         // filament slot of the sidebar (ignored for printers)
    let store: PresetStore
    private(set) var base: Preset

    @Published private(set) var values: [String: [String]] = [:]
    @Published private(set) var rules: [String: RuleResult] = [:]
    @Published var extruder = 0           // Extruder page: which extruder is edited
    @Published var mode = 0 { didSet { recompute() } }

    private var baseline: [String: [String]] = [:]
    private var reference: [String: [String]] = [:]       // values of the system parent ("lock" state)
    private var isList: [String: Bool] = [:]
    private var printerValues: [String: [String]] = [:]
    private var isBBL = false

    // Options of the Extruder page are per extruder (index = selected extruder).
    static let extruderKeys: Set<String> = {
        var s = Set<String>()
        for p in PrinterSchema.pages where p.title == "Extruder" {
            for g in p.groups { for it in g.items {
                switch it {
                case .option(let o): s.insert(o.key)
                case .line(_, _, let os): for o in os { s.insert(o.key) }
                case .widget: break
                }
            } }
        }
        return s
    }()

    static func schemaKeys(_ kind: PresetKind) -> Set<String> {
        var s = Set<String>()
        let pages = kind == .machine ? PrinterSchema.pages : FilamentSchema.pages
        for p in pages { for g in p.groups { for it in g.items {
            switch it {
            case .option(let o): s.insert(o.key)
            case .line(_, _, let os): for o in os { s.insert(o.key) }
            case .widget(let w): s.insert(w)
            }
        } } }
        return s
    }

    init(store: PresetStore, base: Preset, slot: Int) {
        self.store = store
        self.base = base
        self.kind = base.kind
        self.slot = slot
        reload()
    }

    // MARK: loading
    func reload() {
        let cfg = store.resolved(base)
        var v: [String: [String]] = [:]
        var lists: [String: Bool] = [:]
        for (k, val) in cfg {
            switch val {
            case .string(let s): v[k] = [s]; lists[k] = false
            case .list(let a): v[k] = a; lists[k] = true
            }
        }
        for k in PresetEditorModel.schemaKeys(kind) {
            if v[k] == nil, let d = OptionDefs.all[k] {
                v[k] = [d.defaultValue ?? ""]
                lists[k] = d.isVector
            }
        }
        values = v
        baseline = v
        isList = lists
        let ref: Preset? = base.isSystem ? base : store.parent(of: base)
        if let r = ref {
            var rv: [String: [String]] = [:]
            for (k, val) in store.resolved(r) { rv[k] = val.listValues.isEmpty ? [""] : val.listValues }
            reference = rv
        } else {
            reference = [:]
        }
        if kind == .machine {
            let vendorPreset = base.isSystem ? base : store.parent(of: base)
            isBBL = vendorPreset?.vendor == "BBL"
        } else if let p = store.printer {
            var pv: [String: [String]] = [:]
            for (k, val) in store.resolved(p) { pv[k] = val.listValues }
            printerValues = pv
            isBBL = p.vendor == "BBL" || store.parent(of: p)?.vendor == "BBL"
        }
        extruder = 0
        recompute()
    }

    private func recompute() {
        let ctx = RuleContext(cfg: values, printer: kind == .machine ? values : printerValues, isBBL: isBBL, mode: mode)
        rules = OptionRules.rules(for: kind, ctx)
    }

    // MARK: value access
    func index(for key: String) -> Int {
        (kind == .machine && PresetEditorModel.extruderKeys.contains(key)) ? extruder : 0
    }

    func get(_ key: String) -> String {
        if key == "extruders_count" { return String(values["nozzle_diameter"]?.count ?? 1) }
        let a = values[key] ?? []
        if a.isEmpty { return OptionDefs.all[key]?.defaultValue ?? "" }
        let i = index(for: key)
        return i < a.count ? a[i] : a[a.count - 1]
    }

    func set(_ key: String, _ v: String) {
        if key == "extruders_count" { setExtruderCount(Int(v) ?? 1); return }
        var a = values[key] ?? []
        if a.isEmpty { a = [OptionDefs.all[key]?.defaultValue ?? ""] }
        let i = index(for: key)
        while a.count <= i { a.append(a.last ?? "") }
        a[i] = v
        values[key] = a
        recompute()
    }

    func getList(_ key: String) -> [String] { values[key] ?? [] }

    func setList(_ key: String, _ a: [String]) {
        values[key] = a
        isList[key] = true
        recompute()
    }

    // Validation of typed numbers (min / max of the option definition); invalid input restores the saved value.
    func commit(_ def: OptionDef) {
        let raw = get(def.key).trimmingCharacters(in: .whitespaces)
        switch def.kind {
        case .int, .float, .percent, .floatOrPercent:
            if raw == "nil" { return }
            let pct = raw.hasSuffix("%")
            guard var x = Double((pct ? String(raw.dropLast()) : raw).trimmingCharacters(in: .whitespaces)) else {
                set(def.key, baseline[def.key].flatMap { i in i.isEmpty ? nil : i[min(index(for: def.key), i.count - 1)] } ?? "")
                return
            }
            if let lo = def.min, x < lo { x = lo }
            if let hi = def.max, x > hi { x = hi }
            if def.kind == .int { x = x.rounded() }
            var t = String(format: "%g", x)
            if def.kind == .percent || (def.kind == .floatOrPercent && pct) { t += "%" }
            set(def.key, t)
        default:
            break
        }
    }

    // Extruder count: Orca resizes the per-extruder options of the printer (extruders_count_changed).
    // UNVERIFIED approximation: the Extruder-page options plus every other numeric/boolean/enum list that currently has
    // one value per extruder are resized.
    func setExtruderCount(_ n: Int) {
        let count = max(1, min(16, n))
        let old = values["nozzle_diameter"]?.count ?? 1
        if count == old { return }
        var v = values
        for (k, a) in values {
            let def = OptionDefs.all[k]
            let candidate = PresetEditorModel.extruderKeys.contains(k)
                || ((isList[k] ?? false) && a.count == old && (def?.isVector ?? false) && def?.kind != .other
                    && def?.kind != .string && !k.hasPrefix("machine_max_") && !k.hasPrefix("compatible_"))
            guard candidate, !a.isEmpty else { continue }
            var b = a
            while b.count < count { b.append(b[b.count - 1]) }
            if b.count > count { b = Array(b[0..<count]) }
            v[k] = b
        }
        values = v
        extruder = min(extruder, count - 1)
        recompute()
    }

    // MARK: dirty / reset state
    var isDirty: Bool { values != baseline }
    func isModified(_ key: String) -> Bool { values[key] != baseline[key] }

    // nil: no system value to compare with
    func differsFromSystem(_ key: String) -> Bool? {
        guard !reference.isEmpty, let r = reference[key] else { return nil }
        return values[key] != r
    }

    func resetToSaved(_ key: String) { values[key] = baseline[key]; recompute() }
    func resetToSystem(_ key: String) { if let r = reference[key] { values[key] = r; recompute() } }
    func discard() { values = baseline; recompute() }

    // value of the printer option behind a filament override (filament_retraction_length -> retraction_length)
    func printerValue(forOverride key: String) -> String {
        let pk = String(key.dropFirst("filament_".count))
        let p = printerValues[pk]
        if let f = p?.first { return f }
        return OptionDefs.all[pk]?.defaultValue ?? OptionDefs.all[key]?.defaultValue ?? "0"
    }

    // MARK: saving
    func changes() -> PresetConfig {
        var out = PresetConfig()
        for (k, a) in values where baseline[k] != a {
            let list = isList[k] ?? (OptionDefs.all[k]?.isVector ?? false)
            out[k] = list ? .list(a) : .string(a.first ?? "")
        }
        return out
    }

    // name == nil: overwrite the (user) preset being edited
    @discardableResult
    func save(as name: String?) throws -> Preset {
        let target = name ?? base.name
        let p = try store.saveUser(kind: kind, name: target, base: base, changes: changes())
        store.useSaved(p, slot: slot)
        base = p
        reload()
        return p
    }
}
