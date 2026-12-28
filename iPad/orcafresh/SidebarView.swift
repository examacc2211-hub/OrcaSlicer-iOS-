import SwiftUI
import Combine

struct SidebarView: View {
    @State private var printerOpen = true
    @State private var filamentOpen = true
    @State private var processOpen = true
    @State private var showPrinterEditor = false
    @State private var editFilamentSlot: Int? = nil
    let tab: MainTab
    @ObservedObject var viewport: NativeViewportModel
    @EnvironmentObject var process: ProcessSettings
    @EnvironmentObject var store: PresetStore

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                if tab == .prepare {
                    PlaterObjectList(viewport: viewport)
                }
                SidebarSection(title: "Printer", icon: .printer, isOpen: $printerOpen,
                               trailing: { EmptyView() }) {
                    HStack(spacing: 8) {
                        PresetBar(kind: .machine)
                        SidebarIconButton(icon: .edit, label: "Click to edit preset", enabled: store.printer != nil) {
                            showPrinterEditor = true
                        }
                    }
                    .padding(12)
                }
                .sheet(isPresented: $showPrinterEditor) {
                    if let pr = store.printer {
                        PresetEditorSheet(kind: .machine, base: pr, isPresented: $showPrinterEditor, store: store)
                    }
                }

                SidebarSection(title: "Filament", icon: .filament, isOpen: $filamentOpen,
                               trailing: {
                    HStack(spacing: 0) {
                        SidebarIconButton(icon: .filamentAdd, label: "Add one filament", enabled: true) {
                            store.addFilamentSlot()
                        }
                        SidebarIconButton(icon: .filamentDelete, label: "Remove last filament",
                                          enabled: store.filamentSlots.count > 1) {
                            store.removeLastFilamentSlot()
                        }
                        SidebarIconButton(icon: .filamentSync, label: "Synchronize filament list from AMS",
                                          enabled: false) {}
                        SidebarIconButton(icon: .filamentSettings, label: "Set filaments to use",
                                          enabled: false) {}
                    }
                }) {
                    VStack(spacing: 8) {
                        ForEach(Array(store.filamentSlots.enumerated()), id: \.offset) { i, slotPreset in
                            HStack(spacing: 8) {
                                Text("\(i + 1)")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundColor(Theme.inactiveText)
                                    .frame(width: 24, height: 24)
                                    .background(Theme.sidebarTitle)
                                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.line, lineWidth: 1))
                                PresetBar(kind: .filament, slot: i)
                                SidebarIconButton(icon: .edit, label: "Edit filament", enabled: slotPreset != nil) {
                                    editFilamentSlot = i
                                }
                            }
                        }
                    }
                    .padding(12)
                }
                .sheet(item: Binding(
                    get: { editFilamentSlot.map { IdentifiableInt(id: $0) } },
                    set: { editFilamentSlot = $0?.id }
                )) { item in
                    if item.id < store.filamentSlots.count, let fil = store.filamentSlots[item.id] {
                        PresetEditorSheet(kind: .filament, base: fil, isPresented: Binding(get: { editFilamentSlot != nil }, set: { if !$0 { editFilamentSlot = nil } }), store: store, slot: item.id)
                    }
                }

                SidebarSection(title: "Process", icon: .process, isOpen: $processOpen,
                               trailing: {
                    HStack(spacing: 0) {
                        SidebarIconButton(icon: .compare, label: "Compare presets", enabled: false) {}
                        SidebarIconButton(icon: .table, label: "View all object's settings", enabled: false) {}
                        SidebarIconButton(icon: .advanced, label: "Cycle settings visibility", enabled: true) {
                            process.cycleMode()
                        }
                    }
                }) {
                    ProcessContent()
                }
            }
        }
        .background(Theme.sidebarContent)
    }
}

struct IdentifiableInt: Identifiable {
    let id: Int
}

struct SidebarSection<Trailing: View, Content: View>: View {
    let title: String
    let icon: OrcaIcon
    @Binding var isOpen: Bool
    let trailing: Trailing
    let content: Content

    init(title: String, icon: OrcaIcon, isOpen: Binding<Bool>,
         @ViewBuilder trailing: () -> Trailing,
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.icon = icon
        self._isOpen = isOpen
        self.trailing = trailing()
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Button { toggle() } label: {
                    HStack(spacing: 8) {
                        OrcaIconView(icon: icon, size: 16)
                        Text(title)
                            .font(.system(size: 14, weight: .semibold))
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)

                trailing

                Button { toggle() } label: {
                    Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12))
                        .frame(width: 32, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            .foregroundColor(isOpen ? Theme.activeText : Theme.inactiveText)
            .padding(.leading, 12)
            .frame(height: 44)
            .background(Theme.sidebarTitle)

            if isOpen {
                content
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.sidebarContent)
            }

            Rectangle().fill(Theme.line).frame(height: 1)
        }
    }

    private func toggle() {
        withAnimation(.easeInOut(duration: 0.15)) { isOpen.toggle() }
    }
}

struct SidebarIconButton: View {
    let icon: OrcaIcon
    let label: String
    let enabled: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            OrcaIconView(icon: icon, size: 16)
                .frame(width: 32, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(label)
    }
}

struct PresetField: View {
    let text: String

    var body: some View {
        HStack {
            Text(text)
                .font(.system(size: 12))
                .foregroundColor(Theme.inactiveText)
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
        .opacity(0.7)
    }
}


/// The object tree belongs in the Plater sidebar, not as a floating overlay on the build plate.
private struct PlaterObjectList: View {
    @ObservedObject var viewport: NativeViewportModel

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Objects")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(Theme.activeText)
                Spacer()
                Text("\(viewport.objects.count)")
                    .font(.system(size: 11))
                    .monospacedDigit()
                    .foregroundColor(Theme.inactiveText)
            }
            .padding(.bottom, 3)

            if viewport.objects.isEmpty {
                Text("No objects")
                    .font(.system(size: 12))
                    .foregroundColor(Theme.inactiveText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
            } else {
                ForEach(viewport.objects) { object in
                    HStack(spacing: 5) {
                        Button {
                            viewport.selectObject(object.id)
                        } label: {
                            HStack(spacing: 7) {
                                Image(systemName: viewport.selectedObjectID == object.id ? "cube.fill" : "cube")
                                Text(object.name)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .font(.system(size: 12, weight: viewport.selectedObjectID == object.id ? .semibold : .regular))
                            .foregroundColor(viewport.selectedObjectID == object.id ? Theme.activeText : Theme.inactiveText)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 7)
                            .background(viewport.selectedObjectID == object.id ? Theme.accent.opacity(0.18) : Theme.canvas.opacity(0.55))
                            .cornerRadius(4)
                        }
                        .buttonStyle(.plain)

                        Button(role: .destructive) {
                            viewport.removeObject(object.id)
                        } label: {
                            Image(systemName: "trash")
                                .font(.system(size: 11))
                                .foregroundColor(Theme.inactiveText)
                                .frame(width: 28, height: 28)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(object.name)")
                    }
                }
            }
        }
        .padding(12)
        .background(Theme.sidebarTitle)
        Rectangle().fill(Theme.line).frame(height: 1)
    }
}
