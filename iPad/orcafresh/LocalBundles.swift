import SwiftUI
import Combine
struct LocalBundle: Identifiable {
    let id: String
    let type: String
    let importedAt: Date?
    let printers: Int
    let filaments: Int
    let processes: Int
    let directory: URL
}

// Imported bundles that carry a manifest are kept in user/_local/<bundle_id>/ together with
// bundle_metadata.json (PresetBundle::import_presets). The file name is verified; the fields written
// into it here are the manifest plus imported_time, not the exact official schema.
enum LocalBundles {
    static func root(_ store: PresetStore) -> URL {
        store.userDirectory.appendingPathComponent("_local", isDirectory: true)
    }

    static func saveMetadata(manifest: [String: Any], directory: URL) {
        var m = manifest
        if m["imported_time"] == nil { m["imported_time"] = Int(Date().timeIntervalSince1970) }
        if m["id"] == nil { m["id"] = directory.lastPathComponent }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let d = try? JSONSerialization.data(withJSONObject: m, options: [.prettyPrinted, .sortedKeys]) {
            try? d.write(to: directory.appendingPathComponent("bundle_metadata.json"), options: .atomic)
        }
    }

    static func list(_ store: PresetStore) -> [LocalBundle] {
        let fm = FileManager.default
        let dirs = (try? fm.contentsOfDirectory(at: root(store), includingPropertiesForKeys: nil)) ?? []
        var out: [LocalBundle] = []
        for dir in dirs {
            guard let d = try? Data(contentsOf: dir.appendingPathComponent("bundle_metadata.json")),
                  let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { continue }
            let t = o["imported_time"] as? Int
            out.append(LocalBundle(id: dir.lastPathComponent,
                                   type: (o["bundle_type"] as? String) ?? "",
                                   importedAt: t.map { Date(timeIntervalSince1970: TimeInterval($0)) },
                                   printers: (o["printer_config"] as? [Any])?.count ?? 0,
                                   filaments: (o["filament_config"] as? [Any])?.count ?? 0,
                                   processes: (o["process_config"] as? [Any])?.count ?? 0,
                                   directory: dir))
        }
        return out.sorted { ($0.importedAt ?? .distantPast) > ($1.importedAt ?? .distantPast) }
    }

    static func remove(_ b: LocalBundle) {
        try? FileManager.default.removeItem(at: b.directory)
    }
}

struct LocalBundlesSheet: View {
    @EnvironmentObject var store: PresetStore
    @Environment(\.dismiss) private var dismiss
    @State private var bundles: [LocalBundle] = []

    var body: some View {
        NavigationStack {
            List {
                if bundles.isEmpty {
                    Text("No imported bundles.").foregroundColor(.secondary)
                }
                ForEach(bundles) { b in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(b.id).font(.system(size: 13))
                        Text("\(b.printers) printer, \(b.filaments) filament, \(b.processes) process files"
                             + (b.importedAt.map { " · " + $0.formatted(date: .abbreviated, time: .shortened) } ?? ""))
                            .font(.caption).foregroundColor(.secondary)
                    }
                }
                .onDelete { idx in
                    for i in idx { LocalBundles.remove(bundles[i]) }
                    bundles = LocalBundles.list(store)
                }
            }
            .navigationTitle("Imported bundles")
            .navigationBarTitleDisabled()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { bundles = LocalBundles.list(store) }
        }
    }
}

private extension View {
    func navigationBarTitleDisabled() -> some View { self.navigationBarTitleDisplayMode(.inline) }
}
