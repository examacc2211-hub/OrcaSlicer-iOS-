import SwiftUI
import UniformTypeIdentifiers
import Combine

private struct ExportItem: Identifiable {
    let url: URL
    var id: URL { url }
}

private enum NameMode { case saveAs, rename }

struct PresetBar: View {
    let kind: PresetKind
    var slot: Int = 0
    @EnvironmentObject var store: PresetStore
    @EnvironmentObject var process: ProcessSettings
    @State private var showPicker = false
    @State private var showName = false
    @State private var nameMode: NameMode = .saveAs
    @State private var nameText = ""
    @State private var showImporter = false
    @State private var showUpdates = false
    @State private var showBundles = false
    @State private var exportItem: ExportItem?

    @State private var pendingPreset: Preset? = nil
    @State private var showUnsavedAlert = false

    private var current: Preset? {
        switch kind {
        case .machine: return store.printer
        case .process: return store.process
        case .filament: return slot < store.filamentSlots.count ? store.filamentSlots[slot] : nil
        }
    }

    private var enabled: Bool {
        !store.isLoading && (kind == .machine || store.printer != nil)
    }

    private var title: String {
        if store.isLoading { return "Loading profiles…" }
        if let c = current { return c.name + ((kind == .process && process.isModified) ? " (modified)" : "") }
        return kind == .machine ? "Select a printer" : "Select a printer first"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Button { showPicker = true } label: {
                    HStack {
                        Text(title)
                            .font(.system(size: 12))
                            .foregroundColor(current == nil ? Theme.inactiveText : Theme.activeText)
                            .lineLimit(1)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10))
                            .foregroundColor(Theme.inactiveText)
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 32)
                    .background(Theme.sidebarContent)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.inputBorder, lineWidth: 1))
                }
                .buttonStyle(.plain)
                .disabled(!enabled)

                Menu {
                    actions
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .font(.system(size: 16))
                        .foregroundColor(Theme.activeText)
                        .frame(width: 32, height: 32)
                }
                .disabled(store.isLoading)
            }
            if kind == .machine {
                Text(store.summary)
                    .font(.system(size: 10))
                    .foregroundColor(Theme.inactiveText)
            }
        }
        .modifier(PresetBarModals(
            kind: kind,
            slot: slot,
            showPicker: $showPicker,
            showName: $showName,
            nameMode: nameMode,
            nameText: $nameText,
            showUnsavedAlert: $showUnsavedAlert,
            showImporter: $showImporter,
            showUpdates: $showUpdates,
            showBundles: $showBundles,
            exportItem: $exportItem,
            onAttemptSelect: { p in attemptSelect(p) },
            onApplyName: { applyName() },
            onImportResult: { result in handleImport(result) },
            onDiscard: {
                process.discardChanges()
                if let p = pendingPreset { executeSelect(p) }
                pendingPreset = nil
            },
            onSaveUnsaved: {
                if let c = current { overwrite(c) }
                if let p = pendingPreset { executeSelect(p) }
                pendingPreset = nil
            },
            onCancelUnsaved: { pendingPreset = nil }
        ))
        // Only the printer bar owns the setup sheet; attaching the same sheet to all
        // three preset bars can cause competing presentations from one shared store flag.
        .sheet(isPresented: Binding(
            get: { kind == .machine && store.showSetup },
            set: { if !$0 { store.showSetup = false } }
        )) {
            SetupWizardSheet(isPresented: $store.showSetup)
        }
    }

    @ViewBuilder private var actions: some View {
        if let c = current {
            if kind == .process && process.isModified && !c.isSystem {
                Button("Save") { overwrite(c) }
            }
            Button(kind == .process ? "Save as…" : "Duplicate…") {
                nameMode = .saveAs
                nameText = c.isSystem ? c.name + " copy" : c.name + " 2"
                showName = true
            }
            if !c.isSystem {
                Button("Rename…") {
                    nameMode = .rename
                    nameText = c.name
                    showName = true
                }
                Button("Delete", role: .destructive) { store.deleteUser(c) }
            }
            if kind == .process && process.isModified {
                Button("Discard changes") { process.discardChanges() }
            }
            Button("Export…") {
                if let u = store.exportFile(for: c) { exportItem = ExportItem(url: u) }
            }
            Button("Export as bundle… (Unverified for desktop)") {
                if let u = PresetBundleIO.exportPresets([c], fileName: c.name, store: store) {
                    exportItem = ExportItem(url: u)
                }
            }
        }
        Button("Import…") { showImporter = true }
        Button("Export printer bundle (.orca_bundle)… (Unverified for desktop)") {
            if let pr = store.printer, let u = PresetBundleIO.exportPrinterBundle([pr], store: store) {
                exportItem = ExportItem(url: u)
            }
        }
        Button("Imported bundles…") { showBundles = true }
        Button("Setup wizard…") { store.showSetup = true }
        Button("Check for profile updates…") { showUpdates = true }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        if url.pathExtension.lowercased() == "json" {
            if let p = store.importPreset(from: url) { attemptSelect(p) }
        } else {
            let imported = PresetBundleIO.importBundle(from: url, into: store)
            if let p = imported.first(where: { $0.kind == kind }) { attemptSelect(p) }
        }
    }

    private func attemptSelect(_ p: Preset) {
        if kind == .process && process.isModified {
            pendingPreset = p
            showUnsavedAlert = true
        } else {
            executeSelect(p)
        }
    }

    private func executeSelect(_ p: Preset) {
        switch kind {
        case .machine: store.selectPrinter(p)
        case .process: store.selectProcess(p)
        case .filament: store.selectFilament(p, slot: slot)
        }
    }

    private func changesFor(_ c: Preset) -> PresetConfig {
        kind == .process ? process.changes(from: store.resolved(c)) : [:]
    }

    private func overwrite(_ c: Preset) {
        do {
            let p = try store.saveUser(kind: kind, name: c.name, base: c, changes: changesFor(c))
            executeSelect(p)
            process.load(store.resolved(p), printer: store.printer)
        } catch { store.message = error.localizedDescription }
    }

    private func applyName() {
        guard let c = current else { return }
        do {
            switch nameMode {
            case .saveAs:
                let p = try store.saveUser(kind: kind, name: nameText, base: c, changes: changesFor(c))
                executeSelect(p)
            case .rename:
                try store.renameUser(c, to: nameText)
            }
        } catch { store.message = error.localizedDescription }
    }
}

private struct PresetBarModals: ViewModifier {
    let kind: PresetKind
    let slot: Int
    @Binding var showPicker: Bool
    @Binding var showName: Bool
    let nameMode: NameMode
    @Binding var nameText: String
    @Binding var showUnsavedAlert: Bool
    @Binding var showImporter: Bool
    @Binding var showUpdates: Bool
    @Binding var showBundles: Bool
    @Binding var exportItem: ExportItem?
    let onAttemptSelect: (Preset) -> Void
    let onApplyName: () -> Void
    let onImportResult: (Result<URL, Error>) -> Void
    let onDiscard: () -> Void
    let onSaveUnsaved: () -> Void
    let onCancelUnsaved: () -> Void

    func body(content: Content) -> some View {
        content
            .sheet(isPresented: $showPicker) {
                PickerHostView(kind: kind, slot: slot, showPicker: $showPicker, onAttemptSelect: onAttemptSelect)
            }
            .alert(nameMode == .rename ? "Rename preset" : "Save preset as", isPresented: $showName) {
                TextField("Name", text: $nameText)
                Button("OK") { onApplyName() }
                Button("Cancel", role: .cancel) {}
            }
            .alert("Unsaved Changes", isPresented: $showUnsavedAlert) {
                Button("Discard") { onDiscard() }
                Button("Save") { onSaveUnsaved() }
                Button("Cancel", role: .cancel) { onCancelUnsaved() }
            } message: {
                Text("You have modified process settings. What would you like to do?")
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json, .data]) { result in
                onImportResult(result)
            }
            .sheet(isPresented: $showUpdates) {
                ProfileUpdateHostView(showUpdates: $showUpdates)
            }
            .sheet(isPresented: $showBundles) {
                LocalBundlesHostView(showBundles: $showBundles)
            }
            .sheet(item: $exportItem) { item in
                ExportHostView(item: item, exportItem: $exportItem)
            }
    }
}

private struct PickerHostView: View {
    let kind: PresetKind
    let slot: Int
    @Binding var showPicker: Bool
    let onAttemptSelect: (Preset) -> Void

    var body: some View {
        PresetPickerSheet(
            kind: kind,
            slot: slot,
            isPresented: $showPicker,
            onSelect: onAttemptSelect
        )
    }
}

private struct PresetPickerSheet: View {
    let kind: PresetKind
    let slot: Int
    @Binding var isPresented: Bool
    let onSelect: (Preset) -> Void
    @EnvironmentObject var store: PresetStore

    private var presets: [Preset] {
        store.presets(for: kind)
    }

    private var navTitle: String {
        switch kind {
        case .machine: return "Select Printer"
        case .process: return "Select Process"
        case .filament: return "Select Filament (Slot \(slot + 1))"
        }
    }

    var body: some View {
        NavigationStack {
            List(presets) { preset in
                Button(preset.name) {
                    onSelect(preset)
                    isPresented = false
                }
            }
            .navigationTitle(navTitle)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { isPresented = false }
                }
            }
        }
    }
}

private struct ProfileUpdateHostView: View {
    @Binding var showUpdates: Bool

    var body: some View {
        ProfileUpdateSheet()
    }
}

private struct LocalBundlesHostView: View {
    @Binding var showBundles: Bool

    var body: some View {
        LocalBundlesSheet()
    }
}

private struct ExportHostView: View {
    let item: ExportItem
    @Binding var exportItem: ExportItem?

    var body: some View {
        VStack(spacing: 16) {
            Text("Export preset").font(.headline)
            Text(item.url.lastPathComponent).font(.footnote).foregroundColor(.secondary)
            ShareLink(item: item.url) { Label("Share or save file", systemImage: "square.and.arrow.up") }
            Button("Close") { exportItem = nil }
        }
        .padding(24)
    }
}

struct ProfileImage: View {
    let vendor: String
    let model: String

    var body: some View {
        if let img = load() {
            Image(uiImage: img).resizable().scaledToFit()
        } else {
            Image(systemName: "printer").foregroundColor(Theme.inactiveText)
        }
    }

    private func load() -> UIImage? {
        guard let url = ProfileLocation.find(["Profiles/\(vendor)/model/\(model).png"]) else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}
