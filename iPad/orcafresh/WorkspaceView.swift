import SwiftUI
import Combine
// Sidebar docked left by default (AuiMgr.cpp), resizable by its sash (6 wide).
struct WorkspaceView: View {
    let tab: MainTab
    @ObservedObject var viewport: NativeViewportModel
    @State private var showSidebar = true
    @State private var sidebarWidth: CGFloat = 320          // not in the source: placeholder width
    @State private var dragStartWidth: CGFloat? = nil

    var body: some View {
        HStack(spacing: 0) {
            if showSidebar {
                SidebarView(tab: tab, viewport: viewport)
                    .frame(width: sidebarWidth)
                sash
            }

            ZStack(alignment: .topLeading) {
                NativeViewport(tab: tab, model: viewport)

                Button {
                    withAnimation { showSidebar.toggle() }
                } label: {
                    Image(systemName: "sidebar.left")
                        .foregroundColor(Theme.activeText)
                        .frame(width: 40, height: 40)
                        .background(Theme.sidebarContent.opacity(0.85))
                        .cornerRadius(8)
                }
                .padding(10)
            }
        }
    }

    // The 240...480 limits are a placeholder, not from the source.
    private var sash: some View {
        Theme.sash
            .frame(width: 6)
            .overlay(
                Color.clear
                    .frame(width: 28)
                    .contentShape(Rectangle())
                    .gesture(
                        DragGesture(minimumDistance: 0, coordinateSpace: .global)
                            .onChanged { v in
                                if dragStartWidth == nil { dragStartWidth = sidebarWidth }
                                let w = (dragStartWidth ?? 320) + v.translation.width
                                sidebarWidth = min(max(w, 240), 480)
                            }
                            .onEnded { _ in dragStartWidth = nil }
                    )
            )
    }
}

// PLACEHOLDER: flat grid until the real 3D viewport stage.
struct CanvasPlaceholder: View {
    let label: String

    var body: some View {
        ZStack {
            Theme.canvas
            Canvas { context, size in
                var path = Path()
                let step = size.width / 10
                guard step > 0 else { return }
                for i in 0...10 {
                    let p = CGFloat(i) * step
                    path.move(to: CGPoint(x: p, y: 0))
                    path.addLine(to: CGPoint(x: p, y: size.height))
                    path.move(to: CGPoint(x: 0, y: p))
                    path.addLine(to: CGPoint(x: size.width, y: p))
                }
                context.stroke(path, with: .color(Theme.grid), lineWidth: 1)
            }
            .aspectRatio(1, contentMode: .fit)
            .padding(40)

            Text("\(label) viewport: not implemented")
                .font(.system(size: 12))
                .foregroundColor(Theme.inactiveText)
        }
    }
}

struct PlaceholderPage: View {
    let title: String

    var body: some View {
        ZStack {
            Theme.sidebarContent
            Text("\(title): not implemented")
                .font(.system(size: 14))
                .foregroundColor(Theme.inactiveText)
        }
    }
}
