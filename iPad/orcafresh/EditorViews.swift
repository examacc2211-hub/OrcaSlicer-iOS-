import SwiftUI

// Stage 7 printer and filament editors. The schema and model are generated/ported
// from OrcaSlicer's TabPrinter / TabFilament definitions.
struct PresetEditorSheet: View {
    let kind: PresetKind
    let base: Preset
    @Binding var isPresented: Bool
    @EnvironmentObject private var store: PresetStore
    @EnvironmentObject private var process: ProcessSettings
    @StateObject private var model: PresetEditorModel
    @State private var selectedPage = 0
    @State private var showDiscardConfirmation = false
    @State private var showSaveAs = false
    @State private var saveAsName = ""
    @State private var errorMessage: String?

    init(kind: PresetKind, base: Preset, isPresented: Binding<Bool>, store: PresetStore, slot: Int = 0) {
        self.kind = kind
        self.base = base
        self._isPresented = isPresented
        self._model = StateObject(wrappedValue: PresetEditorModel(store: store, base: base, slot: slot))
    }

    private var pages: [EditorPage] {
        kind == .machine ? PrinterSchema.pages : FilamentSchema.pages
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                header
                Divider()
                if kind == .machine, (model.getList("nozzle_diameter").count > 1) {
                    extruderPicker
                }
                pagePicker
                Divider()
                if pages.indices.contains(selectedPage) {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 14) {
                            ForEach(Array(pages[selectedPage].groups.enumerated()), id: \.offset) { _, group in
                                EditorGroupView(group: group, model: model)
                            }
                        }
                        .padding()
                    }
                } else {
                    ContentUnavailableView("No editor pages", systemImage: "slider.horizontal.3")
                }
            }
            .background(Theme.sidebarContent)
            .navigationTitle("Edit \(kind.title) Preset")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { requestClose() }
                }
                ToolbarItemGroup(placement: .confirmationAction) {
                    if !base.isSystem {
                        Button("Save") { save(overwrite: true) }
                            .disabled(!model.isDirty)
                    }
                    Button("Save as…") {
                        saveAsName = base.name + " copy"
                        showSaveAs = true
                    }
                }
            }
            .alert("Discard unsaved changes?", isPresented: $showDiscardConfirmation) {
                Button("Keep Editing", role: .cancel) {}
                Button("Discard", role: .destructive) { isPresented = false }
            } message: {
                Text("Your changes to this preset have not been saved.")
            }
            .alert("Save Preset As", isPresented: $showSaveAs) {
                TextField("Preset name", text: $saveAsName)
                Button("Cancel", role: .cancel) {}
                Button("Save") { save(overwrite: false, name: saveAsName) }
            } message: {
                Text("Create a user preset based on this \(kind.title.lowercased()) preset.")
            }
            .alert("Could not save preset", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) { errorMessage = nil }
            } message: {
                Text(errorMessage ?? "")
            }
            .onAppear { model.mode = process.mode }
            .onChange(of: model.mode) { process.mode = model.mode }
            .onChange(of: process.mode) { model.mode = process.mode }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(base.name).font(.headline).lineLimit(1)
                if model.isDirty {
                    Text("Modified").font(.caption).foregroundStyle(.orange)
                }
            }
            Spacer()
            Picker("Mode", selection: $model.mode) {
                Text("Simple").tag(0)
                Text("Advanced").tag(1)
                Text("Expert").tag(2)
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 300)
        }
        .padding()
        .background(Theme.sidebarTitle)
    }

    private var extruderPicker: some View {
        HStack {
            Text("Extruder").font(.subheadline)
            Spacer()
            Picker("Extruder", selection: $model.extruder) {
                ForEach(0..<model.getList("nozzle_diameter").count, id: \.self) { i in
                    Text("\(i + 1)").tag(i)
                }
            }
            .pickerStyle(.segmented)
            .frame(maxWidth: 240)
        }
        .padding(.horizontal)
        .padding(.vertical, 8)
    }

    private var pagePicker: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(Array(pages.enumerated()), id: \.offset) { index, page in
                    Button {
                        selectedPage = index
                    } label: {
                        Text(page.title)
                            .font(.system(size: 12, weight: selectedPage == index ? .semibold : .regular))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(selectedPage == index ? Theme.accent.opacity(0.18) : Color.clear)
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.activeText)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
    }

    private func requestClose() {
        if model.isDirty { showDiscardConfirmation = true }
        else { isPresented = false }
    }

    private func save(overwrite: Bool, name: String? = nil) {
        do {
            _ = try model.save(as: overwrite ? nil : name)
            isPresented = false
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

private struct EditorGroupView: View {
    let group: EditorGroup
    @ObservedObject var model: PresetEditorModel

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(group.items.enumerated()), id: \.offset) { _, item in
                    switch item {
                    case .option(let option):
                        EditorOptionRow(option: option, model: model)
                    case .line(let label, let tooltip, let options):
                        VStack(alignment: .leading, spacing: 6) {
                            Text(label).font(.subheadline)
                            HStack(spacing: 8) {
                                ForEach(options, id: \.key) { option in
                                    EditorOptionRow(option: option, model: model, compact: true)
                                }
                            }
                            if !tooltip.isEmpty { Text(tooltip).font(.caption).foregroundStyle(.secondary) }
                        }
                    case .widget(let key):
                        EditorSpecialWidget(key: key, model: model)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            Text(group.title).font(.subheadline.weight(.semibold))
        }
    }
}

private struct EditorOptionRow: View {
    let option: EditorOption
    @ObservedObject var model: PresetEditorModel
    var compact = false

    private var def: OptionDef? { OptionDefs.all[option.key] }
    private var rule: RuleResult { model.rules[option.key] ?? RuleResult() }
    private var isOverrideEnabled: Bool { model.get(option.key) != "nil" }

    var body: some View {
        if let def, def.mode <= model.mode, rule.visible {
            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .center, spacing: 8) {
                    if option.override {
                        Toggle(isOn: Binding(
                            get: { isOverrideEnabled },
                            set: { model.set(option.key, $0 ? model.printerValue(forOverride: option.key) : "nil") }
                        )) {
                            Text(option.label ?? def.label ?? option.key)
                                .font(.system(size: 12))
                        }
                        .toggleStyle(.switch)
                        .disabled(!rule.enabled)
                        control(def)
                            .disabled(!rule.enabled || !isOverrideEnabled)
                    } else {
                        Text(option.label ?? def.label ?? option.key)
                            .font(.system(size: 12))
                            .frame(minWidth: compact ? 72 : 145, alignment: .leading)
                        control(def)
                            .disabled(!rule.enabled)
                    }
                    if model.isModified(option.key) {
                        Button("Reset") { model.resetToSaved(option.key) }
                            .font(.caption)
                    }
                    if model.differsFromSystem(option.key) == true {
                        Button("System") { model.resetToSystem(option.key) }
                            .font(.caption)
                    }
                    if let tip = def.tooltip, !tip.isEmpty {
                        Image(systemName: "info.circle")
                            .foregroundStyle(.secondary)
                            .help(tip + (rule.reason.map { "\n" + $0 } ?? ""))
                    } else if let reason = rule.reason {
                        Image(systemName: "info.circle").foregroundStyle(.secondary).help(reason)
                    }
                }
                if option.fullWidth || option.isCode {
                    multilineControl(def)
                }
                if let reason = rule.reason, !rule.enabled {
                    Text(reason).font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 3)
        }
    }

    @ViewBuilder private func control(_ def: OptionDef) -> some View {
        if option.isCode || option.fullWidth {
            EmptyView()
        } else if def.kind == .bool {
            Toggle("", isOn: Binding(
                get: { ["1", "true"].contains(model.get(option.key)) },
                set: { model.set(option.key, $0 ? "1" : "0") }
            )).labelsHidden()
        } else if !def.values.isEmpty {
            Picker(option.key, selection: Binding(get: { model.get(option.key) }, set: { model.set(option.key, $0) })) {
                ForEach(Array(def.values.enumerated()), id: \.offset) { i, value in
                    Text(i < def.labels.count ? def.labels[i] : value).tag(value)
                }
            }
            .pickerStyle(.menu)
        } else {
            TextField("", text: Binding(get: { model.get(option.key) }, set: { model.set(option.key, $0) }))
                .textFieldStyle(.roundedBorder)
                .keyboardType(def.kind == .int || def.kind == .float || def.kind == .percent || def.kind == .floatOrPercent ? .decimalPad : .default)
                .onSubmit { model.commit(def) }
                .frame(maxWidth: 180)
        }
    }

    @ViewBuilder private func multilineControl(_ def: OptionDef) -> some View {
        TextEditor(text: Binding(get: { model.get(option.key) }, set: { model.set(option.key, $0) }))
            .frame(minHeight: CGFloat(max(3, option.height == 0 ? 5 : option.height) * 18))
            .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.inputBorder, lineWidth: 1))
            .disabled(!rule.enabled)
    }
}

private struct EditorSpecialWidget: View {
    let key: String
    @ObservedObject var model: PresetEditorModel

    var body: some View {
        switch key {
        case "filament_ramming_parameters":
            VStack(alignment: .leading, spacing: 5) {
                Text("Filament ramming parameters").font(.caption)
                TextEditor(text: Binding(
                    get: { model.get(key) },
                    set: { model.set(key, $0) }
                ))
                .frame(minHeight: 120)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.inputBorder, lineWidth: 1))
                Text("Raw parameter editor. OrcaSlicer's desktop graph editor is not implemented here.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        case "compatible_printers":
            VStack(alignment: .leading, spacing: 6) {
                Text("Compatible printers").font(.caption)
                TextField("Printer preset names (one per line; empty = all)", text: Binding(
                    get: { model.getList(key).joined(separator: "\n") },
                    set: { model.setList(key, $0.split(whereSeparator: \.isNewline).map(String.init)) }
                ), axis: .vertical)
                .lineLimit(2...6)
                .textFieldStyle(.roundedBorder)
                Text("Enter exact printer preset names. An empty list means compatible with all printers.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        case "printable_area":
            VStack(alignment: .leading, spacing: 5) {
                Text("Printable area coordinates").font(.caption)
                TextEditor(text: Binding(
                    get: { model.getList(key).joined(separator: "\n") },
                    set: { model.setList(key, $0.split(whereSeparator: \.isNewline).map(String.init)) }
                ))
                .frame(minHeight: 110)
                .overlay(RoundedRectangle(cornerRadius: 5).stroke(Theme.inputBorder, lineWidth: 1))
                Text("Coordinate editor only; the interactive bed-shape drawing tool is not implemented yet.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        default:
            Text("\(key) — this Orca desktop widget is not yet available in the iPad editor.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .padding(.vertical, 6)
        }
    }
}
