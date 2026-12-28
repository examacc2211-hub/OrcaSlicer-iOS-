import Foundation
import Combine
// Reads a vendor pack: the official JSON files of one vendor, byte-for-byte, in one container.
// Layout: 10 ASCII digits (header length), JSON header {"files":[[path,offset,length],...]}, data.
struct ProfilePack {
    private let data: Data
    private let base: Int
    private let index: [String: (Int, Int)]

    init?(url: URL) {
        guard let d = try? Data(contentsOf: url, options: .mappedIfSafe), d.count > 10,
              let hlen = Int(String(decoding: d.subdata(in: 0..<10), as: UTF8.self)),
              hlen >= 0, d.count >= 10 + hlen,
              let obj = try? JSONSerialization.jsonObject(with: d.subdata(in: 10..<(10 + hlen))) as? [String: Any],
              let files = obj["files"] as? [[Any]] else { return nil }
        var idx: [String: (Int, Int)] = [:]
        for f in files where f.count == 3 {
            if let p = f[0] as? String, let o = f[1] as? Int, let l = f[2] as? Int { idx[p] = (o, l) }
        }
        self.data = d
        self.base = 10 + hlen
        self.index = idx
    }

    func bytes(_ path: String) -> Data? {
        guard let e = index[path],
              e.0 >= 0, e.1 >= 0,
              e.0 <= data.count - base,
              e.1 <= data.count - base - e.0 else { return nil }
        return data.subdata(in: (base + e.0)..<(base + e.0 + e.1))
    }
}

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

        // Folder-synchronized Xcode resources can land either under Resources/Profiles,
        // directly under Profiles, or in a nested resource bundle depending on target setup.
        // Check only likely parent directories and their immediate entries; do not recursively
        // walk the large profile asset collection.
        let relatives = [
            "Resources/Profiles",
            "Profiles",
            "Resources",
            "orcafresh/Resources/Profiles",
            "orcafresh/Profiles",
            "Resources/orcafresh/Resources/Profiles",
            "Contents/Resources/Profiles",
            "Contents/Resources/orcafresh/Resources/Profiles"
        ]
        for base in bases {
            for relative in relatives {
                let candidate = base.appendingPathComponent(relative, isDirectory: true)
                var isDirectory: ObjCBool = false
                guard fm.fileExists(atPath: candidate.path, isDirectory: &isDirectory), isDirectory.boolValue,
                      let entries = try? fm.contentsOfDirectory(at: candidate, includingPropertiesForKeys: nil),
                      entries.contains(where: { $0.pathExtension == "pack" }) else { continue }
                return candidate
            }
        }
        return nil
    }()
}
