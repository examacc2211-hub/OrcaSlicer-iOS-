import SwiftUI
import Combine
// Setup wizard pages (ConfigWizard.cpp): Welcome, Printers, Filaments, Custom Printer and, when a
// custom printer is wanted, Firmware Type, Bed Shape and Size, Filament and Nozzle Diameters.
// The wizard's Temperatures page is not applied by the desktop wizard either (its apply call is
// commented out). NOT PORTED: circular/custom bed shapes and custom bed texture/model; the desktop
// integration option (not applicable on iPad).
struct SetupWizardSheet: View {
    @Binding var isPresented: Bool
    @EnvironmentObject var store: PresetStore

    private enum Page { case welcome, printers, filaments, custom, firmware, bed, diameters }

    static let flavors: [(String, String)] = [
        ("marlin", "Marlin (legacy)"),
        ("klipper", "Klipper"),
        ("reprapfirmware", "RepRapFirmware"),
        ("repetier", "Repetier"),
        ("marlin2", "Marlin 2"),
        ("reprap", "RepRap/Sprinter"),
        ("teacup", "Teacup"),
        ("makerware", "MakerWare (MakerBot)"),
        ("sailfish", "Sailfish (MakerBot)"),
        ("mach3", "Mach3/LinuxCNC"),
        ("machinekit", "Machinekit"),
        ("smoothie", "Smoothie"),
        ("no-extrusion", "No extrusion")
    ]

    @State private var page: Page = .welcome
    @State private var variants: Set<String> = []
    @State private var filaments: Set<String> = []
    @State private var available: [Preset] = []
    @State private var search = ""
    @State private var removeUser = false
    @State private var customWanted = false
    @State private var customName = "My Settings"
    @State private var flavor = "marlin"
    @State private var bedWidth = "200"
    @State private var bedDepth = "200"
    @State private var originX = "0"
    @State private var originY = "0"
    @State private var nozzle = "0.4"
    @State private var filamentDiameter = "1.75"
    @State private var error: String?

    private var order: [Page] {
        customWanted ? [.welcome, .printers, .filaments, .custom, .firmware, .bed, .diameters]
                     : [.welcome, .printers, .filaments, .custom]
    }

    private var title: String {
        switch page {
        case .welcome: return "Welcome"
        case .printers: return "Select printers"
        case .filaments: return "Select filaments"
        case .custom: return "Custom Printer"
        case .firmware: return "Firmware Type"
        case .bed: return "Bed Shape and Size"
        case .diameters: return "Filament and Nozzle Diameters"
        }
    }

    var body: some View {
        NavigationStack {
            Group {
                switch page {
                case .welcome: welcomePage
                case .printers: printerStep
                case .filaments: filamentStep
                case .custom: customPage
                case .firmware: firmwarePage
                case .bed: bedPage
                case .diameters: diametersPage
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if page == .welcome {
                        Button("Cancel") { isPresented = false }
                    } else {
                        Button("Back") { move(-1) }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    if page == order.last {
                        Button("Finish") { finish() }
                    } else {
                        Button("Next") { move(1) }
                    }
                }
            }
        }
        .onAppear {
            variants = store.installedVariants
            filaments = store.installedFilaments
        }
        .alert("Setup", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error ?? "")
        }
    }

    private func move(_ d: Int) {
        guard let i = order.firstIndex(of: page) else { return }
        let n = i + d
        guard n >= 0 && n < order.count else { return }
        if order[n] == .filaments { goToFilaments() }
        page = order[n]
    }

    private var welcomePage: some View {
        Form {
            Section {
                Text("This assistant selects the printers and filaments you use, and can define a custom printer.")
                    .font(.callout)
            }
            Section {
                Toggle("Remove user profiles (a snapshot will be taken beforehand)", isOn: $removeUser)
            }
        }
    }

    private var customPage: some View {
        Form {
            Section {
                Toggle("Define a custom printer profile", isOn: $customWanted)
                if customWanted {
                    TextField("Custom profile name", text: $customName)
                }
            } footer: {
                Text("The custom printer is created as a printer, filament and process preset with this name.")
            }
        }
    }

    private var firmwarePage: some View {
        Form {
            Section {
                Picker("Firmware", selection: $flavor) {
                    ForEach(Array(SetupWizardSheet.flavors.enumerated()), id: \.offset) { _, f in
                        Text(f.1).tag(f.0)
                    }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                Text("Choose the type of firmware used by your printer.")
            }
        }
    }

    private var bedPage: some View {
        Form {
            Section("Size (mm)") {
                TextField("Width (X)", text: $bedWidth).keyboardType(.decimalPad)
                TextField("Depth (Y)", text: $bedDepth).keyboardType(.decimalPad)
            }
            Section("Origin (mm)") {
                TextField("X", text: $originX).keyboardType(.numbersAndPunctuation)
                TextField("Y", text: $originY).keyboardType(.numbersAndPunctuation)
            }
        }
    }

    private var diametersPage: some View {
        Form {
            Section("Enter the diameter of your printer's hot end nozzle.") {
                TextField("Nozzle Diameter (mm)", text: $nozzle).keyboardType(.decimalPad)
            }
            Section("Enter the diameter of your filament.") {
                TextField("Filament Diameter (mm)", text: $filamentDiameter).keyboardType(.decimalPad)
            }
        }
    }

    private func vendors(_ ms: [ModelInfo]) -> [(String, [ModelInfo])] {
        Dictionary(grouping: ms, by: { $0.vendor }).map { ($0.key, $0.value) }.sorted { $0.0 < $1.0 }
    }

    private var printerStep: some View {
        List {
            if store.isLoading {
                Section {
                    HStack(spacing: 10) {
                        ProgressView()
                        Text("Loading official printer profiles…")
                            .font(.callout)
                    }
                }
            } else if store.models.isEmpty {
                Section("Printer profiles unavailable") {
                    Text(store.summary)
                        .font(.callout)
                    Text("The bundled vendor profile packs could not be loaded. You can retry without changing your saved presets.")
                        .font(.footnote)
                        .foregroundColor(.secondary)
                    Button {
                        store.reloadSystem()
                    } label: {
                        Label("Retry loading profiles", systemImage: "arrow.clockwise")
                    }
                }
            } else {
                let q = search.lowercased()
                let ms = store.models.filter { q.isEmpty || $0.name.lowercased().contains(q) || $0.vendor.lowercased().contains(q) }
                if ms.isEmpty {
                    ContentUnavailableView.search(text: search)
                }
                ForEach(vendors(ms), id: \.0) { v in
                Section(v.0) {
                    ForEach(v.1) { m in
                        DisclosureGroup {
                            let presets = store.allMachinePresets(for: m)
                            if presets.isEmpty {
                                Text("No selectable printer variants were found for this model.")
                                    .font(.footnote)
                                    .foregroundColor(.secondary)
                            } else {
                                ForEach(presets) { p in
                                    let key = store.variantKey(m, p)
                                    Toggle(p.name, isOn: Binding(
                                        get: { variants.contains(key) },
                                        set: { on in
                                            if on { variants.insert(key) } else { variants.remove(key) }
                                        }))
                                }
                            }
                        } label: {
                            HStack(spacing: 10) {
                                ProfileImage(vendor: m.vendor, model: m.name).frame(width: 32, height: 32)
                                Text(m.name)
                                Spacer()
                                if variants.contains(where: { $0.hasPrefix("\(m.vendor)|\(m.name)|") }) {
                                    Image(systemName: "checkmark.circle.fill").foregroundColor(Theme.accent)
                                }
                            }
                        }
                    }
                }
                }
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
    }

    private var filamentStep: some View {
        List {
            let q = search.lowercased()
            let items = available.filter { q.isEmpty || $0.name.lowercased().contains(q) }
            let groups = Dictionary(grouping: items, by: { store.value($0, "filament_type")?.scalar ?? "" })
            ForEach(groups.keys.sorted(), id: \.self) { t in
                Section(t.isEmpty ? "Other" : t) {
                    ForEach(groups[t] ?? []) { p in
                        Toggle(p.name, isOn: Binding(
                            get: { filaments.contains(p.name) },
                            set: { on in
                                if on { filaments.insert(p.name) } else { filaments.remove(p.name) }
                            }))
                    }
                }
            }
        }
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always))
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 24) {
                Button("Select all shown") {
                    let q = search.lowercased()
                    filaments.formUnion(available.filter { q.isEmpty || $0.name.lowercased().contains(q) }.map { $0.name })
                }
                Button("Select none shown") {
                    let q = search.lowercased()
                    filaments.subtract(available.filter { q.isEmpty || $0.name.lowercased().contains(q) }.map { $0.name })
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
    }

    private func goToFilaments() {
        available = store.wizardFilaments(forVariants: variants)
        filaments.formIntersection(Set(available.map { $0.name }))
        if filaments.isEmpty { filaments = store.defaultMaterials(forVariants: variants) }
        search = ""
    }

    private func finish() {
        // Validate every choice before changing installed profiles or removing user data.
        guard !variants.isEmpty || customWanted else {
            error = "Select at least one printer, or enable the custom printer option."
            return
        }

        var custom: (Double, Double, Double, Double, Double, Double)? = nil
        if customWanted {
            let cleanName = customName.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanName.isEmpty else {
                error = "Enter a name for your custom printer."
                return
            }
            guard !PresetKind.allCases.contains(where: { store.nameExists($0, cleanName) }) else {
                error = "A preset named “\(cleanName)” already exists. Choose another name."
                return
            }
            guard let w = Double(bedWidth), let d = Double(bedDepth), let ox = Double(originX), let oy = Double(originY),
                  let n = Double(nozzle), let f = Double(filamentDiameter), w > 0, d > 0, n > 0, f > 0 else {
                error = "Enter valid positive bed, nozzle and filament dimensions."
                return
            }
            custom = (w, d, ox, oy, n, f)
        }

        // Destructive changes happen only after all wizard input has passed validation.
        if removeUser { store.removeAllUserPresets(snapshot: true) }
        store.applySetup(variants: variants, filaments: filaments)
        if let c = custom {
            do {
                try store.createCustomPrinter(name: customName, gcodeFlavor: flavor, bedWidth: c.0, bedDepth: c.1,
                                              originX: c.2, originY: c.3, nozzle: c.4, filament: c.5)
            } catch {
                self.error = error.localizedDescription
                return
            }
        }
        isPresented = false
    }
}
