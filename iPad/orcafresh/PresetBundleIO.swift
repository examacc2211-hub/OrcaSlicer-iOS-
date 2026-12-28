import Foundation
import Combine
// Preset archives (.orca_bundle, .orca_printer, .orca_filament).
// Export follows ExportPresetBundleDialog.cpp: a ZIP with printer/<name>.json, filament/<name>.json and
// process/<name>.json plus bundle_structure.json (version, bundle_id, bundle_type, printer_preset_name,
// printer_config, filament_config, process_config). A printer bundle carries the user filament and
// process presets that are compatible with the printer; print-host settings are removed from printers.
// Import follows PresetBundle::import_presets: folders are ignored and every JSON file is imported; a
// bundle with bundle_structure.json is also kept under user/_local/<bundle_id> (see LocalBundles).
// NOT PORTED: bed model/texture assets that a bundle manifest can reference.
enum PresetBundleIO {
    static func importBundle(from url: URL, into store: PresetStore) -> [Preset] {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            store.message = "Could not read the file."
            return []
        }
        let reader: ZipReader
        do { reader = try ZipReader(data: data) } catch {
            store.message = error.localizedDescription
            return []
        }

        // manifest -> local bundle registry
        var manifest: [String: Any]? = nil
        if let e = reader.entries.first(where: { ($0.name.split(separator: "/").last.map(String.init) ?? $0.name) == "bundle_structure.json" }),
           let d = try? reader.extract(e),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            manifest = o
        }
        var bundleDir: URL? = nil
        if let m = manifest {
            var id = (m["bundle_id"] as? String) ?? ""
            if id.isEmpty { id = UUID().uuidString }
            if id.contains("/") || id.contains("\\") || id.contains("..") {
                store.message = "The bundle id is not valid, so the bundle was not imported."
                return []
            }
            bundleDir = LocalBundles.root(store).appendingPathComponent(id, isDirectory: true)
        }

        let tmp = URL(fileURLWithPath: NSTemporaryDirectory())
            .appendingPathComponent("import-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tmp) }

        var imported: [Preset] = []
        var skipped = 0
        for e in reader.entries where !e.name.hasSuffix("/") {
            let parts = e.name.split(separator: "/").map(String.init)
            let base = parts.last ?? e.name
            if base == "bundle_structure.json" || !base.lowercased().hasSuffix(".json") { continue }
            guard let d = try? reader.extract(e) else { skipped += 1; continue }
            if let dir = bundleDir, !e.name.hasPrefix("/"), !parts.contains("..") {
                let kept = dir.appendingPathComponent(e.name)
                try? FileManager.default.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? d.write(to: kept)
            }
            let f = tmp.appendingPathComponent(base)
            try? d.write(to: f)
            if let p = store.importPreset(from: f) { imported.append(p) } else { skipped += 1 }
        }
        if let m = manifest, let dir = bundleDir {
            LocalBundles.saveMetadata(manifest: m, directory: dir)
        }
        store.message = "Imported \(imported.count) preset(s)" + (skipped > 0 ? "; \(skipped) skipped." : ".")
        return imported
    }

    private static func safeName(_ s: String) -> String {
        s.components(separatedBy: CharacterSet(charactersIn: "/\\:*?\"<>|")).joined(separator: "_")
    }

    private static let printHostKeys = ["print_host", "print_host_webui", "printhost_apikey", "printhost_cafile",
                                        "printhost_user", "printhost_password", "printhost_port"]

    private static func configData(_ p: Preset, store: PresetStore) -> Data? {
        var cfg = p.isSystem ? store.resolved(p) : p.own
        cfg["name"] = .string(p.name)
        cfg["type"] = .string(p.kind.rawValue)
        if p.kind == .machine { for k in printHostKeys { cfg[k] = nil } }
        return PresetStore.jsonData(cfg)
    }

    // The official export of selected printers with their compatible user filaments and processes.
    static func exportPrinterBundle(_ printers: [Preset], store: PresetStore) -> URL? {
        var filaments: [Preset] = []
        var processes: [Preset] = []
        for pr in printers {
            for f in store.compatibleUserPresets(.filament, with: pr) where !filaments.contains(f) { filaments.append(f) }
            for q in store.compatibleUserPresets(.process, with: pr) where !processes.contains(q) { processes.append(q) }
        }
        let name = printers.count == 1 ? printers[0].name : "export"
        return build(printers: printers, filaments: filaments, processes: processes, fileName: name, store: store)
    }

    // Any presets, in the same layout (used for a single filament or process preset).
    static func exportPresets(_ presets: [Preset], fileName: String, store: PresetStore) -> URL? {
        build(printers: presets.filter { $0.kind == .machine },
              filaments: presets.filter { $0.kind == .filament },
              processes: presets.filter { $0.kind == .process },
              fileName: fileName, store: store)
    }

    private static func build(printers: [Preset], filaments: [Preset], processes: [Preset],
                              fileName: String, store: PresetStore) -> URL? {
        guard !(printers.isEmpty && filaments.isEmpty && processes.isEmpty) else {
            store.message = "There are no presets to export."
            return nil
        }
        var zip = ZipWriter()
        var printerEntries: [String] = []
        var filamentEntries: [String] = []
        var processEntries: [String] = []
        func add(_ p: Preset, folder: String, into list: inout [String]) {
            guard let d = configData(p, store: store) else { return }
            let entry = folder + "/" + safeName(p.name) + ".json"
            zip.add(name: entry, data: d)
            list.append(entry)
        }
        for p in printers { add(p, folder: "printer", into: &printerEntries) }
        for p in filaments { add(p, folder: "filament", into: &filamentEntries) }
        for p in processes { add(p, folder: "process", into: &processEntries) }
        let clock = String(Int(Date().timeIntervalSince1970))
        let manifest: [String: Any] = [
            "version": "",
            "bundle_id": "offline__" + clock,
            "bundle_type": "printer config bundle",
            "printer_preset_name": "export",
            "printer_config": printerEntries,
            "filament_config": filamentEntries,
            "process_config": processEntries
        ]
        if let d = try? JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys]) {
            zip.add(name: "bundle_structure.json", data: d)
        }
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(safeName(fileName) + ".orca_bundle")
        do {
            try zip.finish().write(to: url, options: .atomic)
            return url
        } catch {
            store.message = error.localizedDescription
            return nil
        }
    }
}
