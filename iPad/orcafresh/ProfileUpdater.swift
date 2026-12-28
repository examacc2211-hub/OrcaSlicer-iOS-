import SwiftUI
import Combine
struct UpdateError: LocalizedError {
    let text: String
    var errorDescription: String? { text }
}

// Official update flow (PresetUpdater.cpp): ask the update server for the vendor's newest profile
// version; if newer, download the package (needs <vendor>.json and a <vendor> folder), and keep it
// in Application Support. SystemLoader then prefers it over the bundled copy.
// User presets live in their own folder and reference system presets by name, so they are untouched.
// NOT SUPPORTED: the ".opc" package format (PresetCacheFormat.cpp): a binary cache whose layout depends
// on the desktop build's option tables. Such packages are reported and skipped.
@MainActor
final class ProfileUpdater: ObservableObject {
    @Published var busy = false
    @Published var log: [String] = []

    static let endpoint = "https://check-version.orcaslicer.com/profile"
    static let appVersion = "2.6.0-dev"      // SoftFever_VERSION in version.inc at commit b493101

    // Returns true when at least one vendor package was installed.
    func check(vendors: [String], current: [String: String]) async -> Bool {
        busy = true
        defer { busy = false }
        log = []
        var installedAny = false
        for v in vendors {
            do {
                if try await update(vendor: v, current: current[v] ?? "") { installedAny = true }
            } catch {
                log.append("\(v): \(error.localizedDescription)")
            }
        }
        if vendors.isEmpty { log.append("No vendors to check.") }
        return installedAny
    }

    private func update(vendor: String, current: String) async throws -> Bool {
        guard var comps = URLComponents(string: ProfileUpdater.endpoint) else { return false }
        comps.queryItems = [URLQueryItem(name: "vendor", value: vendor),
                            URLQueryItem(name: "orca_version", value: ProfileUpdater.appVersion)]
        guard let url = comps.url else { return false }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        let (data, resp) = try await URLSession.shared.data(for: req)
        guard (resp as? HTTPURLResponse)?.statusCode == 200,
              let j = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let online = j["vendor_version"] as? String,
              let dl = j["download_url"] as? String,
              let dlURL = URL(string: dl) else {
            log.append("\(vendor): no update information from the server.")
            return false
        }
        guard VersionCompare.isNewer(online, than: current) else {
            log.append("\(vendor): up to date (\(current.isEmpty ? "unknown" : current)).")
            return false
        }
        let (zipData, r2) = try await URLSession.shared.data(from: dlURL)
        guard (r2 as? HTTPURLResponse)?.statusCode == 200 else {
            throw UpdateError(text: "download failed.")
        }
        try install(vendor: vendor, zip: zipData)
        log.append("\(vendor): updated to \(online).")
        return true
    }

    private func install(vendor: String, zip: Data) throws {
        let reader = try ZipReader(data: zip)
        let fm = FileManager.default
        let root = SystemLoader.updatesRoot
        let stage = root.deletingLastPathComponent().appendingPathComponent("stage-" + vendor, isDirectory: true)
        try? fm.removeItem(at: stage)
        try fm.createDirectory(at: stage, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: stage) }

        for e in reader.entries where !e.name.hasSuffix("/") {
            let parts = e.name.split(separator: "/")
            if e.name.hasPrefix("/") || parts.contains("..") { continue }   // stay inside the folder
            let target = stage.appendingPathComponent(e.name)
            try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try reader.extract(e).write(to: target)
        }
        let opc = stage.appendingPathComponent(vendor + ".opc")
        if fm.fileExists(atPath: opc.path) && !fm.fileExists(atPath: stage.appendingPathComponent(vendor + ".json").path) {
            throw UpdateError(text: "this package uses the .opc preset-cache format (a binary cache tied to the desktop build), which cannot be read here.")
        }
        let json = stage.appendingPathComponent(vendor + ".json")
        let folder = stage.appendingPathComponent(vendor)
        guard fm.fileExists(atPath: json.path),
              let items = try? fm.contentsOfDirectory(atPath: folder.path), !items.isEmpty else {
            throw UpdateError(text: "the package does not contain \(vendor).json and a \(vendor) folder.")
        }
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try? fm.removeItem(at: root.appendingPathComponent(vendor))
        try? fm.removeItem(at: root.appendingPathComponent(vendor + ".json"))
        try fm.moveItem(at: json, to: root.appendingPathComponent(vendor + ".json"))
        try fm.moveItem(at: folder, to: root.appendingPathComponent(vendor))
    }
}

struct ProfileUpdateSheet: View {
    @EnvironmentObject var store: PresetStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var updater = ProfileUpdater()

    private var vendors: [String] {
        var set = Set(store.installedVariants.compactMap { $0.components(separatedBy: "|").first })
        if let p = store.printer, p.isSystem { set.insert(p.vendor) }
        if store.vendorVersions["OrcaFilamentLibrary"] != nil { set.insert("OrcaFilamentLibrary") }
        return set.filter { !$0.isEmpty }.sorted()
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Vendors checked") {
                    ForEach(vendors, id: \.self) { v in
                        HStack {
                            Text(v)
                            Spacer()
                            if store.updatedVendors.contains(v) { Text("updated").font(.caption).foregroundColor(Theme.accent) }
                            Text(store.vendorVersions[v] ?? "-").foregroundColor(.secondary)
                        }
                    }
                }
                if !updater.log.isEmpty {
                    Section("Result") {
                        ForEach(updater.log, id: \.self) { Text($0).font(.footnote) }
                    }
                }
                Section {
                    Button {
                        Task {
                            let installed = await updater.check(vendors: vendors, current: store.vendorVersions)
                            if installed { store.reloadSystem() }
                        }
                    } label: {
                        HStack {
                            Text("Check for profile updates")
                            if updater.busy { ProgressView() }
                        }
                    }
                    .disabled(updater.busy)
                } footer: {
                    Text("Your own presets are kept.")
                }
            }
            .navigationTitle("Profile updates")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
    }
}
