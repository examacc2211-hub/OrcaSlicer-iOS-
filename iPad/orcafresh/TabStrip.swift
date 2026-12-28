import SwiftUI
import Combine
// Order and labels from MainFrame.cpp
enum MainTab: CaseIterable, Identifiable {
    case home, prepare, preview, device, project, calibration

    var id: Self { self }

    var title: String {
        switch self {
        case .home: return ""          // Home has no label in the source
        case .prepare: return "Prepare"
        case .preview: return "Preview"
        case .device: return "Device"
        case .project: return "Project"
        case .calibration: return "Calibration"
        }
    }

    var icon: OrcaIcon {
        switch self {
        case .home: return .tabHome
        case .prepare: return .tabPrepare
        case .preview: return .tabPreview
        case .device: return .tabDevice
        case .project: return .tabProject
        case .calibration: return .tabCalibration
        }
    }

    // Prepare and Preview share the same plater (and sidebar) in the source.
    var hasSidebar: Bool { self == .prepare || self == .preview }
}

// Notebook.cpp: 0 corner radius, selected = accent fill, hover = gray, white text,
// min size 136x36 (40x36 for the icon-only Home tab), icon-to-text gap about 5.
struct TabStrip: View {
    @Binding var selected: MainTab
    @State private var hovered: MainTab? = nil

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 0) {
                ForEach(MainTab.allCases) { tab in
                    Button {
                        selected = tab
                    } label: {
                        HStack(spacing: 6) {
                            OrcaIconView(icon: tab.icon, size: 16)
                            if !tab.title.isEmpty {
                                Text(tab.title)
                                    .font(.system(size: 14, weight: .semibold))
                            }
                        }
                        .foregroundColor(Theme.tabText)
                        .padding(.horizontal, 12)
                        .frame(minWidth: tab.title.isEmpty ? 40 : 136, minHeight: 36, maxHeight: 36)
                        .background(background(for: tab))
                    }
                    .buttonStyle(.plain)
                    .onHover { inside in
                        if inside { hovered = tab } else if hovered == tab { hovered = nil }
                    }
                }
            }
        }
        .frame(height: 36)
    }

    private func background(for tab: MainTab) -> Color {
        if selected == tab { return Theme.accent }
        return hovered == tab ? Theme.tabHover : Theme.topBar
    }
}
