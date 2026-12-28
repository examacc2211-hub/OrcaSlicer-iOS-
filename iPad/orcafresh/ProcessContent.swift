import SwiftUI
import Combine

enum ProcessScope { case global, objects }

struct ProcessContent: View {
    @State private var scope: ProcessScope = .global
    @State private var pageIndex = 0
    @EnvironmentObject var settings: ProcessSettings
    @EnvironmentObject var store: PresetStore

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                HStack(spacing: 0) {
                    scopeButton("Global", .global)
                    scopeButton("Objects", .objects)
                }
                .frame(maxWidth: 150)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.inputBorder, lineWidth: 1))

                Spacer(minLength: 0)
                ModeSwitch()
            }
            .padding(12)

            if scope == .global {
                PresetBar(kind: .process)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
                ExtruderSelector()
                PageTabs(selected: $pageIndex)
                PageOptions(page: ProcessSchema.pages[pageIndex])
            } else {
                Text("Objects: not implemented (no object list yet)")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.inactiveText)
                    .padding(12)
            }
        }
        .onChange(of: settings.values) {
            settings.updateRules(store: store)
            applyRules()
        }
        .onChange(of: store.printer) {
            settings.updateRules(store: store)
        }
    }

    private func applyRules() {
        guard settings.isModified else { return }
        let r = OptionDependencies.rules(settings: settings, store: store)
        settings.apply(adjustments: r.adjustments)
    }

    private func scopeButton(_ title: String, _ value: ProcessScope) -> some View {
        Button {
            scope = value
        } label: {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(scope == value ? Theme.tabText : Theme.tabCtrlDimmed)
                .frame(maxWidth: .infinity, minHeight: 28)
                .background(scope == value ? Theme.accent : Theme.sidebarContent)
        }
        .buttonStyle(.plain)
    }
}

struct ModeSwitch: View {
    @EnvironmentObject var settings: ProcessSettings
    private let symbols = ["circle", "circle.lefthalf.filled", "circle.fill"]
    private let names = ["Simple settings", "Advanced settings", "Expert settings"]

    var body: some View {
        HStack(spacing: 0) {
            ForEach(0..<3, id: \.self) { i in
                Button {
                    settings.mode = i
                } label: {
                    Image(systemName: symbols[i])
                        .font(.system(size: 13))
                        .foregroundColor(settings.mode == i ? Theme.tabText : Theme.tabCtrlDimmed)
                        .frame(width: 32, height: 28)
                        .background(settings.mode == i ? Theme.accent : Theme.sidebarContent)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(names[i])
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 4))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.inputBorder, lineWidth: 1))
    }
}

struct PageTabs: View {
    @Binding var selected: Int

    var body: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 0) {
                    ForEach(Array(ProcessSchema.pages.enumerated()), id: \.offset) { i, page in
                        Button {
                            selected = i
                        } label: {
                            Text(page.title)
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundColor(selected == i ? Theme.tabCtrlText : Theme.tabCtrlDimmed)
                                .padding(.horizontal, 12)
                                .frame(height: 32)
                                .overlay(alignment: .bottom) {
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill(selected == i ? Theme.accent : Color.clear)
                                        .frame(height: 3)
                                }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Rectangle().fill(Theme.separator).frame(height: 1)
        }
    }
}

struct PageOptions: View {
    let page: ProcessPage
    @EnvironmentObject var settings: ProcessSettings
    @EnvironmentObject var store: PresetStore

    var body: some View {
        let rules = settings.rules
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(page.groups.enumerated()), id: \.offset) { _, group in
                let defs = group.options.compactMap { OptionDefs.all[$0] }
                    .filter { settings.isVisible($0) }
                if !defs.isEmpty {
                    if !group.title.isEmpty {
                        Text(group.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(Theme.activeText)
                            .padding(.horizontal, 12)
                            .padding(.top, 10)
                            .padding(.bottom, 4)
                        Rectangle().fill(Theme.separator).frame(height: 1)
                    }
                    ForEach(defs, id: \.key) { def in
                        OptionRow(def: def,
                                  disabled: !settings.isEnabled(def),
                                  labelOverride: rules.labels[def.key],
                                  allowed: rules.enumValues[def.key])
                    }
                }
            }
        }
    }
}

struct OptionRow: View {
    let def: OptionDef
    var disabled = false
    var labelOverride: String? = nil
    var allowed: [String]? = nil
    @EnvironmentObject var settings: ProcessSettings
    @EnvironmentObject var store: PresetStore
    @State private var showTip = false

    private var selectorOn: Bool { store.printerExtruderCount >= 2 }

    private var idx: Int {
        let t = settings.tail[def.key] ?? []
        return (selectorOn && settings.extruder > 0 && settings.extruder <= t.count) ? settings.extruder : 0
    }

    private var text: Binding<String> {
        Binding(get: {
            if idx == 0 { return settings.values[def.key] ?? "" }
            let t = settings.tail[def.key] ?? []
            return idx - 1 < t.count ? t[idx - 1] : ""
        }, set: { v in
            if idx == 0 { settings.values[def.key] = v; return }
            var t = settings.tail[def.key] ?? []
            if idx - 1 < t.count { t[idx - 1] = v; settings.tail[def.key] = t }
        })
    }

    private var flag: Binding<Bool> {
        Binding(get: { text.wrappedValue == "true" },
                set: { text.wrappedValue = $0 ? "true" : "false" })
    }

    private func tailText(_ i: Int) -> Binding<String> {
        Binding(get: {
            let a = settings.tail[def.key] ?? []
            return i < a.count ? a[i] : ""
        }, set: { v in
            var a = settings.tail[def.key] ?? []
            if i < a.count { a[i] = v; settings.tail[def.key] = a }
        })
    }

    private func tailFlag(_ i: Int) -> Binding<Bool> {
        Binding(get: {
            let a = settings.tail[def.key] ?? []
            return i < a.count && a[i] == "true"
        }, set: { v in
            var a = settings.tail[def.key] ?? []
            if i < a.count { a[i] = v ? "true" : "false"; settings.tail[def.key] = a }
        })
    }

    private func choices(current: String) -> [(offset: Int, element: String)] {
        Array(def.values.enumerated()).filter { allowed == nil || allowed!.contains($0.element) || $0.element == current }
    }

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 8) {
                Text(labelOverride ?? def.label ?? def.key)
                    .font(.system(size: 12))
                    .foregroundColor(Theme.activeText)
                    .lineLimit(2)

                if let tip = OptionTooltips.all[def.key] {
                    Button { showTip = true } label: {
                        Image(systemName: "info.circle")
                            .font(.system(size: 12))
                            .foregroundColor(Theme.inactiveText)
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: $showTip) {
                        Text(tip)
                            .font(.system(size: 13))
                            .padding()
                            .frame(maxWidth: 320)
                    }
                }
                Button {
                    settings.resetToDefault(def)
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 10))
                        .foregroundColor(Theme.inactiveText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Reset to default")

                Spacer(minLength: 8)
                control
                if !def.side.isEmpty && def.kind != .bool && def.kind != .enumeration {
                    Text(def.side)
                        .font(.system(size: 10))
                        .foregroundColor(Theme.inactiveText)
                        .frame(minWidth: 26, alignment: .leading)
                }
            }
            let extra = settings.tail[def.key] ?? []
            if !extra.isEmpty && !selectorOn {
                HStack(spacing: 6) {
                    Spacer(minLength: 0)
                    ForEach(extra.indices, id: \.self) { i in
                        extraControl(i)
                    }
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 4)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
    }

    @ViewBuilder private var control: some View {
        switch def.kind {
        case .bool:
            Toggle("", isOn: flag)
                .labelsHidden()
                .tint(Theme.accent)
        case .enumeration:
            Picker("", selection: text) {
                ForEach(choices(current: text.wrappedValue), id: \.offset) { item in
                    Text(item.offset < def.labels.count ? def.labels[item.offset] : item.element).tag(item.element)
                }
            }
            .pickerStyle(.menu)
            .tint(Theme.activeText)
        case .other:
            Text("—")
                .font(.system(size: 12))
                .foregroundColor(Theme.tabCtrlDimmed)
        default:
            TextField("", text: text)
                .font(.system(size: 12))
                .foregroundColor(Theme.activeText)
                .multilineTextAlignment(.trailing)
                .keyboardType(def.kind == .string ? .default : .numbersAndPunctuation)
                .submitLabel(.done)
                .onSubmit { if idx == 0 { settings.commit(def) } else { settings.commitTail(def, idx - 1) } }
                .padding(.horizontal, 8)
                .frame(width: 90, height: 28)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.inputBorder, lineWidth: 1))
        }
    }

    @ViewBuilder private func extraControl(_ i: Int) -> some View {
        switch def.kind {
        case .bool:
            Toggle("", isOn: tailFlag(i))
                .labelsHidden()
                .tint(Theme.accent)
        case .enumeration:
            Picker("", selection: tailText(i)) {
                ForEach(Array(def.values.enumerated()), id: \.offset) { k, v in
                    Text(k < def.labels.count ? def.labels[k] : v).tag(v)
                }
            }
            .pickerStyle(.menu)
            .tint(Theme.activeText)
        case .other:
            EmptyView()
        default:
            TextField("", text: tailText(i))
                .font(.system(size: 12))
                .foregroundColor(Theme.activeText)
                .multilineTextAlignment(.trailing)
                .keyboardType(def.kind == .string ? .default : .numbersAndPunctuation)
                .submitLabel(.done)
                .onSubmit { settings.commitTail(def, i) }
                .padding(.horizontal, 8)
                .frame(width: 70, height: 28)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.inputBorder, lineWidth: 1))
        }
    }
}

struct ExtruderSelector: View {
    @EnvironmentObject var settings: ProcessSettings
    @EnvironmentObject var store: PresetStore

    var body: some View {
        if store.printerExtruderCount >= 2 {
            HStack(spacing: 0) {
                ForEach(0..<store.printerExtruderCount, id: \.self) { i in
                    Button {
                        settings.extruder = i
                    } label: {
                        Text("Extruder \(i + 1)")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundColor(settings.extruder == i ? Theme.tabText : Theme.tabCtrlDimmed)
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .background(settings.extruder == i ? Theme.accent : Theme.sidebarContent)
                    }
                    .buttonStyle(.plain)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 4))
            .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.inputBorder, lineWidth: 1))
            .padding(.horizontal, 12)
            .padding(.bottom, 8)
        }
    }
}
