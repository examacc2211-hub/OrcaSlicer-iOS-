import Foundation
import Combine
// Reads a vendor pack: the official JSON files of one vendor, byte-for-byte, in one container.
// Layout: 10 ASCII digits (header length), JSON header {"files":[[path,offset,length],...]}, data.
// VendorIndex and ProfileLocation read the official JSON profile tree directly.
// No generated .pack copy is needed inside the iPad project.

struct VendorEntry {
    let name: String
    let subPath: String
}

// <Vendor>.json: lists which files make up the vendor's models and presets (as in PresetBundle.cpp).
struct VendorIndex {
    let name: String
    let version: String
    let models: [VendorEntry]
    let processes: [VendorEntry]
    let filaments: [VendorEntry]
    let machines: [VendorEntry]

    init?(data: Data) {
        var d = data
        if d.starts(with: [0xEF, 0xBB, 0xBF]) { d = d.dropFirst(3) }
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
              let n = o["name"] as? String else { return nil }
        func list(_ key: String) -> [VendorEntry] {
            (o[key] as? [[String: Any]] ?? []).compactMap { e in
                guard let nm = e["name"] as? String, let sp = e["sub_path"] as? String else { return nil }
                return VendorEntry(name: nm, subPath: sp)
            }
        }
        name = n
        version = o["version"] as? String ?? ""
        models = list("machine_model_list")
        processes = list("process_list")
        filaments = list("filament_list")
        machines = list("machine_list")
    }
}

enum ProfileLocation {
    // Finds a path inside the app bundle or its resource bundles.
    static func find(_ relatives: [String]) -> URL? {
        let fm = FileManager.default
        var bases: [URL] = []
        let bundles = [Bundle.main] + Bundle.allBundles.filter { $0.bundleURL != Bundle.main.bundleURL }
        for bundle in bundles {
            if let r = bundle.resourceURL { bases.append(r) }
            bases.append(bundle.bundleURL)
            bases.append(bundle.bundleURL.appendingPathComponent("Contents/Resources", isDirectory: true))
            if let r = bundle.resourceURL {
                bases.append(r.appendingPathComponent("orcafresh", isDirectory: true))
            }
        }
        for b in bases {
            for rel in relatives {
                let u = b.appendingPathComponent(rel)
                if fm.fileExists(atPath: u.path) { return u }
            }
        }
        return nil
    }

    static let root: URL? = {
        let fm = FileManager.default
        let bundles = [Bundle.main] + Bundle.allBundles.filter { $0.bundleURL != Bundle.main.bundleURL }
        var bases: [URL] = []
        for bundle in bundles {
            if let resourceURL = bundle.resourceURL { bases.append(resourceURL) }
            bases.append(bundle.bundleURL)
        }
        let relatives = ["Resources/Profiles", "Profiles", "Resources/profiles", "profiles",
                         "orcafresh/Resources/Profiles", "Contents/Resources/Profiles"]
        for base in bases {
            for relative in relatives {
                let candidate = base.appendingPathComponent(relative, isDirectory: true)
                var isDirectory: ObjCBool = false
                guard fm.fileExists(atPath: candidate.path, isDirectory: &isDirectory),
                      isDirectory.boolValue,
                      let entries = try? fm.contentsOfDirectory(at: candidate, includingPropertiesForKeys: nil) else { continue }
                let hasVendor = entries.contains { file in
                    guard file.pathExtension == "json" else { return false }
                    let vendor = file.deletingPathExtension().lastPathComponent
                    var vendorIsDirectory: ObjCBool = false
                    return fm.fileExists(atPath: candidate.appendingPathComponent(vendor, isDirectory: true).path,
                                         isDirectory: &vendorIsDirectory) && vendorIsDirectory.boolValue
                }
                if hasVendor { return candidate }
            }
        }
        return nil
    }()
}
