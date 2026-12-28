import Foundation
import Combine
struct SystemData {
    var presets: [Preset] = []
    var models: [ModelInfo] = []
    var defaults: PresetConfig = [:]
    var vendors = 0
    var failed = 0
    var profileRootFound = false
    var packFiles = 0
    var indexedVendors = 0
    var packOpenFailures = 0
    var indexFailures = 0
    var diagnostic = "Profile loading has not started."
    var vendorVersions: [String: String] = [:]
    var updatedVendors: Set<String> = []
}

enum VersionCompare {
    static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }
        let y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0
            let r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }
}

// Reads the bundled official profiles (the packs contain the original JSON files unchanged).
enum SystemLoader {
    static func parse(_ data: Data) -> PresetConfig? {
        var d = data
        if d.starts(with: [0xEF, 0xBB, 0xBF]) { d = d.dropFirst(3) }
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return nil }
        var out = PresetConfig()
        for (k, v) in o { if let cv = ConfigValue(json: v) { out[k] = cv } }
        return out
    }

    static var updatesRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("OrcaSlicer/updates/profiles", isDirectory: true)
    }

    static func load() -> SystemData {
        var out = SystemData()

        // Defaults of every option (generated from PrintConfig.cpp). Presets are built as
        // defaults, then the parent chain, then the preset's own values (PresetBundle.cpp).
        if let u = ProfileLocation.find(["Resources/option_defaults.json", "option_defaults.json"]),
           let d = try? Data(contentsOf: u),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            for (k, v) in o { if let cv = ConfigValue(json: v) { out.defaults[k] = cv } }
        }

        guard let root = ProfileLocation.root else {
            out.diagnostic = "The profile folder was not found inside the installed app bundle. Checked the app resource root and the preserved orcafresh/Resources/Profiles folder path."
            return out
        }
        out.profileRootFound = true
        let urls = ((try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .filter { $0.pathExtension == "pack" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        out.packFiles = urls.count

        if urls.isEmpty {
            out.diagnostic = "The profile directory was found in the app bundle, but it contains no vendor pack files."
            return out
        }

        for url in urls {
            let vendor = url.deletingPathExtension().lastPathComponent
            guard let pack = ProfilePack(url: url) else {
                out.failed += 1
                out.packOpenFailures += 1
                continue
            }
            guard let idxData = try? Data(contentsOf: root.appendingPathComponent(vendor + ".json")),
                  let index = VendorIndex(data: idxData) else {
                out.failed += 1
                out.indexFailures += 1
                continue
            }
            out.vendors += 1
            out.indexedVendors += 1
            out.vendorVersions[vendor] = index.version

            func add(_ entries: [VendorEntry], _ kind: PresetKind) {
                for e in entries {
                    guard let bytes = pack.bytes(e.subPath), let cfg = parse(bytes) else {
                        out.failed += 1
                        continue
                    }
                    out.presets.append(Preset(kind: kind, name: cfg["name"]?.scalar ?? e.name,
                                              vendor: vendor, isSystem: true, own: cfg))
                }
            }
            add(index.machines, .machine)
            add(index.filaments, .filament)
            add(index.processes, .process)

            for e in index.models {
                guard let bytes = pack.bytes(e.subPath), let cfg = parse(bytes) else { out.failed += 1; continue }
                func split(_ k: String) -> [String] {
                    (cfg[k]?.scalar ?? "").split(separator: ";").map { String($0).trimmingCharacters(in: .whitespaces) }
                }
                out.models.append(ModelInfo(vendor: vendor, name: cfg["name"]?.scalar ?? e.name,
                                            modelId: cfg["model_id"]?.scalar ?? "",
                                            nozzles: split("nozzle_diameter"),
                                            family: cfg["family"]?.scalar ?? "",
                                            defaultMaterials: split("default_materials")))
            }
        }
        out.diagnostic = "Profile folder found: \(root.lastPathComponent). Vendor packs: \(out.packFiles); valid vendor indexes: \(out.indexedVendors); printer models: \(out.models.count); presets: \(out.presets.count); unreadable files: \(out.failed)."
        return out
    }
}
