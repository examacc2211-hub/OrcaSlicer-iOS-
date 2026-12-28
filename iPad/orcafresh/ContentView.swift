import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @State private var selected: MainTab = .prepare
    @State private var showTopBarImporter = false
    @StateObject private var process = ProcessSettings()
    @StateObject private var store = PresetStore()
    // Prepare and Preview are two views of one Plater project, so they share one scene.
    @StateObject private var viewport = NativeViewportModel()

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                TopBar(
                    onImport: { showTopBarImporter = true },
                    onCalibration: { selected = .calibration }
                )
                TabStrip(selected: $selected)
                Rectangle().fill(Theme.tabBarBorder).frame(height: 1)
            }
            .background(Theme.topBar.ignoresSafeArea(edges: .top))

            if selected.hasSidebar {
                WorkspaceView(tab: selected, viewport: viewport)
            } else {
                PlaceholderPage(title: selected.title.isEmpty ? "Home" : selected.title)
            }
        }
        .tint(Theme.accent)
        .fileImporter(
            isPresented: $showTopBarImporter,
            allowedContentTypes: [
                UTType(filenameExtension: "stl") ?? .data,
                UTType(filenameExtension: "3mf") ?? .data,
                UTType(filenameExtension: "gcode") ?? .data,
                UTType(filenameExtension: "gco") ?? .data,
                UTType(filenameExtension: "gc") ?? .data
            ],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls):
                let containsGCode = urls.contains {
                    ["gcode", "gco", "gc"].contains($0.pathExtension.lowercased())
                }
                selected = containsGCode ? .preview : .prepare
                viewport.importFiles(from: urls)
            case .failure(let error):
                viewport.statusMessage = error.localizedDescription
            }
        }
        .environmentObject(process)
        .environmentObject(store)
        .onChange(of: store.processToken) {
            guard let p = store.process else { return }
            let resolved = store.resolved(p)
            Task { @MainActor in
                process.load(resolved)
            }
        }
        .alert("Presets", isPresented: Binding(
            get: { store.message != nil },
            set: { newValue in
                guard !newValue else { return }
                Task { @MainActor in
                    store.message = nil
                }
            }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(store.message ?? "")
        }
    }
}
