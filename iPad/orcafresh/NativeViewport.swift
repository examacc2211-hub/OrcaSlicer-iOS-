import SwiftUI
import Combine
import SceneKit
import UniformTypeIdentifiers
import UIKit
import simd

/// iPad workspace adapter. The G-code Preview path hosts Orca's original C++ processor and libvgcode renderer.
struct NativeViewport: View {
    let tab: MainTab
    @ObservedObject var model: NativeViewportModel
    @EnvironmentObject private var store: PresetStore
    @State private var showImporter = false
    @State private var selectedTool: ViewportTool = .move
    @State private var unsupportedTool: String?

    var body: some View {
        ZStack(alignment: .topLeading) {
            Theme.canvas
            if tab == .preview {
                if model.previewShowsGCode, let gcodeURL = model.gcodeFileURL {
                    OrcaPreviewViewport(model: model, fileURL: gcodeURL, isBambuMachine: store.printer?.vendor.localizedCaseInsensitiveContains("bambu") ?? false)
                        .background(Theme.canvas)
                } else {
                    ZStack {
                        Theme.canvas
                        Text("Load a G-code file to open Orca Preview.")
                            .font(.system(size: 12))
                            .foregroundColor(Theme.inactiveText)
                    }
                }
            } else {
                SceneKitViewport(
                    scene: model.scene,
                    pointOfView: model.cameraNode,
                    onScroll: { model.zoomCamera(by: $0) },
                    onOrbit: { model.orbitCamera(delta: $0) },
                    onPan: { model.panCamera(delta: $0) },
                    onGizmoDragBegin: { model.beginGizmoDrag(named: $0) },
                    onGizmoDrag: { model.updateGizmoDrag(delta: $0) },
                    onGizmoDragEnd: { model.endGizmoDrag() },
                    onSelectNode: { model.selectSceneNode($0) }
                )
                .background(Theme.canvas)
                .focusable()
                .onKeyPress(.leftArrow) { model.panCamera(horizontal: -12, vertical: 0); return .handled }
                .onKeyPress(.rightArrow) { model.panCamera(horizontal: 12, vertical: 0); return .handled }
                .onKeyPress(.upArrow) { model.panCamera(horizontal: 0, vertical: -12); return .handled }
                .onKeyPress(.downArrow) { model.panCamera(horizontal: 0, vertical: 12); return .handled }
                .onKeyPress(.init("+")) { model.zoomCamera(by: -80); return .handled }
                .onKeyPress(.init("-")) { model.zoomCamera(by: 80); return .handled }
                .onKeyPress("0") { model.resetCamera(); return .handled }
            }

            VStack(alignment: .leading, spacing: 8) {
                // Plater actions live in a dedicated toolbar above the build plate,
                // matching Orca's workspace hierarchy instead of floating over the model.
                if tab == .prepare {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        viewportAction("Add", symbol: "plus", prominent: true) { showImporter = true }
                        viewportAction("Delete", symbol: "trash", disabled: !model.hasModel) { model.removeSelected() }
                        toolbarSeparator
                        ForEach(ViewportTool.allCases, id: \.self) { tool in
                            Button { selectedTool = tool; model.setGizmoTool(tool) } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: tool.symbol)
                                    Text(tool.rawValue)
                                }
                                .font(.system(size: 11, weight: selectedTool == tool ? .semibold : .regular))
                                .foregroundColor(.white)
                                .padding(.horizontal, 9)
                                .frame(height: 32)
                                .background(selectedTool == tool ? Theme.accent : Color.clear)
                                .cornerRadius(3)
                            }
                            .buttonStyle(.plain)
                            .disabled(!model.hasModel)
                        }
                        toolbarSeparator
                        viewportAction("Arrange", symbol: "square.grid.3x3", disabled: !model.hasModel) { model.centerSelected() }
                        viewportAction("Fit", symbol: "viewfinder") { model.resetCamera() }
                        toolbarSeparator
                        ForEach(PlaterCommand.allCases) { command in
                            Button {
                                switch command {
                                case .importProject, .addPrimitive, .clone, .split, .cut, .supports, .seam, .measure, .simplify, .flatten, .meshBoolean, .paint, .emboss, .svg, .assembly, .variableLayer:
                                    if command == .importProject { showImporter = true }
                                    else { unsupportedTool = command.rawValue }
                                }
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: command.symbol)
                                    Text(command.rawValue)
                                }
                                .font(.system(size: 10))
                                .foregroundColor(.white.opacity(0.88))
                                .padding(.horizontal, 8)
                                .frame(height: 32)
                            }
                            .buttonStyle(.plain)
                        }
                        Text(model.bedSummary)
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundColor(.white.opacity(0.82))
                            .lineLimit(1)
                            .padding(.horizontal, 8)
                    }
                    .padding(.horizontal, 5)
                }
                .frame(height: 38)
                .background(Theme.topBar)
            } else {
                HStack {
                    viewportAction("Open G-code", symbol: "folder", prominent: true) { showImporter = true }
                    if model.hasGCode {
                        Text(model.gcodeFileName ?? "G-code")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(Theme.activeText)
                            .lineLimit(1)
                    } else {
                        Text("Open a G-code file to preview")
                            .font(.system(size: 11))
                            .foregroundColor(Theme.inactiveText)
                    }
                    Spacer()
                }
                .padding(.horizontal, 8)
                .frame(height: 38)
                .background(Theme.topBar)
            }

                HStack(alignment: .top, spacing: 10) {
                    if tab == .prepare && model.selectedTransform != nil {
                        transformPanel
                            .frame(maxWidth: 285, alignment: .leading)
                    }
                    Spacer(minLength: 0)
                }

                if tab == .prepare, let dimensions = model.selectedDimensionsText {
                    Text("\(model.selectedObjectName ?? "Object") · \(dimensions)")
                        .font(.system(size: 11))
                        .monospacedDigit()
                        .foregroundColor(Theme.inactiveText)
                        .padding(7)
                        .background(Theme.sidebarContent.opacity(0.92))
                        .cornerRadius(6)
                }

                if tab == .preview && model.previewShowsGCode && model.hasGCode {
                    HStack {
                        Spacer()
                        previewControls
                    }
                }

                if let message = model.statusMessage {
                    Text(message)
                        .font(.system(size: 11))
                        .foregroundColor(model.statusIsWarning ? .orange : .red)
                        .padding(8)
                        .background(Theme.sidebarContent.opacity(0.94))
                        .cornerRadius(6)
                }
                Spacer()
            }
            .padding(12)
        }
        .alert("Not supported yet", isPresented: Binding(
            get: { unsupportedTool != nil },
            set: { if !$0 { unsupportedTool = nil } }
        )) {
            Button("OK", role: .cancel) { unsupportedTool = nil }
        } message: {
            Text("\(unsupportedTool ?? "This tool") is part of the OrcaSlicer toolbar, but its native iPad implementation is not available yet.")
        }
         .onAppear { configureBed(); model.setActiveTab(tab) }
        .onChange(of: tab) { model.setActiveTab(tab) }
        .onChange(of: store.token) { configureBed() }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: tab == .preview ? [
                UTType(filenameExtension: "gcode") ?? .data,
                UTType(filenameExtension: "gco") ?? .data,
                UTType(filenameExtension: "gc") ?? .data
            ] : [
                UTType(filenameExtension: "stl") ?? .data,
                UTType(filenameExtension: "3mf") ?? .data
            ],
            allowsMultipleSelection: true
        ) { result in
            switch result {
            case .success(let urls): model.importFiles(from: urls)
            case .failure(let error): model.statusMessage = error.localizedDescription
            }
        }
    }

    // Controls are driven by the option/role state returned by Orca's original libvgcode::Viewer.
    private var previewControls: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Preview").font(.system(size: 12, weight: .semibold)).foregroundColor(Theme.activeText)
                Spacer()
                Menu {
                    Button("Isometric") { model.selectPreviewCameraView(0) }
                    Button("Top / Front") { model.selectPreviewCameraView(1) }
                    Button("Left") { model.selectPreviewCameraView(2) }
                    Button("Right") { model.selectPreviewCameraView(3) }
                    Button("Top") { model.selectPreviewCameraView(4) }
                    Button("Bottom") { model.selectPreviewCameraView(5) }
                    Button("Front") { model.selectPreviewCameraView(6) }
                    Button("Rear") { model.selectPreviewCameraView(7) }
                    Button("Top plate") { model.selectPreviewCameraView(9) }
                } label: {
                    Image(systemName: "viewfinder").font(.system(size: 12))
                }
                .accessibilityLabel("Camera view")
                Button { model.fitPreviewCamera() } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right").font(.system(size: 11))
                }
                .accessibilityLabel("Fit build volume")
                Text("\(model.visibleLayerMinimum + 1)–\(model.visibleLayer + 1) / \(max(1, model.gcodeLayerCount))")
                    .font(.system(size: 10)).monospacedDigit().foregroundColor(Theme.inactiveText)
            }
            Rectangle().fill(Theme.tabBarBorder).frame(height: 1)
            HStack {
                Text("Color scheme").font(.system(size: 10)).foregroundColor(Theme.inactiveText)
                Spacer()
                Picker("Color scheme", selection: Binding(
                    get: { model.gcodeViewMode },
                    set: { model.setGCodeViewMode($0) }
                )) {
                    ForEach(GCodeViewMode.allCases) { mode in Text(mode.rawValue).tag(mode) }
                }
                .labelsHidden().pickerStyle(.menu).font(.system(size: 10))
            }
            if !model.gcodeLegendItems.isEmpty {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 1) {
                        ForEach(model.gcodeLegendItems.indices, id: \.self) { index in
                            previewLegendRow(model.gcodeLegendItems[index], index: index)
                        }
                    }
                }
                .frame(maxHeight: 210)
            }
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Top layer only", isOn: Binding(
                    get: { model.gcodeTopLayerOnly },
                    set: { model.setGCodeTopLayerOnly($0) }
                ))
                Toggle("Dim previous layers", isOn: Binding(
                    get: { model.gcodeDimPreviousLayers },
                    set: { model.setGCodeDimPreviousLayers($0) }
                ))
                if model.gcodeDimPreviousLayers {
                    HStack(spacing: 7) {
                        Text("Dim brightness").font(.system(size: 9)).foregroundColor(Theme.inactiveText)
                        Slider(value: Binding(
                            get: { model.gcodeDimPreviousLayersBrightness },
                            set: { model.setGCodeDimPreviousLayersBrightness($0) }
                        ), in: 0...0.99, step: 0.01)
                        .tint(Theme.accent)
                        Text("\(Int(model.gcodeDimPreviousLayersBrightness * 100))%")
                            .font(.system(size: 9)).monospacedDigit().foregroundColor(Theme.activeText)
                    }
                }
                Toggle("Translucent filaments", isOn: Binding(
                    get: { model.gcodeTranslucentFilaments },
                    set: { model.setGCodeTranslucentFilaments($0) }
                ))
                Toggle("Realistic view", isOn: Binding(
                    get: { model.gcodeRealisticView },
                    set: { model.setGCodeRealisticView($0) }
                ))
            }
            .font(.system(size: 10))
            .tint(Theme.accent)
            Rectangle().fill(Theme.tabBarBorder).frame(height: 1)
            HStack {
                Text("Layer range").font(.system(size: 10)).foregroundColor(Theme.inactiveText)
                Spacer()
                Text("\(model.visibleLayerMinimum + 1)–\(model.visibleLayer + 1)")
                    .font(.system(size: 10)).monospacedDigit().foregroundColor(Theme.activeText)
            }
            HStack(spacing: 7) {
                Text("From").font(.system(size: 9)).foregroundColor(Theme.inactiveText).frame(width: 30, alignment: .leading)
                Slider(value: Binding(
                    get: { Double(model.visibleLayerMinimum) },
                    set: { model.showLayerRange(lower: Int($0.rounded()), upper: model.visibleLayer) }
                ), in: 0...Double(max(0, model.gcodeLayerCount - 1)), step: 1)
                    .tint(Theme.accent).disabled(model.gcodeLayerCount < 2)
            }
            HStack(spacing: 7) {
                Text("To").font(.system(size: 9)).foregroundColor(Theme.inactiveText).frame(width: 30, alignment: .leading)
                Slider(value: Binding(
                    get: { Double(model.visibleLayer) },
                    set: { model.showLayerRange(lower: model.visibleLayerMinimum, upper: Int($0.rounded())) }
                ), in: 0...Double(max(0, model.gcodeLayerCount - 1)), step: 1)
                    .tint(Theme.accent).disabled(model.gcodeLayerCount < 2)
            }
            if model.gcodeLayerCount > 0 {
                Text(String(format: "Z %.2f mm · Layer time %@", model.gcodeCurrentLayerZ, model.formattedCurrentLayerTime))
                    .font(.system(size: 9)).monospacedDigit().foregroundColor(Theme.inactiveText)
            }
            if model.gcodeTimeModes.count > 1 {
                HStack {
                    Text("Time estimate").font(.system(size: 10)).foregroundColor(Theme.inactiveText)
                    Spacer()
                    Picker("Time estimate", selection: Binding(
                        get: { model.gcodeTimeModeIndex },
                        set: { model.setGCodeTimeMode($0) }
                    )) {
                        ForEach(model.gcodeTimeModes, id: \.self) { index in
                            Text(index == 0 ? "Normal" : "Stealth").tag(index)
                        }
                    }
                    .labelsHidden().pickerStyle(.menu).font(.system(size: 10))
                }
            }
            HStack {
                Text("Move range").font(.system(size: 10)).foregroundColor(Theme.inactiveText)
                Spacer()
                Text("\(model.visibleMoveMinimum + 1)–\(model.visibleMoveMaximum + 1) / \(max(1, model.gcodeMoveCount))")
                    .font(.system(size: 10)).monospacedDigit().foregroundColor(Theme.activeText)
            }
            HStack(spacing: 7) {
                Text("From").font(.system(size: 9)).foregroundColor(Theme.inactiveText).frame(width: 30, alignment: .leading)
                Slider(value: Binding(
                    get: { Double(model.visibleMoveMinimum) },
                    set: { model.showMoveRange(lower: Int($0.rounded()), upper: model.visibleMoveMaximum) }
                ), in: 0...Double(max(0, model.gcodeMoveCount - 1)), step: 1)
                    .tint(Theme.accent).disabled(model.gcodeMoveCount < 2)
            }
            HStack(spacing: 7) {
                Text("To").font(.system(size: 9)).foregroundColor(Theme.inactiveText).frame(width: 30, alignment: .leading)
                Slider(value: Binding(
                    get: { Double(model.visibleMoveMaximum) },
                    set: { model.showMoveRange(lower: model.visibleMoveMinimum, upper: Int($0.rounded())) }
                ), in: 0...Double(max(0, model.gcodeMoveCount - 1)), step: 1)
                    .tint(Theme.accent).disabled(model.gcodeMoveCount < 2)
            }
            if model.gcodeEstimatedTimeSeconds > 0 {
                Text("Elapsed · \(model.formattedGCodeElapsedTime) / \(model.formattedGCodeTime)")
                    .font(.system(size: 9)).foregroundColor(Theme.inactiveText)
            }
            if model.gcodeLayerCount == 0 {
                Text("Preparing toolpath preview…").font(.system(size: 9)).foregroundColor(Theme.inactiveText)
            }
        }
        .padding(9)
        .frame(width: 218, alignment: .leading)
        .background(Theme.sidebarContent.opacity(0.97))
        .overlay(RoundedRectangle(cornerRadius: 4).stroke(Theme.tabBarBorder, lineWidth: 1))
        .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
    }
    @ViewBuilder
    private func previewLegendRow(_ item: [String: Any], index: Int) -> some View {
        let kind = item["kind"] as? String ?? "info"
        let isToggle = kind == "role" || kind == "option"
        let isVisible = item["visible"] as? Bool ?? true
        let swatch = Color(red: item["red"] as? Double ?? 0.5,
                           green: item["green"] as? Double ?? 0.5,
                           blue: item["blue"] as? Double ?? 0.5)
        let row = HStack(spacing: 8) {
            if kind != "info" {
                RoundedRectangle(cornerRadius: 1).fill(swatch).frame(width: 18, height: 7)
            }
            Text(item["title"] as? String ?? "Preview")
                .font(.system(size: 10)).lineLimit(1)
            Spacer(minLength: 4)
            if isToggle {
                Image(systemName: isVisible ? "checkmark" : "")
                    .font(.system(size: 9, weight: .bold)).frame(width: 10)
            }
        }
        .foregroundColor(isVisible || !isToggle ? Theme.activeText : Theme.inactiveText)
        .padding(.horizontal, 5).padding(.vertical, 3)
        .background(isVisible && isToggle ? Theme.canvas.opacity(0.7) : Color.clear)

        if isToggle {
            Button { model.toggleGCodeLegendItem(at: index) } label: { row }
                .buttonStyle(.plain)
        } else {
            row
        }
    }

    private var toolbarSeparator: some View {
        Rectangle().fill(Color.white.opacity(0.22))
            .frame(width: 1, height: 22).padding(.horizontal, 4)
    }

    private func viewportAction(
        _ title: String,
        symbol: String,
        prominent: Bool = false,
        disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                Text(title)
            }
            .font(.system(size: 11, weight: .medium))
            .foregroundColor(.white.opacity(disabled ? 0.35 : 0.92))
            .padding(.horizontal, 9)
            .frame(height: 32)
            .background(prominent ? Theme.accent : Color.clear)
            .cornerRadius(3)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
    }

    // Keep the object list out of the main viewport body so SwiftUI can type-check
    // each small view independently instead of one deeply nested expression.
    private var transformPanel: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("TRANSFORM")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundColor(Theme.inactiveText)
                Spacer()
                Button("Center") { model.centerSelected() }
                    .font(.system(size: 10, weight: .semibold))
                Button("Reset") { model.resetSelectedTransform() }
                    .font(.system(size: 10, weight: .semibold))
            }
            Group {
                switch selectedTool {
                case .move:
                    transformStepper("X", value: model.selectedTransform?.x ?? 0, suffix: "mm") { model.setPosition(axis: .x, value: $0) }
                    transformStepper("Y", value: model.selectedTransform?.y ?? 0, suffix: "mm") { model.setPosition(axis: .y, value: $0) }
                    transformStepper("Z", value: model.selectedTransform?.z ?? 0, suffix: "mm") { model.setPosition(axis: .z, value: $0) }
                case .rotate:
                    transformStepper("X", value: model.selectedTransform?.rotationX ?? 0, suffix: "°", step: 5) { model.setRotation(axis: .x, degrees: $0) }
                    transformStepper("Y", value: model.selectedTransform?.rotationY ?? 0, suffix: "°", step: 5) { model.setRotation(axis: .y, degrees: $0) }
                    transformStepper("Z", value: model.selectedTransform?.rotationZ ?? 0, suffix: "°", step: 5) { model.setRotation(axis: .z, degrees: $0) }
                case .scale:
                    transformStepper("Uniform", value: model.selectedTransform?.scale ?? 1, suffix: "×", step: 0.05, range: 0.05...10) { model.setUniformScale($0) }
                }
            }
        }
        .padding(8)
        .background(Theme.sidebarContent.opacity(0.94))
        .cornerRadius(7)
    }

    private func transformStepper(
        _ title: String,
        value: Float,
        suffix: String,
        step: Double = 1,
        range: ClosedRange<Double> = -10000...10000,
        onChange: @escaping (Float) -> Void
    ) -> some View {
        // Keep formatting separate from the view expression; monospaced digits are a Text modifier,
        // not a Font.system initializer argument.
        let formattedValue = String(format: "%.2f %@", value, suffix)
        return HStack(spacing: 5) {
            Text(title)
                .font(.system(size: 10))
                .frame(width: 58, alignment: .leading)
            Spacer(minLength: 0)
            Text(formattedValue)
                .font(.system(size: 10))
                .monospacedDigit()
                .frame(width: 58, alignment: .trailing)
            Stepper(title, value: Binding(
                get: { min(max(Double(value), range.lowerBound), range.upperBound) },
                set: { onChange(Float($0)) }
            ), in: range, step: step)
            .labelsHidden()
            .fixedSize()
        }
    }

    private func configureBed() {
        guard let printer = store.printer else {
            model.configureBed(points: [], printerName: "Test printer")
            return
        }
        let points = store.value(printer, "printable_area")?.listValues ?? []
        model.configureBed(points: points, printerName: printer.name)
    }
}

/// Hosts SceneKit directly so pointer scroll-wheel events can be interpreted as camera zoom.
private struct SceneKitViewport: UIViewRepresentable {
    let scene: SCNScene
    let pointOfView: SCNNode
    let onScroll: (CGFloat) -> Void
    let onOrbit: (CGPoint) -> Void
    let onPan: (CGPoint) -> Void
    let onGizmoDragBegin: (String) -> Void
    let onGizmoDrag: (CGPoint) -> Void
    let onGizmoDragEnd: () -> Void
    let onSelectNode: (SCNNode) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onScroll: onScroll, onOrbit: onOrbit, onPan: onPan,
                    onGizmoDragBegin: onGizmoDragBegin, onGizmoDrag: onGizmoDrag,
                    onGizmoDragEnd: onGizmoDragEnd, onSelectNode: onSelectNode)
    }

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.scene = scene
        view.pointOfView = pointOfView
        // Disable SceneKit's competing gestures; camera navigation is handled below.
        view.allowsCameraControl = false
        view.antialiasingMode = .multisampling4X
        view.autoenablesDefaultLighting = true
        view.backgroundColor = UIColor(hex: 0xE8E8E8)
        view.isMultipleTouchEnabled = true

        // Scroll-type pan receives mouse wheels/trackpad scrolling; pinch covers touch and trackpad zoom.
        let wheel = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleScroll(_:)))
        wheel.allowedScrollTypesMask = [.continuous, .discrete]
        // A physical wheel has no touch count; zero-touch is required for scroll events.
        wheel.minimumNumberOfTouches = 0
        wheel.maximumNumberOfTouches = 0
        wheel.delegate = context.coordinator
        view.addGestureRecognizer(wheel)

        let gizmoDrag = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleGizmoDrag(_:)))
        gizmoDrag.minimumNumberOfTouches = 1
        gizmoDrag.maximumNumberOfTouches = 1
        gizmoDrag.delegate = context.coordinator
        view.addGestureRecognizer(gizmoDrag)

        let orbit = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleOrbit(_:)))
        orbit.minimumNumberOfTouches = 1
        orbit.maximumNumberOfTouches = 1
        orbit.delegate = context.coordinator
        context.coordinator.orbitRecognizer = orbit
        view.addGestureRecognizer(orbit)

        let cameraPan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleCameraPan(_:)))
        cameraPan.minimumNumberOfTouches = 2
        cameraPan.maximumNumberOfTouches = 2
        cameraPan.delegate = context.coordinator
        context.coordinator.cameraPanRecognizer = cameraPan
        view.addGestureRecognizer(cameraPan)

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.delegate = context.coordinator
        view.addGestureRecognizer(tap)

        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        pinch.delegate = context.coordinator
        view.addGestureRecognizer(pinch)
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {
        if view.scene !== scene { view.scene = scene }
        if view.pointOfView !== pointOfView { view.pointOfView = pointOfView }
        context.coordinator.onScroll = onScroll
        context.coordinator.onOrbit = onOrbit
        context.coordinator.onPan = onPan
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onScroll: (CGFloat) -> Void
        var onOrbit: (CGPoint) -> Void
        var onPan: (CGPoint) -> Void
        weak var orbitRecognizer: UIPanGestureRecognizer?
        weak var cameraPanRecognizer: UIPanGestureRecognizer?
        var onGizmoDragBegin: (String) -> Void
        var onGizmoDrag: (CGPoint) -> Void
        var onGizmoDragEnd: () -> Void
        var onSelectNode: (SCNNode) -> Void
        private var activeGizmo: String?
        private var lastPinchScale: CGFloat = 1

        init(onScroll: @escaping (CGFloat) -> Void,
             onOrbit: @escaping (CGPoint) -> Void,
             onPan: @escaping (CGPoint) -> Void,
             onGizmoDragBegin: @escaping (String) -> Void,
             onGizmoDrag: @escaping (CGPoint) -> Void,
             onGizmoDragEnd: @escaping () -> Void,
             onSelectNode: @escaping (SCNNode) -> Void) {
            self.onScroll = onScroll
            self.onOrbit = onOrbit
            self.onPan = onPan
            self.onGizmoDragBegin = onGizmoDragBegin
            self.onGizmoDrag = onGizmoDrag
            self.onGizmoDragEnd = onGizmoDragEnd
            self.onSelectNode = onSelectNode
        }

        @objc func handleScroll(_ gesture: UIPanGestureRecognizer) {
            guard gesture.state == .changed, let view = gesture.view else { return }
            let delta = gesture.translation(in: view).y
            if delta != 0 { onScroll(delta) }
            gesture.setTranslation(.zero, in: view)
        }

        @objc func handleOrbit(_ gesture: UIPanGestureRecognizer) {
            guard gesture.state == .changed, let view = gesture.view else { return }
            let delta = gesture.translation(in: view)
            onOrbit(delta)
            gesture.setTranslation(.zero, in: view)
        }

        @objc func handleCameraPan(_ gesture: UIPanGestureRecognizer) {
            guard gesture.state == .changed, let view = gesture.view else { return }
            let delta = gesture.translation(in: view)
            onPan(delta)
            gesture.setTranslation(.zero, in: view)
        }

        @objc func handleGizmoDrag(_ gesture: UIPanGestureRecognizer) {
            guard let view = gesture.view as? SCNView else { return }
            switch gesture.state {
            case .began:
                let point = gesture.location(in: view)
                let hit = view.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.all.rawValue])
                    .first { $0.node.name?.hasPrefix("gizmo_") == true }
                guard let name = hit?.node.name else { gesture.isEnabled = false; gesture.isEnabled = true; return }
                activeGizmo = name
                onGizmoDragBegin(name)
                gesture.setTranslation(.zero, in: view)
            case .changed:
                guard activeGizmo != nil else { return }
                onGizmoDrag(gesture.translation(in: view))
                gesture.setTranslation(.zero, in: view)
            case .ended, .cancelled, .failed:
                if activeGizmo != nil { onGizmoDragEnd() }
                activeGizmo = nil
            default: break
            }
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view = gesture.view as? SCNView, gesture.state == .ended else { return }
            let point = gesture.location(in: view)
            guard let hit = view.hitTest(point, options: nil).first else { return }
            onSelectNode(hit.node)
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            switch gesture.state {
            case .began: lastPinchScale = 1
            case .changed:
                let change = gesture.scale / max(0.001, lastPinchScale)
                onScroll(CGFloat(-log(change) * 500))
                lastPinchScale = gesture.scale
            default: break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer,
                  let view = pan.view as? SCNView else { return true }
            if pan.allowedScrollTypesMask != [] { return true }
            let point = pan.location(in: view)
            let hitsGizmo = view.hitTest(point, options: [.searchMode: SCNHitTestSearchMode.all.rawValue])
                .contains { $0.node.name?.hasPrefix("gizmo_") == true }
            if pan === orbitRecognizer || pan === cameraPanRecognizer { return !hitsGizmo }
            return hitsGizmo
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer) -> Bool {
            true
        }
    }
}

private enum PlaterCommand: String, CaseIterable, Identifiable {
    case importProject = "Import"
    case addPrimitive = "Add primitive"
    case clone = "Clone"
    case split = "Split"
    case flatten = "Lay on face"
    case cut = "Cut"
    case meshBoolean = "Mesh boolean"
    case supports = "Supports"
    case seam = "Seam"
    case paint = "Paint"
    case variableLayer = "Variable layer"
    case emboss = "Text"
    case svg = "SVG"
    case measure = "Measure"
    case assembly = "Assembly"
    case simplify = "Simplify"

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .importProject: return "folder"
        case .addPrimitive: return "cube"
        case .clone: return "plus.square.on.square"
        case .split: return "square.split.2x2"
        case .flatten: return "square.3.layers.3d"
        case .cut: return "scissors"
        case .meshBoolean: return "circle.lefthalf.filled"
        case .supports: return "point.3.connected.trianglepath.dotted"
        case .seam: return "point.topleft.down.curvedto.point.bottomright.up"
        case .paint: return "paintbrush"
        case .variableLayer: return "chart.bar.xaxis"
        case .emboss: return "textformat"
        case .svg: return "scribble"
        case .measure: return "ruler"
        case .assembly: return "shippingbox"
        case .simplify: return "arrow.down.right.and.arrow.up.left"
        }
    }
}

private enum ViewportTool: String, CaseIterable {
    case move = "Move"
    case rotate = "Rotate"
    case scale = "Scale"

    var symbol: String {
        switch self {
        case .move: return "move.3d"
        case .rotate: return "rotate.3d"
        case .scale: return "arrow.up.left.and.arrow.down.right"
        }
    }
}

@MainActor
final class NativeViewportModel: ObservableObject {
    @Published private(set) var scene: SCNScene
    @Published private(set) var cameraNode: SCNNode
    @Published private(set) var objects: [ViewportObject] = []
    @Published private(set) var selectedObjectID: UUID?
    @Published private(set) var bedSummary = "TEST BED · 220 × 220 mm"
    @Published var statusMessage: String?
    @Published private(set) var statusIsWarning = false
    @Published private(set) var previewShowsGCode = false
    @Published private(set) var visibleLayerMinimum = 0
    @Published private(set) var visibleLayer = 0
    @Published private(set) var gcodeLayerCount = 0
    @Published private(set) var gcodeEstimatedTimeSeconds: TimeInterval = 0
    @Published private(set) var gcodeMoveCount = 0
    @Published private(set) var visibleMoveMinimum = 0
    @Published private(set) var visibleMoveMaximum = 0
    @Published private(set) var gcodeElapsedSeconds: TimeInterval = 0
    @Published private(set) var gcodeTimeModes: [Int] = []
    @Published private(set) var gcodeTimeModeIndex = 0
    @Published private(set) var gcodeCurrentLayerZ: Double = 0
    @Published private(set) var gcodeCurrentLayerTimeSeconds: TimeInterval = 0
    @Published private(set) var gcodeTopLayerOnly = false
    @Published private(set) var gcodeDimPreviousLayers = false
    @Published private(set) var gcodeDimPreviousLayersBrightness = 0.4
    @Published private(set) var gcodeTranslucentFilaments = false
    @Published private(set) var gcodeRealisticView = false
    @Published private(set) var previewCameraCommand = 0
    @Published private(set) var previewCameraViewIndex = -1
    @Published private(set) var gcodeFileName: String?
    @Published private(set) var gcodeFileURL: URL?
    @Published private(set) var gcodeViewMode: GCodeViewMode = .lineType
    @Published private(set) var gcodeLegendItems: [[String: Any]] = []
    @Published private(set) var previewBedShapeCoordinates: [Double] = [0, 0, 220, 0, 220, 220, 0, 220]
    @Published private var transformRevision = 0
    private var activeTab: MainTab = .prepare

    private var bedWidth: Float = 220
    private var bedDepth: Float = 220

    var hasModel: Bool { !objects.isEmpty }
    var hasGCode: Bool { gcodeFileURL != nil }
    var selectedObject: ViewportObject? { objects.first { $0.id == selectedObjectID } }
    var selectedObjectName: String? { selectedObject?.name }
    var selectedDimensionsText: String? { selectedObject?.dimensionsText }
    var selectedTransform: ViewportTransform? {
        _ = transformRevision
        guard let node = selectedObject?.node else { return nil }
        return ViewportTransform(
            x: node.position.x, y: node.position.z, z: node.position.y,
            rotationX: node.eulerAngles.x * 180 / .pi,
            rotationY: node.eulerAngles.z * 180 / .pi,
            rotationZ: node.eulerAngles.y * 180 / .pi,
            scale: node.scale.x
        )
    }
    // Orca printable_area is a polygon in printer coordinates. The viewport
    // recentres that polygon around the scene origin without losing its shape.
    private var bedPolygon: [SIMD2<Float>] = [
        SIMD2(-110, -110), SIMD2(110, -110),
        SIMD2(110, 110), SIMD2(-110, 110)
    ]

    init() {
        let setup = Self.makeBaseScene()
        scene = setup.scene
        cameraNode = setup.camera
    }

    func configureBed(points: [String], printerName: String) {
        let parsed = points.compactMap { item -> SIMD2<Float>? in
            let pair = item.split(separator: "x", omittingEmptySubsequences: false)
            guard pair.count == 2,
                  let x = Float(pair[0].trimmingCharacters(in: .whitespaces)),
                  let y = Float(pair[1].trimmingCharacters(in: .whitespaces)),
                  x.isFinite, y.isFinite else { return nil }
            return SIMD2(x, y)
        }
        let unique = parsed.reduce(into: [SIMD2<Float>]()) { result, point in
            if result.last.map({ simd_distance($0, point) > 0.001 }) ?? true {
                result.append(point)
            }
        }
        let area = polygonArea(unique)
        guard unique.count >= 3, abs(area) > 1 else {
            // Keep the fallback explicit; do not present it as the selected printer's real dimensions.
            bedWidth = 220
            bedDepth = 220
            bedPolygon = [
                SIMD2(-110, -110), SIMD2(110, -110),
                SIMD2(110, 110), SIMD2(-110, 110)
            ]
            let fallbackPolygon = [SIMD2<Float>(-110, -110), SIMD2<Float>(110, -110), SIMD2<Float>(110, 110), SIMD2<Float>(-110, 110)]
            let fallbackCoordinates = [0.0, 0.0, 220.0, 0.0, 220.0, 220.0, 0.0, 220.0]
            let fallbackSummary = "TEST BED · 220 × 220 mm"
            guard bedPolygon != fallbackPolygon || bedSummary != fallbackSummary || previewBedShapeCoordinates != fallbackCoordinates else { return }
            bedPolygon = fallbackPolygon
            previewBedShapeCoordinates = fallbackCoordinates
            bedSummary = fallbackSummary
            updateBuildPlate()
            return
        }

        let xs = unique.map(\.x), ys = unique.map(\.y)
        let minX = xs.min()!, maxX = xs.max()!
        let minY = ys.min()!, maxY = ys.max()!
        bedWidth = maxX - minX
        bedDepth = maxY - minY
        let center = SIMD2((minX + maxX) * 0.5, (minY + maxY) * 0.5)
        let normalizedPolygon = unique.map { $0 - center }
        let rawPreviewCoordinates = unique.flatMap { [Double($0.x), Double($0.y)] }
        let summary = "\(printerName) · \(Int(bedWidth.rounded())) × \(Int(bedDepth.rounded())) mm"
        guard bedPolygon != normalizedPolygon || bedSummary != summary || previewBedShapeCoordinates != rawPreviewCoordinates else { return }
        bedPolygon = normalizedPolygon
        previewBedShapeCoordinates = rawPreviewCoordinates
        bedSummary = summary
        updateBuildPlate()
    }

    private func polygonArea(_ points: [SIMD2<Float>]) -> Float {
        guard points.count >= 3 else { return 0 }
        return points.indices.reduce(0) { sum, index in
            let next = points[(index + 1) % points.count]
            return sum + points[index].x * next.y - next.x * points[index].y
        } * 0.5
    }

    private func updateBuildPlate() {
        if let plate = scene.rootNode.childNode(withName: "buildPlate", recursively: true) {
            let path = UIBezierPath()
            if let first = bedPolygon.first {
                path.move(to: CGPoint(x: CGFloat(first.x), y: CGFloat(first.y)))
                for point in bedPolygon.dropFirst() {
                    path.addLine(to: CGPoint(x: CGFloat(point.x), y: CGFloat(point.y)))
                }
                path.close()
            }
            let shape = SCNShape(path: path, extrusionDepth: 0.8)
            let plateMaterial = SCNMaterial()
            plateMaterial.diffuse.contents = UIColor(hex: 0x343B3D)
            plateMaterial.roughness.contents = 0.9
            shape.materials = [plateMaterial]
            plate.geometry = shape
            plate.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
            plate.position = SCNVector3(0, -0.55, 0)
        }

        for node in scene.rootNode.childNodes where
            node.name == "buildGrid" || node.name == "bedOutline" {
            node.removeFromParentNode()
        }

        let gridMaterial = SCNMaterial()
        gridMaterial.diffuse.contents = UIColor(hex: 0x687174)
        gridMaterial.emission.contents = UIColor(hex: 0x687174)
        gridMaterial.lightingModel = .constant

        var gridSegments: [(SCNVector3, SCNVector3)] = []
        let spacing: Float = 10

        // Clip each grid line to the actual printable polygon. This prevents
        // rectangular grid lines from appearing outside round/cut-corner beds.
        var x = ceil((-bedWidth / 2) / spacing) * spacing
        while x <= bedWidth / 2 {
            let crossings = polygonCrossings(vertical: true, at: x)
            if crossings.count >= 2 {
                for pair in stride(from: 0, to: crossings.count - 1, by: 2) {
                    gridSegments.append((
                        SCNVector3(x, 0.015, crossings[pair]),
                        SCNVector3(x, 0.015, crossings[pair + 1])
                    ))
                }
            }
            x += spacing
        }

        var z = ceil((-bedDepth / 2) / spacing) * spacing
        while z <= bedDepth / 2 {
            let crossings = polygonCrossings(vertical: false, at: z)
            if crossings.count >= 2 {
                for pair in stride(from: 0, to: crossings.count - 1, by: 2) {
                    gridSegments.append((
                        SCNVector3(crossings[pair], 0.015, z),
                        SCNVector3(crossings[pair + 1], 0.015, z)
                    ))
                }
            }
            z += spacing
        }
        if let grid = makeLineNode(segments: gridSegments, material: gridMaterial, name: "buildGrid") {
            scene.rootNode.addChildNode(grid)
        }

        let outlineMaterial = SCNMaterial()
        outlineMaterial.diffuse.contents = UIColor(hex: 0xB6C4C7)
        outlineMaterial.emission.contents = UIColor(hex: 0xB6C4C7)
        outlineMaterial.lightingModel = .constant
        var outlineSegments: [(SCNVector3, SCNVector3)] = []
        if bedPolygon.count > 1 {
            for index in bedPolygon.indices {
                let a = bedPolygon[index]
                let b = bedPolygon[(index + 1) % bedPolygon.count]
                outlineSegments.append((
                    SCNVector3(a.x, 0.02, a.y),
                    SCNVector3(b.x, 0.02, b.y)
                ))
            }
        }
        if let outline = makeLineNode(segments: outlineSegments, material: outlineMaterial, name: "bedOutline") {
            scene.rootNode.addChildNode(outline)
        }
        resetCamera()
    }

    private func polygonCrossings(vertical: Bool, at value: Float) -> [Float] {
        guard bedPolygon.count >= 3 else { return [] }
        var values: [Float] = []
        for index in bedPolygon.indices {
            let a = bedPolygon[index]
            let b = bedPolygon[(index + 1) % bedPolygon.count]
            if vertical {
                guard (a.x <= value && b.x > value) || (b.x <= value && a.x > value) else { continue }
                let t = (value - a.x) / (b.x - a.x)
                values.append(a.y + (b.y - a.y) * t)
            } else {
                guard (a.y <= value && b.y > value) || (b.y <= value && a.y > value) else { continue }
                let t = (value - a.y) / (b.y - a.y)
                values.append(a.x + (b.x - a.x) * t)
            }
        }
        return values.sorted()
    }

    private func makeLineNode(
        segments: [(SCNVector3, SCNVector3)],
        material: SCNMaterial,
        name: String
    ) -> SCNNode? {
        guard !segments.isEmpty else { return nil }

        // Orca's toolpath preview reads as a rounded extruded bead, not a row of
        // rectangular blocks. Build batched eight-sided tubes with smooth radial
        // normals so thousands of moves remain one SceneKit node per feature/layer.
        let sideCount = 8
        let isTravel = name.localizedCaseInsensitiveContains("travel")
        let radius: Float = isTravel ? 0.075 : 0.19
        let verticesPerSegment = sideCount * 2 + 2
        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var indices: [UInt32] = []
        vertices.reserveCapacity(segments.count * verticesPerSegment)
        normals.reserveCapacity(segments.count * verticesPerSegment)
        indices.reserveCapacity(segments.count * sideCount * 12)

        for (start, end) in segments {
            let delta = SIMD3<Float>(end.x - start.x, end.y - start.y, end.z - start.z)
            let length = simd_length(delta)
            guard length > 0.0001 else { continue }
            let axis = delta / length

            // Pick a reference vector that is not parallel to the move direction,
            // then construct a stable perpendicular basis for the circular bead.
            let reference = abs(axis.y) < 0.90
                ? SIMD3<Float>(0, 1, 0)
                : SIMD3<Float>(1, 0, 0)
            let basisU = simd_normalize(simd_cross(axis, reference))
            let basisV = simd_normalize(simd_cross(axis, basisU))
            let base = UInt32(vertices.count)

            for ring in 0..<2 {
                let center = ring == 0 ? start : end
                for side in 0..<sideCount {
                    let angle = Float(side) * 2 * .pi / Float(sideCount)
                    let radial = basisU * cos(angle) + basisV * sin(angle)
                    vertices.append(SCNVector3(
                        center.x + radial.x * radius,
                        center.y + radial.y * radius,
                        center.z + radial.z * radius
                    ))
                    normals.append(SCNVector3(radial.x, radial.y, radial.z))
                }
            }

            // Add two center vertices for flat end caps; the long surface remains round.
            vertices.append(start)
            normals.append(SCNVector3(-axis.x, -axis.y, -axis.z))
            vertices.append(end)
            normals.append(SCNVector3(axis.x, axis.y, axis.z))
            let startCap = base + UInt32(sideCount * 2)
            let endCap = startCap + 1

            for side in 0..<sideCount {
                let next = (side + 1) % sideCount
                let a = base + UInt32(side)
                let b = base + UInt32(next)
                let c = base + UInt32(sideCount + next)
                let d = base + UInt32(sideCount + side)

                // Two triangles for the curved tube wall and one for each end cap.
                indices.append(contentsOf: [a, b, c, a, c, d])
                indices.append(contentsOf: [startCap, b, a])
                indices.append(contentsOf: [endCap, d, c])
            }
        }

        guard !vertices.isEmpty else { return nil }
        let source = SCNGeometrySource(vertices: vertices)
        let normalSource = SCNGeometrySource(normals: normals)
        let indexData = indices.withUnsafeBufferPointer {
            Data(bytes: $0.baseAddress!, count: $0.count * MemoryLayout<UInt32>.size)
        }
        let element = SCNGeometryElement(
            data: indexData,
            primitiveType: .triangles,
            primitiveCount: indices.count / 3,
            bytesPerIndex: MemoryLayout<UInt32>.size
        )
        let geometry = SCNGeometry(sources: [source, normalSource], elements: [element])
        geometry.materials = [material]
        let node = SCNNode(geometry: geometry)
        node.name = name
        return node
    }

    func setActiveTab(_ tab: MainTab) {
        activeTab = tab
        // Preview remembers whether the user last chose the model or G-code view.
        // A model imported from Preview switches to the model view instead of remaining hidden
        // behind an older G-code import.
        updateSceneVisibility()
    }

    func showModelPreview() {
        previewShowsGCode = false
        updateSceneVisibility()
    }

    func showGCodePreview() {
        guard hasGCode else { return }
        previewShowsGCode = true
        updateSceneVisibility()
    }

    private func updateSceneVisibility() {
        let showToolpaths = activeTab == .preview && previewShowsGCode && hasGCode
        for object in objects { object.node.isHidden = showToolpaths }
    }

    func importModel(from url: URL) { importFiles(from: [url]) }

    func importFiles(from urls: [URL]) {
        let extensions = ["gcode", "gco", "gc"]
        for url in urls where extensions.contains(url.pathExtension.lowercased()) { importGCode(from: url) }
        importModels(from: urls.filter { !extensions.contains($0.pathExtension.lowercased()) })
    }

    func importModels(from urls: [URL]) {
        var imported = 0
        var failures: [String] = []
        for url in urls {
            do {
                try importOneModel(from: url)
                imported += 1
            } catch {
                failures.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if imported > 0 {
            statusMessage = failures.isEmpty ? nil : failures.joined(separator: "\n")
            statusIsWarning = false
            // Importing a mesh while Preview is active must make that mesh visible,
            // even when a G-code file was imported earlier in the same project.
            previewShowsGCode = false
            updateSceneVisibility()
            resetCamera()
        } else if !failures.isEmpty {
            statusMessage = failures.joined(separator: "\n")
            statusIsWarning = false
        }
    }

    private func importOneModel(from url: URL) throws {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }

        let data = try Data(contentsOf: url, options: [.mappedIfSafe])
        let mesh = url.pathExtension.lowercased() == "3mf"
            ? try ThreeMFReader.read(data)
            : try STLMeshReader.read(data)
        guard !mesh.vertices.isEmpty else { throw ViewportImportError.emptyModel }

        let vertexSource = SCNGeometrySource(vertices: mesh.vertices)
        let normalSource = SCNGeometrySource(normals: mesh.normals)
        let indices = (0..<UInt32(mesh.vertices.count)).map { $0 }
        let indexData = indices.withUnsafeBufferPointer {
            Data(bytes: $0.baseAddress!, count: $0.count * MemoryLayout<UInt32>.size)
        }
        let element = SCNGeometryElement(
            data: indexData,
            primitiveType: .triangles,
            primitiveCount: mesh.vertices.count / 3,
            bytesPerIndex: MemoryLayout<UInt32>.size
        )
        let geometry = SCNGeometry(sources: [vertexSource, normalSource], elements: [element])
        let material = SCNMaterial()
        material.diffuse.contents = UIColor(hex: 0xB8C4C8)
        material.metalness.contents = 0.08
        material.roughness.contents = 0.62
        material.lightingModel = .physicallyBased
        geometry.materials = [material]

        let node = SCNNode(geometry: geometry)
        node.name = UUID().uuidString
        // Spread newly imported files across the plate so multi-file imports do not
        // begin as one coincident stack; the user can still place them precisely.
        let slot = objects.count
        node.position.x = Float(slot % 4) * 12
        node.position.z = Float(slot / 4) * 12
        scene.rootNode.addChildNode(node)

        let object = ViewportObject(
            id: UUID(),
            name: url.deletingPathExtension().lastPathComponent,
            dimensionsText: String(format: "%.2f × %.2f × %.2f mm", mesh.sizeX, mesh.sizeY, mesh.sizeZ),
            node: node
        )
        objects.append(object)
        selectObject(object.id)
    }

    func selectObject(_ id: UUID) {
        selectedObjectID = id
        for object in objects {
            let isSelected = object.id == id
            object.node.geometry?.firstMaterial?.emission.contents =
                isSelected ? UIColor(hex: 0x244D48) : UIColor.black
            if !isSelected {
                object.node.childNodes.filter { $0.name?.hasPrefix("gizmo_") == true }.forEach { $0.removeFromParentNode() }
            }
        }
        refreshGizmos()
    }

    func setPosition(axis: TransformAxis, value: Float) {
        guard let node = selectedObject?.node, value.isFinite else { return }
        switch axis {
        case .x: node.position.x = value
        case .y: node.position.z = value
        case .z: node.position.y = value
        }
        transformRevision += 1
        refreshGizmos()
    }

    func setRotation(axis: TransformAxis, degrees: Float) {
        guard let node = selectedObject?.node, degrees.isFinite else { return }
        let radians = degrees * .pi / 180
        switch axis {
        case .x: node.eulerAngles.x = radians
        case .y: node.eulerAngles.z = radians
        case .z: node.eulerAngles.y = radians
        }
        transformRevision += 1
        refreshGizmos()
    }

    func setUniformScale(_ value: Float) {
        guard let node = selectedObject?.node, value.isFinite else { return }
        let scale = min(max(value, 0.05), 10)
        node.scale = SCNVector3(scale, scale, scale)
        transformRevision += 1
        refreshGizmos()
    }

    func centerSelected() {
        guard let node = selectedObject?.node else { return }
        node.position.x = 0
        node.position.z = 0
        transformRevision += 1
        refreshGizmos()
    }

    func resetSelectedTransform() {
        guard let node = selectedObject?.node else { return }
        node.position = SCNVector3Zero
        node.eulerAngles = SCNVector3Zero
        node.scale = SCNVector3(1, 1, 1)
        transformRevision += 1
        refreshGizmos()
    }

    func removeSelected() {
        guard let id = selectedObjectID else { return }
        removeObject(id)
    }

    func removeObject(_ id: UUID) {
        guard let index = objects.firstIndex(where: { $0.id == id }) else { return }
        objects[index].node.removeFromParentNode()
        objects.remove(at: index)
        if selectedObjectID == id {
            selectedObjectID = objects.indices.contains(index) ? objects[index].id : objects.last?.id
        }
        if let selectedObjectID {
            selectObject(selectedObjectID)
        } else {
            selectedObjectID = nil
        }
    }

    func removeAllModels() {
        for object in objects { object.node.removeFromParentNode() }
        objects.removeAll()
        selectedObjectID = nil
        statusMessage = nil
    }

    func removeModel() { removeAllModels() }

    func importGCode(from url: URL) {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        do {
            // The original C++ processor opens the file after the picker callback returns,
            // so retain a private app-cache copy with a stable path.
            let directory = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("OrcaPreview", isDirectory: true)
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let ext = url.pathExtension.isEmpty ? "gcode" : url.pathExtension
            let retainedURL = directory.appendingPathComponent("\(UUID().uuidString).\(ext)")
            try FileManager.default.copyItem(at: url, to: retainedURL)

            gcodeFileURL = retainedURL
            gcodeFileName = url.lastPathComponent
            gcodeLayerCount = 0
            visibleLayerMinimum = 0
            visibleLayer = 0
            gcodeEstimatedTimeSeconds = 0
            gcodeTimeModes = []
            gcodeTimeModeIndex = 0
            gcodeLegendItems = []
            gcodeViewMode = .lineType
            previewShowsGCode = true
            statusMessage = "Processing G-code with OrcaSlicer…"
            statusIsWarning = false
            updateSceneVisibility()
        } catch {
            statusMessage = error.localizedDescription
            statusIsWarning = false
        }
    }

    func setGCodeViewMode(_ mode: GCodeViewMode) {
        guard gcodeViewMode != mode else { return }
        gcodeViewMode = mode
        gcodeLegendItems = []
    }

    func toggleGCodeLegendItem(at index: Int) {
        guard gcodeLegendItems.indices.contains(index) else { return }
        var items = gcodeLegendItems
        let current = items[index]["visible"] as? Bool ?? true
        items[index]["visible"] = !current
        gcodeLegendItems = items
    }

    func updateGCodeLegend(_ items: [[String: Any]]) { gcodeLegendItems = items }

    func updateGCodeDisplaySettings(topLayerOnly: Bool, dimPreviousLayers: Bool, dimPreviousLayersBrightness: Double, translucentFilaments: Bool) {
        gcodeTopLayerOnly = topLayerOnly
        gcodeDimPreviousLayers = dimPreviousLayers
        gcodeDimPreviousLayersBrightness = min(0.99, max(0, dimPreviousLayersBrightness))
        gcodeTranslucentFilaments = translucentFilaments
    }

    func setGCodeTopLayerOnly(_ value: Bool) { gcodeTopLayerOnly = value }
    func setGCodeDimPreviousLayers(_ value: Bool) { gcodeDimPreviousLayers = value }
    func setGCodeDimPreviousLayersBrightness(_ value: Double) { gcodeDimPreviousLayersBrightness = min(0.99, max(0, value)) }
    func setGCodeTranslucentFilaments(_ value: Bool) { gcodeTranslucentFilaments = value }
    func setGCodeRealisticView(_ value: Bool) { gcodeRealisticView = value }
    func setGCodeTimeMode(_ index: Int) { gcodeTimeModeIndex = index }
    func updateGCodeLayerDetails(z: Double, timeSeconds: TimeInterval) {
        gcodeCurrentLayerZ = z
        gcodeCurrentLayerTimeSeconds = max(0, timeSeconds)
    }
    var formattedCurrentLayerTime: String {
        let total = Int(gcodeCurrentLayerTimeSeconds.rounded())
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
    func updateGCodeTimeModes(_ modes: [Int], selected: Int, estimatedTimeSeconds: TimeInterval) {
        gcodeTimeModes = modes
        gcodeTimeModeIndex = selected
        gcodeEstimatedTimeSeconds = max(0, estimatedTimeSeconds)
    }
    func selectPreviewCameraView(_ index: Int) { previewCameraViewIndex = index; previewCameraCommand += 1 }
    func fitPreviewCamera() { previewCameraViewIndex = -1; previewCameraCommand += 1 }

    func updateGCodePreview(layerCount: Int, moveCount: Int, visibleMoveMinimum: Int, visibleMoveMaximum: Int, legend: [[String: Any]], estimatedTimeSeconds: TimeInterval, currentElapsedSeconds: TimeInterval, error: String?) {
        gcodeLayerCount = max(0, layerCount)
        visibleLayerMinimum = 0
        visibleLayer = max(0, gcodeLayerCount - 1)
        gcodeMoveCount = max(0, moveCount)
        let lastMove = max(0, gcodeMoveCount - 1)
        self.visibleMoveMinimum = min(max(0, visibleMoveMinimum), lastMove)
        self.visibleMoveMaximum = min(max(self.visibleMoveMinimum, visibleMoveMaximum), lastMove)
        gcodeEstimatedTimeSeconds = max(0, estimatedTimeSeconds)
        gcodeElapsedSeconds = max(0, currentElapsedSeconds)
        gcodeLegendItems = legend
        if let error { statusMessage = error }
        else { statusMessage = nil }
        statusIsWarning = false
    }

    func showMoveRange(lower: Int, upper: Int) {
        guard gcodeMoveCount > 0 else { return }
        let maximum = gcodeMoveCount - 1
        let lowerValue = min(max(0, lower), maximum)
        let upperValue = min(max(0, upper), maximum)
        if lowerValue <= upperValue {
            visibleMoveMinimum = lowerValue
            visibleMoveMaximum = upperValue
        } else {
            visibleMoveMinimum = upperValue
            visibleMoveMaximum = lowerValue
        }
    }

    func updateGCodeMoveRange(lower: Int, upper: Int, elapsed: TimeInterval) {
        showMoveRange(lower: lower, upper: upper)
        gcodeElapsedSeconds = max(0, elapsed)
    }

    var formattedGCodeElapsedTime: String {
        let total = Int(gcodeElapsedSeconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        return hours > 0 ? "\(hours)h \(minutes)m" : (minutes > 0 ? "\(minutes)m \(seconds)s" : "\(seconds)s")
    }

    var formattedGCodeTime: String {
        let total = Int(gcodeEstimatedTimeSeconds.rounded())
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        return hours > 0 ? "\(hours)h \(minutes)m" : "\(minutes)m"
    }

    func showLayerRange(lower: Int, upper: Int) {
        guard gcodeLayerCount > 0 else { return }
        let maximum = gcodeLayerCount - 1
        let newLower = min(max(lower, 0), maximum)
        let newUpper = min(max(upper, 0), maximum)
        if newLower <= newUpper {
            visibleLayerMinimum = newLower
            visibleLayer = newUpper
        } else {
            visibleLayerMinimum = newUpper
            visibleLayer = newLower
        }
    }

    func showThroughLayer(_ index: Int) {
        showLayerRange(lower: 0, upper: index)
    }
    private var activeGizmoAxis: TransformAxis?
    private var activeGizmoTool: ViewportTool = .move
    private var activeGizmoStart: ViewportTransform?
    private var activeGizmoScaleStart = SCNVector3(1, 1, 1)

    // Same-file access is required because ViewportTool is intentionally file-scoped.
    fileprivate func setGizmoTool(_ tool: ViewportTool) {
        activeGizmoTool = tool
        refreshGizmos()
    }

    func selectSceneNode(_ node: SCNNode) {
        guard let object = objects.first(where: { candidate in
            var current: SCNNode? = node
            while let item = current {
                if item === candidate.node { return true }
                current = item.parent
            }
            return false
        }) else { return }
        selectObject(object.id)
    }

    func beginGizmoDrag(named name: String) {
        guard let object = selectedObject,
              let axisText = name.split(separator: "_").last,
              let axis = ["x": TransformAxis.x, "y": .y, "z": .z][String(axisText)] else { return }
        activeGizmoAxis = axis
        activeGizmoStart = selectedTransform
        activeGizmoScaleStart = object.node.scale
    }

    func updateGizmoDrag(delta: CGPoint) {
        guard let axis = activeGizmoAxis, let start = activeGizmoStart else { return }
        let amount = Float(delta.x - delta.y)
        switch activeGizmoTool {
        case .move:
            switch axis {
            case .x: setPosition(axis: .x, value: start.x + amount * 0.22)
            case .y: setPosition(axis: .y, value: start.y + amount * 0.22)
            case .z: setPosition(axis: .z, value: start.z + amount * 0.22)
            }
        case .rotate:
            switch axis {
            case .x: setRotation(axis: .x, degrees: start.rotationX + amount * 0.8)
            case .y: setRotation(axis: .y, degrees: start.rotationY + amount * 0.8)
            case .z: setRotation(axis: .z, degrees: start.rotationZ + amount * 0.8)
            }
        case .scale:
            guard let node = selectedObject?.node else { return }
            let factor = max(0.05, 1 + amount * 0.004)
            switch axis {
            case .x: node.scale.x = min(max(activeGizmoScaleStart.x * factor, 0.05), 10)
            case .y: node.scale.z = min(max(activeGizmoScaleStart.z * factor, 0.05), 10)
            case .z: node.scale.y = min(max(activeGizmoScaleStart.y * factor, 0.05), 10)
            }
            transformRevision += 1
        }
    }

    func endGizmoDrag() {
        activeGizmoAxis = nil
        activeGizmoStart = nil
    }

    private func refreshGizmos() {
        guard let object = selectedObject else { return }
        object.node.childNodes.filter { $0.name?.hasPrefix("gizmo_") == true }.forEach { $0.removeFromParentNode() }
        let colors: [TransformAxis: UIColor] = [
            .x: UIColor(hex: 0xE64B4B), .y: UIColor(hex: 0x4BAE65), .z: UIColor(hex: 0x4386E8)
        ]
        for (axis, color) in colors {
            let direction: SCNVector3
            switch axis {
            case .x: direction = SCNVector3(1, 0, 0)
            case .y: direction = SCNVector3(0, 0, 1)
            case .z: direction = SCNVector3(0, 1, 0)
            }
            switch activeGizmoTool {
            case .move, .scale:
                let shaft = SCNCylinder(radius: activeGizmoTool == .move ? 0.65 : 0.45, height: 34)
                shaft.radialSegmentCount = 10
                shaft.firstMaterial?.diffuse.contents = color
                shaft.firstMaterial?.emission.contents = color
                let handle = SCNNode(geometry: shaft)
                handle.name = "gizmo_\(activeGizmoTool.rawValue.lowercased())_\(axis)"
                handle.position = SCNVector3(direction.x * 19, direction.y * 19, direction.z * 19)
                if axis == .x { handle.eulerAngles.z = Float.pi / 2 }
                if axis == .y { handle.eulerAngles.x = Float.pi / 2 }
                if activeGizmoTool == .scale {
                    let cube = SCNBox(width: 5, height: 5, length: 5, chamferRadius: 0.7)
                    cube.firstMaterial?.diffuse.contents = color
                    let end = SCNNode(geometry: cube)
                    end.name = "gizmo_scale_\(axis)"
                    end.position = SCNVector3(direction.x * 38, direction.y * 38, direction.z * 38)
                    object.node.addChildNode(end)
                } else {
                    let cone = SCNCone(topRadius: 0, bottomRadius: 3.2, height: 8)
                    cone.firstMaterial?.diffuse.contents = color
                    let end = SCNNode(geometry: cone)
                    end.name = "gizmo_move_\(axis)"
                    end.position = SCNVector3(direction.x * 39, direction.y * 39, direction.z * 39)
                    if axis == .x { end.eulerAngles.z = -.pi / 2 }
                    if axis == .y { end.eulerAngles.x = .pi / 2 }
                    object.node.addChildNode(end)
                }
                object.node.addChildNode(handle)
            case .rotate:
                let ring = SCNTorus(ringRadius: 31, pipeRadius: 0.8)
                ring.ringSegmentCount = 64
                ring.firstMaterial?.diffuse.contents = color
                ring.firstMaterial?.emission.contents = color
                let node = SCNNode(geometry: ring)
                node.name = "gizmo_rotate_\(axis)"
                if axis == .x { node.eulerAngles.y = .pi / 2 }
                if axis == .y { node.eulerAngles.x = .pi / 2 }
                object.node.addChildNode(node)
            }
        }
    }

    private var cameraTarget = SCNVector3Zero

    func orbitCamera(delta: CGPoint) {
        let dx = cameraNode.position.x - cameraTarget.x
        let dy = cameraNode.position.y - cameraTarget.y
        let dz = cameraNode.position.z - cameraTarget.z
        let radius = max(1, sqrt(dx * dx + dy * dy + dz * dz))
        let yaw = atan2(dx, dz) - Float(delta.x) * 0.008
        var pitch = asin(max(-0.999, min(0.999, dy / radius))) + Float(delta.y) * 0.008
        pitch = min(max(pitch, -1.42), 1.42)
        let horizontal = radius * cos(pitch)
        cameraNode.position = SCNVector3(
            cameraTarget.x + horizontal * sin(yaw),
            cameraTarget.y + radius * sin(pitch),
            cameraTarget.z + horizontal * cos(yaw)
        )
        cameraNode.look(at: cameraTarget)
    }

    func panCamera(delta: CGPoint) {
        let dx = cameraNode.position.x - cameraTarget.x
        let dy = cameraNode.position.y - cameraTarget.y
        let dz = cameraNode.position.z - cameraTarget.z
        let distance = max(1, sqrt(dx * dx + dy * dy + dz * dz))
        let horizontal = max(0.001, sqrt(dx * dx + dz * dz))
        let right = SCNVector3(dz / horizontal, 0, -dx / horizontal)
        let forward = SCNVector3(-dx / distance, -dy / distance, -dz / distance)
        let up = SCNVector3(
            right.y * forward.z - right.z * forward.y,
            right.z * forward.x - right.x * forward.z,
            right.x * forward.y - right.y * forward.x
        )
        let units = distance * 0.0018
        let shift = SCNVector3(
            -right.x * Float(delta.x) * units + up.x * Float(delta.y) * units,
            -right.y * Float(delta.x) * units + up.y * Float(delta.y) * units,
            -right.z * Float(delta.x) * units + up.z * Float(delta.y) * units
        )
        cameraTarget = SCNVector3(cameraTarget.x + shift.x, cameraTarget.y + shift.y, cameraTarget.z + shift.z)
        cameraNode.position = SCNVector3(cameraNode.position.x + shift.x, cameraNode.position.y + shift.y, cameraNode.position.z + shift.z)
        cameraNode.look(at: cameraTarget)
    }

    func panCamera(horizontal: Float, vertical: Float) {
        cameraTarget.x += horizontal
        cameraTarget.z += vertical
        cameraNode.position.x += horizontal
        cameraNode.position.z += vertical
        cameraNode.look(at: cameraTarget)
    }

    func zoomCamera(by scrollDelta: CGFloat) {
        // Increase the response so discrete wheel notches are perceptible as well as trackpad deltas.
        let factor = exp(Float(scrollDelta) * 0.004)
        // Use scalar coordinates here; SCNVector3 is not a SIMD vector and
        // should not rely on platform-specific operator overloads.
        let dx = cameraNode.position.x - cameraTarget.x
        let dy = cameraNode.position.y - cameraTarget.y
        let dz = cameraNode.position.z - cameraTarget.z
        let currentDistance = sqrt(dx * dx + dy * dy + dz * dz)
        guard currentDistance.isFinite, currentDistance > 0 else { return }
        let nextDistance = min(max(currentDistance * factor, 65), 4000)
        let ratio = nextDistance / currentDistance
        cameraNode.position = SCNVector3(
            cameraTarget.x + dx * ratio,
            cameraTarget.y + dy * ratio,
            cameraTarget.z + dz * ratio
        )
    }

    func resetCamera() {
        let distance = max(300, max(bedWidth, bedDepth) * 1.55)
        cameraTarget = SCNVector3Zero
        cameraNode.position = SCNVector3(distance, distance * 0.9, distance * 1.2)
        cameraNode.eulerAngles = SCNVector3Zero
        cameraNode.look(at: cameraTarget)
    }

    private static func makeBaseScene() -> (scene: SCNScene, camera: SCNNode) {
        let scene = SCNScene()
        scene.background.contents = UIColor(hex: 0xE8E8E8)

        let plate = SCNBox(width: 220, height: 1, length: 220, chamferRadius: 0)
        let plateMaterial = SCNMaterial()
        plateMaterial.diffuse.contents = UIColor(hex: 0x343B3D)
        plateMaterial.roughness.contents = 0.9
        plate.materials = [plateMaterial]
        let plateNode = SCNNode(geometry: plate)
        plateNode.name = "buildPlate"
        plateNode.position = SCNVector3(0, -0.55, 0)
        scene.rootNode.addChildNode(plateNode)

        let gridMaterial = SCNMaterial()
        gridMaterial.diffuse.contents = UIColor(hex: 0x687174)
        gridMaterial.emission.contents = UIColor(hex: 0x687174)
        gridMaterial.lightingModel = .constant
        for coordinate in stride(from: -100, through: 100, by: 10) {
            let lineAcrossX = SCNBox(width: 220, height: 0.06, length: 0.06, chamferRadius: 0)
            lineAcrossX.materials = [gridMaterial]
            let xNode = SCNNode(geometry: lineAcrossX)
            xNode.name = "buildGrid"
            xNode.position = SCNVector3(0, 0.015, Float(coordinate))
            scene.rootNode.addChildNode(xNode)

            let lineAcrossZ = SCNBox(width: 0.06, height: 0.06, length: 220, chamferRadius: 0)
            lineAcrossZ.materials = [gridMaterial]
            let zNode = SCNNode(geometry: lineAcrossZ)
            zNode.name = "buildGrid"
            zNode.position = SCNVector3(Float(coordinate), 0.015, 0)
            scene.rootNode.addChildNode(zNode)
        }

        let camera = SCNNode()
        let cameraObject = SCNCamera()
        cameraObject.fieldOfView = 45
        cameraObject.zNear = 0.1
        cameraObject.zFar = 5000
        camera.camera = cameraObject
        camera.position = SCNVector3(280, 245, 330)
        camera.look(at: SCNVector3Zero)
        scene.rootNode.addChildNode(camera)

        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .omni
        keyLight.light?.intensity = 950
        keyLight.position = SCNVector3(0, 320, 180)
        scene.rootNode.addChildNode(keyLight)

        return (scene, camera)
    }
}

enum TransformAxis: Hashable { case x, y, z }

struct ViewportTransform {
    let x: Float
    let y: Float
    let z: Float
    let rotationX: Float
    let rotationY: Float
    let rotationZ: Float
    let scale: Float
}

struct ViewportObject: Identifiable {
    let id: UUID
    let name: String
    let dimensionsText: String
    let node: SCNNode
}

struct STLMesh {
    let vertices: [SCNVector3]
    let normals: [SCNVector3]
    let sizeX: Float
    let sizeY: Float
    let sizeZ: Float
}

private enum ViewportImportError: LocalizedError {
    case invalidSTL
    case emptyModel

    var errorDescription: String? {
        switch self {
        case .invalidSTL: return "This STL file could not be read."
        case .emptyModel: return "The STL file contains no triangles."
        }
    }
}

enum STLMeshReader {
    static func read(_ data: Data) throws -> STLMesh {
        let bytes = [UInt8](data)
        var rawTriangles: [[SIMD3<Float>]] = []

        if bytes.count >= 84 {
            let count = UInt32(bytes[80])
                | (UInt32(bytes[81]) << 8)
                | (UInt32(bytes[82]) << 16)
                | (UInt32(bytes[83]) << 24)
            let expected = 84 + Int(count) * 50
            if count > 0, expected == bytes.count {
                rawTriangles.reserveCapacity(Int(count))
                for triangle in 0..<Int(count) {
                    let start = 84 + triangle * 50 + 12
                    var points: [SIMD3<Float>] = []
                    for vertex in 0..<3 {
                        let offset = start + vertex * 12
                        points.append(SIMD3(
                            float(bytes, offset),
                            float(bytes, offset + 4),
                            float(bytes, offset + 8)
                        ))
                    }
                    rawTriangles.append(points)
                }
            }
        }

        if rawTriangles.isEmpty, let text = String(data: data, encoding: .utf8) {
            var points: [SIMD3<Float>] = []
            for line in text.split(whereSeparator: \.isNewline) {
                let parts = line.split(whereSeparator: \.isWhitespace)
                guard parts.count == 4, parts[0].lowercased() == "vertex",
                      let x = Float(parts[1]), let y = Float(parts[2]),
                      let z = Float(parts[3]) else { continue }
                points.append(SIMD3(x, y, z))
                if points.count == 3 {
                    rawTriangles.append(points)
                    points.removeAll(keepingCapacity: true)
                }
            }
        }

        guard !rawTriangles.isEmpty else { throw ViewportImportError.invalidSTL }

        return try makeMesh(rawTriangles)
    }

    static func makeMesh(_ rawTriangles: [[SIMD3<Float>]]) throws -> STLMesh {
        guard !rawTriangles.isEmpty else { throw ViewportImportError.emptyModel }
        var minV = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var maxV = SIMD3<Float>(repeating: -.greatestFiniteMagnitude)
        for triangle in rawTriangles {
            for p in triangle {
                minV = simd_min(minV, p)
                maxV = simd_max(maxV, p)
            }
        }
        let centerX = (minV.x + maxV.x) * 0.5
        let centerY = (minV.y + maxV.y) * 0.5
        let baseZ = minV.z

        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        vertices.reserveCapacity(rawTriangles.count * 3)
        normals.reserveCapacity(rawTriangles.count * 3)

        for triangle in rawTriangles {
            let converted = triangle.map { p in
                SCNVector3(p.x - centerX, p.z - baseZ, p.y - centerY)
            }
            let a = SIMD3<Float>(converted[0].x, converted[0].y, converted[0].z)
            let b = SIMD3<Float>(converted[1].x, converted[1].y, converted[1].z)
            let c = SIMD3<Float>(converted[2].x, converted[2].y, converted[2].z)
            let cross = simd_cross(b - a, c - a)
            let length = simd_length(cross)
            let n = length > 0 ? cross / length : SIMD3<Float>(0, 1, 0)
            let normal = SCNVector3(n.x, n.y, n.z)
            vertices.append(contentsOf: converted)
            normals.append(contentsOf: [normal, normal, normal])
        }

        return STLMesh(
            vertices: vertices,
            normals: normals,
            sizeX: maxV.x - minV.x,
            sizeY: maxV.y - minV.y,
            sizeZ: maxV.z - minV.z
        )
    }

    private static func float(_ bytes: [UInt8], _ offset: Int) -> Float {
        let bits = UInt32(bytes[offset])
            | (UInt32(bytes[offset + 1]) << 8)
            | (UInt32(bytes[offset + 2]) << 16)
            | (UInt32(bytes[offset + 3]) << 24)
        return Float(bitPattern: bits)
    }
}
