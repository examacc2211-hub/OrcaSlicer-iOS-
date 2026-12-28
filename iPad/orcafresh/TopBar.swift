import SwiftUI

/// Mirrors Orca's File / save / undo / redo / calibration hierarchy.
/// Actions without an implemented native project backend report their limitation instead of appearing disabled.
struct TopBar: View {
    let onImport: () -> Void
    let onCalibration: () -> Void
    @State private var message: String?

    var body: some View {
        HStack(spacing: 4) {
            Menu {
                Button("Open model or G-code…", systemImage: "folder", action: onImport)
                Divider()
                Button("Save project…", systemImage: "square.and.arrow.down") {
                    message = "Saving and reopening a complete OrcaSlicer project is not supported yet."
                }
            } label: {
                item(.topbarFile)
            }
            .accessibilityLabel("File")

            Menu {
                Button("Import model or G-code…", systemImage: "square.and.arrow.down", action: onImport)
                Button("Calibration", systemImage: "slider.horizontal.3", action: onCalibration)
            } label: {
                item(.topbarDropdown, size: 12)
            }
            .accessibilityLabel("More project actions")

            Rectangle()
                .fill(Color.white.opacity(0.25))
                .frame(width: 1, height: 20)
                .padding(.horizontal, 6)

            Button {
                message = "Saving a complete OrcaSlicer project is not supported yet."
            } label: { item(.topbarSave) }
            .buttonStyle(.plain)
            .accessibilityLabel("Save project")

            Button {
                message = "Undo history is not implemented yet."
            } label: { item(.topbarUndo) }
            .buttonStyle(.plain)
            .accessibilityLabel("Undo")

            Button {
                message = "Redo history is not implemented yet."
            } label: { item(.topbarRedo) }
            .buttonStyle(.plain)
            .accessibilityLabel("Redo")

            Button(action: onCalibration) {
                item(.calib)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Calibration")

            Text("Untitled")
                .font(.system(size: 12))
                .foregroundColor(Color.white.opacity(0.8))
                .frame(maxWidth: .infinity)
        }
        .padding(.horizontal, 10)
        .frame(height: 40)
        .alert("Not supported yet", isPresented: Binding(
            get: { message != nil },
            set: { if !$0 { message = nil } }
        )) {
            Button("OK", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    private func item(_ icon: OrcaIcon, size: CGFloat = 16) -> some View {
        OrcaIconView(icon: icon, size: size)
            .foregroundColor(Color.white)
            .frame(width: 36, height: 36)
            .contentShape(Rectangle())
    }
}
