import Foundation
import Combine

struct SystemData {
    var presets: [Preset] = []
    var models: [ModelInfo] = []
    var defaults: PresetConfig = [:]
    var vendors = 0
    var failed = 0
    var profileRootFound = false
    var indexedVendors = 0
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

// Reads the official OrcaSlicer JSON profile tree directly. The iPad project
// does not keep a second, generated set of vendor .pack archives.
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
        if let u = ProfileLocation.find(["Resources/Profiles/option_defaults.json", "Resources/option_defaults.json", "option_defaults.json"]),
           let d = try? Data(contentsOf: u),
           let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] {
            for (k, v) in o { if let cv = ConfigValue(json: v) { out.defaults[k] = cv } }
        }

        guard let root = ProfileLocation.root else {
            out.diagnostic = "The official profile folder was not found inside the installed app bundle. Expected vendor JSON indexes and matching folders."
            return out
        }
        out.profileRootFound = true
        let fm = FileManager.default
        let indexes = ((try? fm.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [])
            .filter { file in
                guard file.pathExtension == "json" else { return false }
                let vendor = file.deletingPathExtension().lastPathComponent
                var isDirectory: ObjCBool = false
                return fm.fileExists(atPath: root.appendingPathComponent(vendor).path, isDirectory: &isDirectory)
                    && isDirectory.boolValue
            }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        if indexes.isEmpty {
            out.diagnostic = "The official profile folder was found, but it contains no vendor JSON indexes."
            return out
        }

        func readPresetFile(vendor: String, subPath: String) -> Data? {
            let parts = subPath.split(separator: "/", omittingEmptySubsequences: false)
            guard !subPath.hasPrefix("/"), !parts.isEmpty,
                  !parts.contains(".."), !parts.contains(".") else { return nil }
            let vendorRoot = root.appendingPathComponent(vendor, isDirectory: true).standardizedFileURL
            let file = parts.reduce(vendorRoot) { $0.appendingPathComponent(String($1)) }.standardizedFileURL
            guard file.path.hasPrefix(vendorRoot.path + "/") else { return nil }
            return try? Data(contentsOf: file)
        }

        for indexURL in indexes {
            let vendor = indexURL.deletingPathExtension().lastPathComponent
            guard let idxData = try? Data(contentsOf: indexURL),
                  let index = VendorIndex(data: idxData) else {
                out.failed += 1
                out.indexFailures += 1
                continue
            }
            out.vendors += 1
            out.indexedVendors += 1
            out.vendorVersions[vendor] = index.version
            func add(_ entries: [VendorEntry], _ kind: PresetKind) {
                for entry in entries {
                    guard let bytes = readPresetFile(vendor: vendor, subPath: entry.subPath),
                          let cfg = parse(bytes) else {
                        out.failed += 1
                        continue
                    }
                    out.presets.append(Preset(kind: kind, name: cfg["name"]?.scalar ?? entry.name,
                                              vendor: vendor, isSystem: true, own: cfg))
                }
            }
            add(index.machines, .machine)
            add(index.filaments, .filament)
            add(index.processes, .process)
            for entry in index.models {
                guard let bytes = readPresetFile(vendor: vendor, subPath: entry.subPath),
                      let cfg = parse(bytes) else {
                    out.failed += 1
                    continue
                }
                func split(_ key: String) -> [String] {
                    (cfg[key]?.scalar ?? "").split(separator: ";")
                        .map { String($0).trimmingCharacters(in: .whitespaces) }
                }
                out.models.append(ModelInfo(vendor: vendor, name: cfg["name"]?.scalar ?? entry.name,
                                            modelId: cfg["model_id"]?.scalar ?? "",
                                            nozzles: split("nozzle_diameter"),
                                            family: cfg["family"]?.scalar ?? "",
                                            defaultMaterials: split("default_materials")))
            }
        }
        out.diagnostic = "Official profiles found: \(out.vendors) vendor indexes; printer models: \(out.models.count); presets: \(out.presets.count); unreadable files: \(out.failed)."
        return out
    }
}
