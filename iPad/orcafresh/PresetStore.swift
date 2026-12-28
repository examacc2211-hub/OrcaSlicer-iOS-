import SwiftUI
import Combine
struct StoreError: LocalizedError {
    let text: String
    var errorDescription: String? { text }
}

// Holds the official presets, the user's presets and the current selection.
final class PresetStore: ObservableObject {
    @Published private(set) var isLoading = true
    @Published private(set) var summary = "Loading profiles…"
    @Published private(set) var printer: Preset?
    @Published private(set) var filamentSlots: [Preset?] = [nil]
    @Published private(set) var process: Preset?
    @Published private(set) var token = 0           // any selection / preset change
    @Published private(set) var processToken = 0    // process selection or contents changed
    @Published var message: String?

    private var byKey: [PresetKind: [String: Preset]] = [:]       // "vendor\u{1}name"
    private var byName: [PresetKind: [String: [Preset]]] = [:]
    private var users: [PresetKind: [String: Preset]] = [:]
    private(set) var models: [ModelInfo] = []
    private var defaults: PresetConfig = [:]
    private var compatCache: [String: [Preset]] = [:]
    private var excludedCache: [String: Set<String>]?
    @Published var showSetup = false
    @Published private(set) var installedVariants: Set<String> = []   // "vendor|model|variant"
    @Published private(set) var installedFilaments: Set<String> = []
    @Published private(set) var setupDone = false
    private(set) var vendorVersions: [String: String] = [:]
    private(set) var updatedVendors: Set<String> = []
    private let userDir: URL

    init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        userDir = base.appendingPathComponent("OrcaSlicer/user", isDirectory: true)
        loadUsers()
        loadInstalled()
        startLoading()
    }

    // MARK: Loading

    private func startLoading() {
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let data = SystemLoader.load()
            DispatchQueue.main.async { self?.finishLoading(data) }
        }
    }

    // Used after a profile update: reads the vendor data again. User presets are not touched.
    func reloadSystem() {
        isLoading = true
        summary = "Reloading profiles…"
        startLoading()
    }

    private func finishLoading(_ data: SystemData) {
        defaults = data.defaults
        byKey = [:]
        byName = [:]
        compatCache.removeAll()
        excludedCache = nil
        for p in data.presets {
            byKey[p.kind, default: [:]]["\(p.vendor)\u{1}\(p.name)"] = p
            byName[p.kind, default: [:]][p.name, default: []].append(p)
        }
        models = data.models.sorted { ($0.vendor, $0.name) < ($1.vendor, $1.name) }
        vendorVersions = data.vendorVersions
        updatedVendors = data.updatedVendors
        summary = data.diagnostic
        isLoading = false
        if printer == nil {
            restoreSelection()
        } else {
            // after a reload: point the selection at the refreshed presets
            if let p = printer { printer = find(p.kind, p.name) ?? p }
            if let p = process { process = find(p.kind, p.name) ?? p }
            filamentSlots = filamentSlots.map { s in s.flatMap { find($0.kind, $0.name) ?? $0 } }
        }
        token += 1
        processToken += 1
    }

    private func loadUsers() {
        for kind in PresetKind.allCases {
            let dir = userDir.appendingPathComponent(kind.rawValue, isDirectory: true)
            let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
            for f in files where f.pathExtension == "json" {
                guard let d = try? Data(contentsOf: f), let cfg = SystemLoader.parse(d),
                      let name = cfg["name"]?.scalar, !name.isEmpty else { continue }
                users[kind, default: [:]][name] = Preset(kind: kind, name: name, vendor: "", isSystem: false, own: cfg)
            }
        }
    }

    // MARK: Lookup and resolution (defaults, then parent chain, then own values)

    func find(_ kind: PresetKind, _ name: String) -> Preset? {
        if let u = users[kind]?[name] { return u }
        if let s = byName[kind]?[name]?.first(where: { $0.isInstantiable }) { return s }
        // a preset that was renamed by an update is still found by its old name
        for list in (byName[kind] ?? [:]).values {
            for p in list where p.isInstantiable && renamedFrom(p).contains(name) { return p }
        }
        return nil
    }

    // "renamed_from" lists older names of a preset, separated by ";".
    private func renamedFrom(_ p: Preset) -> [String] {
        (value(p, "renamed_from")?.scalar ?? "").split(separator: ";")
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }

    func parent(of p: Preset) -> Preset? {
        guard let n = p.inherits else { return nil }
        if p.isSystem, let x = byKey[p.kind]?["\(p.vendor)\u{1}\(n)"] { return x }
        let list = byName[p.kind]?[n] ?? []
        return list.first(where: { $0.vendor == "OrcaFilamentLibrary" }) ?? list.first
    }

    func value(_ p: Preset, _ key: String) -> ConfigValue? {
        var cur: Preset? = p
        var hops = 0
        while let c = cur, hops < 32 {
            if let v = c.own[key] { return v }
            cur = parent(of: c)
            hops += 1
        }
        return defaults[key]
    }

    func resolved(_ p: Preset) -> PresetConfig {
        var chain: [Preset] = []
        var cur: Preset? = p
        var hops = 0
        while let c = cur, hops < 32 {
            chain.append(c)
            cur = parent(of: c)
            hops += 1
        }
        var out = defaults
        for c in chain.reversed() { for (k, v) in c.own { out[k] = v } }
        return out
    }

    // MARK: Compatibility (Preset.cpp: is_compatible_with_printer / is_compatible_with_print)

    private func compatibleWithPrinter(_ p: Preset, _ pr: Preset) -> Bool {
        // Orca Filament Library rule (Preset.cpp): hidden when a printer has its own profile of the same alias
        if p.kind == .filament && p.vendor == "OrcaFilamentLibrary" {
            let ex = excludedFrom()[p.id] ?? []
            if ex.contains(pr.name) { return false }
            if let inh = pr.inherits, ex.contains(inh) { return false }
        }
        let list = value(p, "compatible_printers")?.listValues ?? []
        let cond = value(p, "compatible_printers_condition")?.scalar ?? ""
        if list.isEmpty && !cond.isEmpty {
            return ConditionEvaluator.evaluate(cond) { key in
                switch key {
                case "printer_preset": return .string(pr.name)
                case "num_extruders": return .string(String(self.value(pr, "nozzle_diameter")?.listValues.count ?? 1))
                default: return self.value(pr, key)
                }
            }
        }
        if list.isEmpty { return true }
        if list.contains(pr.name) { return true }
        if !pr.isSystem, let inh = pr.inherits, list.contains(inh) { return true }
        return false
    }

    private func compatibleWithPrint(_ p: Preset, _ pp: Preset) -> Bool {
        let list = value(p, "compatible_prints")?.listValues ?? []
        let cond = value(p, "compatible_prints_condition")?.scalar ?? ""
        if list.isEmpty && !cond.isEmpty {
            return ConditionEvaluator.evaluate(cond) { key in self.value(pp, key) }
        }
        return list.isEmpty || list.contains(pp.name)
    }

    // Presets of a kind that can be chosen with the current selection.
    func presets(for kind: PresetKind) -> [Preset] {
        let key = "\(kind.rawValue)|\(printer?.id ?? "-")|\(process?.id ?? "-")"
        if let c = compatCache[key] { return c }
        var all: [Preset] = (byName[kind] ?? [:]).values.flatMap { $0 }.filter { $0.isInstantiable }
        all += Array((users[kind] ?? [:]).values)
        all = all.filter { isVisible($0) }
        if kind != .machine {
            guard let pr = printer else { return [] }
            all = all.filter { compatibleWithPrinter($0, pr) }
            if kind == .filament, let pp = process { all = all.filter { compatibleWithPrint($0, pp) } }
        }
        all.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        compatCache[key] = all
        return all
    }

    func userPresets(_ kind: PresetKind) -> [Preset] {
        (users[kind] ?? [:]).values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func machinePresets(for m: ModelInfo) -> [Preset] {
        allMachinePresets(for: m).filter { isVisible($0) }
    }

    func allMachinePresets(for m: ModelInfo) -> [Preset] {
        (byName[.machine] ?? [:]).values.flatMap { $0 }
            .filter { $0.vendor == m.vendor && $0.isInstantiable && value($0, "printer_model")?.scalar == m.name }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    // MARK: Custom printers, user data, printer facts

    var userDirectory: URL { userDir }

    // Number of extruders (entries of nozzle_diameter) of the selected printer.
    var printerExtruderCount: Int {
        guard let p = printer else { return 1 }
        return max(1, value(p, "nozzle_diameter")?.listValues.count ?? 1)
    }

    // Preset::get_printer_type: the model_id of the vendor model that has the printer's model name.
    func printerTypeID(_ p: Preset) -> String {
        let name = value(p, "printer_model")?.scalar ?? ""
        return models.first(where: { $0.name == name })?.modelId ?? ""
    }

    func compatibleUserPresets(_ kind: PresetKind, with pr: Preset) -> [Preset] {
        userPresets(kind).filter { compatibleWithPrinter($0, pr) }
    }

    @discardableResult
    func saveCustom(kind: PresetKind, name: String, config: PresetConfig) throws -> Preset {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw StoreError(text: "Enter a name for the preset.") }
        if nameExists(kind, clean) { throw StoreError(text: "A \(kind.title.lowercased()) preset named “\(clean)” already exists.") }
        var own = config
        own["name"] = .string(clean)
        own["from"] = .string("User")
        own["type"] = .string(kind.rawValue)
        let p = Preset(kind: kind, name: clean, vendor: "", isSystem: false, own: own)
        try write(p)
        users[kind, default: [:]][clean] = p
        compatCache.removeAll()
        return p
    }

    // Custom printer of the setup wizard (ConfigWizard.cpp): gcode_flavor, printable_area and
    // nozzle_diameter go to the printer, filament_diameter to the filament, the extrusion widths
    // (scaled by nozzle diameter / 0.4) to the process; all three share the profile name.
    func createCustomPrinter(name: String, gcodeFlavor: String, bedWidth: Double, bedDepth: Double,
                             originX: Double, originY: Double, nozzle: Double, filament: Double) throws {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        for k in PresetKind.allCases where nameExists(k, clean) {
            throw StoreError(text: "A preset named “\(clean)” already exists.")
        }
        func f(_ v: Double) -> String { String(format: "%g", v) }
        func pt(_ x: Double, _ y: Double) -> String { f(x) + "x" + f(y) }
        let x0 = originX, y0 = originY, x1 = originX + bedWidth, y1 = originY + bedDepth
        let printerCfg: PresetConfig = [
            "gcode_flavor": .string(gcodeFlavor),
            "printable_area": .list([pt(x0, y0), pt(x1, y0), pt(x1, y1), pt(x0, y1)]),
            "nozzle_diameter": .list([f(nozzle)])
        ]
        let filamentCfg: PresetConfig = ["filament_diameter": .list([f(filament)])]
        var processCfg = PresetConfig()
        let widths: [(String, Double)] = [
            ("support_line_width", 0.35), ("top_surface_line_width", 0.40), ("initial_layer_line_width", 0.42),
            ("line_width", 0.45), ("inner_wall_line_width", 0.45), ("outer_wall_line_width", 0.45),
            ("sparse_infill_line_width", 0.45), ("internal_solid_infill_line_width", 0.45)]
        for (k, d) in widths { processCfg[k] = .string(String(format: "%.2f", d * nozzle / 0.4)) }
        let pr = try saveCustom(kind: .machine, name: clean, config: printerCfg)
        let fi = try saveCustom(kind: .filament, name: clean, config: filamentCfg)
        let pc = try saveCustom(kind: .process, name: clean, config: processCfg)
        selectPrinter(pr)
        selectProcess(pc)
        selectFilament(fi, slot: 0)
    }

    func useSaved(_ p: Preset, slot: Int? = nil) {
        if let refreshed = find(p.kind, p.name) {
            switch p.kind {
            case .machine: selectPrinter(refreshed)
            case .process: selectProcess(refreshed)
            case .filament: if let s = slot { selectFilament(refreshed, slot: s) }
            }
        }
    }

    // "Remove user profiles (a snapshot will be taken beforehand)": copies the user folder to
    // OrcaSlicer/snapshots/<time> first. Imported bundles in user/_local are kept.
    func removeAllUserPresets(snapshot: Bool) {
        let fm = FileManager.default
        if snapshot, fm.fileExists(atPath: userDir.path) {
            let dest = userDir.deletingLastPathComponent()
                .appendingPathComponent("snapshots/\(Int(Date().timeIntervalSince1970))", isDirectory: true)
            try? fm.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? fm.copyItem(at: userDir, to: dest)
        }
        for kind in PresetKind.allCases { try? fm.removeItem(at: userDir.appendingPathComponent(kind.rawValue)) }
        users = [:]
        compatCache.removeAll()
        if let p = printer, !p.isSystem { printer = nil }
        if process?.isSystem == false { process = nil }
        for i in filamentSlots.indices where filamentSlots[i]?.isSystem == false { filamentSlots[i] = nil }
        if let pr = printer { selectPrinter(pr) } else { changed(process: true) }
    }

    // MARK: Exclusion, installed printers/filaments and setup

    // Preset alias (set_custom_preset_alias): bare name; for root filaments only the text before "@".
    private func alias(_ p: Preset) -> String {
        let bare = p.name.split(separator: "/", omittingEmptySubsequences: false).last.map(String.init) ?? p.name
        if p.kind == .filament, p.inherits == nil, let at = bare.firstIndex(of: "@") {
            var a = String(bare[..<at])
            while let l = a.last, l.isWhitespace { a.removeLast() }
            return a.isEmpty ? bare : a
        }
        return bare
    }

    // update_library_profile_excluded_from(): library filaments with no printer list are excluded
    // from every printer that another preset of the same alias lists.
    private func excludedFrom() -> [String: Set<String>] {
        if let c = excludedCache { return c }
        let all = (byName[.filament] ?? [:]).values.flatMap { $0 }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        var libraryByAlias: [String: String] = [:]
        for p in all where p.vendor == "OrcaFilamentLibrary" {
            if (value(p, "compatible_printers")?.listValues ?? []).isEmpty { libraryByAlias[alias(p)] = p.id }
        }
        var out: [String: Set<String>] = [:]
        for p in all {
            let list = value(p, "compatible_printers")?.listValues ?? []
            if list.isEmpty { continue }
            if let id = libraryByAlias[alias(p)] { out[id, default: []].formUnion(list) }
        }
        excludedCache = out
        return out
    }

    // set_visible_from_appconfig(): before the setup is done everything is shown.
    private func isVisible(_ p: Preset) -> Bool {
        guard p.isSystem, setupDone else { return true }
        switch p.kind {
        case .machine:
            let m = value(p, "printer_model")?.scalar ?? ""
            let v = value(p, "printer_variant")?.scalar ?? ""
            if m.isEmpty || v.isEmpty { return true }
            return installedVariants.contains("\(p.vendor)|\(m)|\(v)")
        case .filament:
                    return installedFilaments.contains(p.name) || renamedFrom(p).contains { oldName in
                        installedFilaments.contains(oldName)
                    }
        case .process:
            return true
        }
    }

    private func loadInstalled() {
        let d = UserDefaults.standard
        installedVariants = Set(d.stringArray(forKey: "setup.variants") ?? [])
        installedFilaments = Set(d.stringArray(forKey: "setup.filaments") ?? [])
        setupDone = d.bool(forKey: "setup.done")
    }

    func variantKey(_ m: ModelInfo, _ p: Preset) -> String {
        "\(m.vendor)|\(m.name)|\(value(p, "printer_variant")?.scalar ?? "")"
    }

    func machinePreset(forVariantKey key: String) -> Preset? {
        let c = key.components(separatedBy: "|")
        guard c.count >= 3 else { return nil }
        return (byName[.machine] ?? [:]).values.flatMap { $0 }.first {
            $0.vendor == c[0] && $0.isInstantiable
                && value($0, "printer_model")?.scalar == c[1] && value($0, "printer_variant")?.scalar == c[2]
        }
    }

    func visibleModels() -> [ModelInfo] {
        guard setupDone else { return models }
        let keys = Set(installedVariants.compactMap { v -> String? in
            let c = v.components(separatedBy: "|")
            return c.count >= 3 ? c[0] + "|" + c[1] : nil
        })
        return models.filter { keys.contains($0.id) }
    }

    // Filaments offered in the setup: compatible with at least one chosen printer.
    func wizardFilaments(forVariants keys: Set<String>) -> [Preset] {
        let printers = keys.compactMap { machinePreset(forVariantKey: $0) }
        guard !printers.isEmpty else { return [] }
        return (byName[.filament] ?? [:]).values.flatMap { $0 }
            .filter { preset in
                preset.isInstantiable && printers.contains { printer in
                    compatibleWithPrinter(preset, printer)
                }
            }
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    func defaultMaterials(forVariants keys: Set<String>) -> Set<String> {
        var out = Set<String>()
        for k in keys {
            guard let pr = machinePreset(forVariantKey: k) else { continue }
            for n in modelDefaultMaterials(pr) where byName[.filament]?[n] != nil { out.insert(n) }
        }
        return out
    }

    // load_installed_filaments(): a printer without a compatible installed filament gets its
    // model's default materials.
    func applySetup(variants: Set<String>, filaments: Set<String>) {
        var fils = filaments
        for key in variants {
            guard let pr = machinePreset(forVariantKey: key) else { continue }
            let hasCompatible = fils.contains { n in
                guard let f = byName[.filament]?[n]?.first else { return false }
                return compatibleWithPrinter(f, pr)
            }
            if hasCompatible { continue }
            for n in modelDefaultMaterials(pr) where byName[.filament]?[n] != nil { fils.insert(n) }
        }
        installedVariants = variants
        installedFilaments = fils
        setupDone = true
        let d = UserDefaults.standard
        d.set(Array(variants), forKey: "setup.variants")
        d.set(Array(fils), forKey: "setup.filaments")
        d.set(true, forKey: "setup.done")
        compatCache.removeAll()
        if let p = printer, !isVisible(p) { printer = nil }
        if printer == nil, let first = presets(for: .machine).first {
            selectPrinter(first)
        } else {
            refreshFilaments(preferDefaultMaterials: false)
            changed(process: true)
        }
    }

    // MARK: Selection

    func selectPrinter(_ p: Preset) {
        printer = p
        let wanted = value(p, "default_print_profile")?.scalar ?? ""
        let procs = presets(for: .process)
        process = procs.first(where: { $0.name == wanted }) ?? procs.first
        refreshFilaments(preferDefaultMaterials: true)
        changed(process: true)
    }

    func selectProcess(_ p: Preset) {
        process = p
        refreshFilaments(preferDefaultMaterials: false)
        changed(process: true)
    }

    func selectFilament(_ p: Preset, slot: Int) {
        guard slot >= 0 && slot < filamentSlots.count else { return }
        filamentSlots[slot] = p
        changed(process: false)
    }

    func addFilamentSlot() {
        filamentSlots.append(filamentSlots.last ?? nil)
        changed(process: false)
    }

    func removeLastFilamentSlot() {
        guard filamentSlots.count > 1 else { return }
        filamentSlots.removeLast()
        changed(process: false)
    }

    private func modelDefaultMaterials(_ pr: Preset) -> [String] {
        let modelName = value(pr, "printer_model")?.scalar ?? ""
        return models.first(where: { $0.name == modelName && (pr.isSystem ? $0.vendor == pr.vendor : true) })?.defaultMaterials ?? []
    }

    private func refreshFilaments(preferDefaultMaterials: Bool) {
        guard let pr = printer else { return }
        let fils = presets(for: .filament)
        let mats = modelDefaultMaterials(pr)
        var slots = filamentSlots
        for i in slots.indices {
            if let f = slots[i], fils.contains(f) { continue }
            slots[i] = nil
        }
        for i in slots.indices where slots[i] == nil {
            slots[i] = (preferDefaultMaterials ? mats.compactMap { n in fils.first(where: { $0.name == n }) }.first : nil) ?? fils.first
        }
        filamentSlots = slots
    }

    private func changed(process: Bool) {
        token += 1
        if process { processToken += 1 }
        let d = UserDefaults.standard
        d.set(printer?.name, forKey: "sel.printer")
        d.set(self.process?.name, forKey: "sel.process")
        d.set(filamentSlots.compactMap { $0?.name }, forKey: "sel.filaments")
    }

    private func restoreSelection() {
        let d = UserDefaults.standard
        guard let pn = d.string(forKey: "sel.printer"), let pr = find(.machine, pn) else { return }
        printer = pr
        let procs = presets(for: .process)
        let wanted = d.string(forKey: "sel.process") ?? value(pr, "default_print_profile")?.scalar ?? ""
        process = procs.first(where: { $0.name == wanted }) ?? procs.first
        let names = d.stringArray(forKey: "sel.filaments") ?? []
        let fils = presets(for: .filament)
        var slots: [Preset?] = names.map { n in fils.first(where: { $0.name == n }) }
        if slots.isEmpty { slots = [nil] }
        filamentSlots = slots
        refreshFilaments(preferDefaultMaterials: true)
    }

    // MARK: User presets (stored as OrcaSlicer-format JSON; only changed options are kept)

    private func fileURL(_ kind: PresetKind, _ name: String) -> URL {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|")
        let stem = name.components(separatedBy: bad).joined(separator: "_")
        return userDir.appendingPathComponent(kind.rawValue, isDirectory: true).appendingPathComponent(stem + ".json")
    }

    static func jsonData(_ cfg: PresetConfig) -> Data? {
        var o: [String: Any] = [:]
        for (k, v) in cfg { o[k] = v.jsonObject }
        return try? JSONSerialization.data(withJSONObject: o, options: [.prettyPrinted, .sortedKeys])
    }

    private func write(_ p: Preset) throws {
        let url = fileURL(p.kind, p.name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        guard let d = PresetStore.jsonData(p.own) else { throw StoreError(text: "Could not encode the preset.") }
        try d.write(to: url, options: .atomic)
    }

    func nameExists(_ kind: PresetKind, _ name: String) -> Bool {
        users[kind]?[name] != nil || byName[kind]?[name] != nil
    }

    @discardableResult
    func saveUser(kind: PresetKind, name: String, base: Preset, changes: PresetConfig) throws -> Preset {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw StoreError(text: "Enter a name for the preset.") }
        let overwritesSelf = !base.isSystem && base.name == clean
        if nameExists(kind, clean) && !overwritesSelf { throw StoreError(text: "A \(kind.title.lowercased()) preset named “\(clean)” already exists.") }
        var own: PresetConfig = base.isSystem ? [:] : base.own
        for (k, v) in changes { own[k] = v }
        own["name"] = .string(clean)
        own["from"] = .string("User")
        own["type"] = .string(kind.rawValue)
        if base.isSystem { own["inherits"] = .string(base.name) }
        else if let i = base.inherits { own["inherits"] = .string(i) }
        let p = Preset(kind: kind, name: clean, vendor: "", isSystem: false, own: own)
        try write(p)
        users[kind, default: [:]][clean] = p
        compatCache.removeAll()
        return p
    }

    func renameUser(_ p: Preset, to newName: String) throws {
        guard !p.isSystem else { throw StoreError(text: "System presets cannot be renamed.") }
        let clean = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { throw StoreError(text: "Enter a name for the preset.") }
        if clean == p.name { return }
        if nameExists(p.kind, clean) { throw StoreError(text: "A preset named “\(clean)” already exists.") }
        var own = p.own
        own["name"] = .string(clean)
        let np = Preset(kind: p.kind, name: clean, vendor: "", isSystem: false, own: own)
        try write(np)
        try? FileManager.default.removeItem(at: fileURL(p.kind, p.name))
        users[p.kind]?[p.name] = nil
        users[p.kind, default: [:]][clean] = np
        compatCache.removeAll()
        replaceSelected(p, with: np)
    }

    func deleteUser(_ p: Preset) {
        guard !p.isSystem else { return }
        try? FileManager.default.removeItem(at: fileURL(p.kind, p.name))
        users[p.kind]?[p.name] = nil
        compatCache.removeAll()
        let fallback = p.inherits.flatMap { find(p.kind, $0) }
        switch p.kind {
        case .machine:
            if printer == p { printer = fallback; if let f = fallback { selectPrinter(f) } else { changed(process: true) } }
        case .process:
            if process == p { process = fallback ?? presets(for: .process).first; changed(process: true) }
        case .filament:
            for i in filamentSlots.indices where filamentSlots[i] == p {
                filamentSlots[i] = fallback ?? presets(for: .filament).first
            }
            changed(process: false)
        }
    }

    private func replaceSelected(_ old: Preset, with new: Preset) {
        if printer == old { printer = new }
        if process == old { process = new }
        for i in filamentSlots.indices where filamentSlots[i] == old { filamentSlots[i] = new }
        changed(process: process == new)
    }

    // MARK: Import / export of single-preset JSON files

    func importPreset(from url: URL) -> Preset? {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), var cfg = SystemLoader.parse(data),
              let name = cfg["name"]?.scalar, !name.isEmpty,
              let t = cfg["type"]?.scalar, let kind = PresetKind(rawValue: t) else {
            message = "This file is not an OrcaSlicer preset (it needs “name” and “type”: machine, filament or process)."
            return nil
        }
        var finalName = name
        var n = 1
        while nameExists(kind, finalName) { n += 1; finalName = "\(name) (imported \(n))" }
        cfg["name"] = .string(finalName)
        cfg["from"] = .string("User")
        cfg["instantiation"] = nil
        let p = Preset(kind: kind, name: finalName, vendor: "", isSystem: false, own: cfg)
        do {
            try write(p)
            users[kind, default: [:]][finalName] = p
            compatCache.removeAll()
            message = "Imported “\(finalName)”."
            return p
        } catch {
            message = error.localizedDescription
            return nil
        }
    }

    func exportFile(for p: Preset) -> URL? {
        var cfg = p.isSystem ? resolved(p) : p.own
        cfg["name"] = .string(p.name)
        cfg["type"] = .string(p.kind.rawValue)
        guard let d = PresetStore.jsonData(cfg) else { return nil }
        let stem = p.name.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|")).joined(separator: "_")
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(stem + ".json")
        do { try d.write(to: url, options: .atomic); return url } catch { return nil }
    }
}
