import SwiftUI
import UIKit

/// SwiftUI only hosts the original C++ libvgcode renderer inside its iPad workspace.
/// G-code parsing, toolpath construction, colours and rendering are handled by Orca's C++ core.
struct OrcaPreviewViewport: UIViewRepresentable {
    @ObservedObject var model: NativeViewportModel
    let fileURL: URL
    let isBambuMachine: Bool
    @Environment(\.colorScheme) private var colorScheme

    func makeCoordinator() -> Coordinator { Coordinator(model: model) }

    func makeUIView(context: Context) -> OrcaPreviewGLView {
        let view = OrcaPreviewGLView(frame: .zero)
        context.coordinator.attach(view, fileURL: fileURL, isBambuMachine: isBambuMachine, bedCoordinates: model.previewBedShapeCoordinates, isDark: colorScheme == .dark)
        return view
    }

    func updateUIView(_ view: OrcaPreviewGLView, context: Context) {
        context.coordinator.update(view, fileURL: fileURL, isBambuMachine: isBambuMachine, mode: model.gcodeViewMode, lowerLayer: model.visibleLayerMinimum, upperLayer: model.visibleLayer, cameraCommand: model.previewCameraCommand, cameraViewIndex: model.previewCameraViewIndex, timeModeIndex: model.gcodeTimeModeIndex, legend: model.gcodeLegendItems, lowerMove: model.visibleMoveMinimum, upperMove: model.visibleMoveMaximum, bedCoordinates: model.previewBedShapeCoordinates, isDark: colorScheme == .dark)
    }

    @MainActor
    final class Coordinator: NSObject {
        private let model: NativeViewportModel
        private var loadedPath: String?
        private var lastMode: GCodeViewMode?
        private var lastCameraCommand = 0
        private var lastTimeModeIndex = -1
        private var lastLayerDetailsIndex = -1
        private var loadedBambuMachine: Bool?
        private var lastBedCoordinates: [Double]?
        private weak var view: OrcaPreviewGLView?

        init(model: NativeViewportModel) { self.model = model }

        func attach(_ view: OrcaPreviewGLView, fileURL: URL, isBambuMachine: Bool, bedCoordinates: [Double], isDark: Bool) {
            self.view = view
            lastBedCoordinates = bedCoordinates
            view.setBedShapeCoordinates(bedCoordinates.map { NSNumber(value: $0) })
            view.setDarkAppearance(isDark)
            self.loadGCodeFile(view, fileURL: fileURL, isBambuMachine: isBambuMachine)
        }

        func update(_ view: OrcaPreviewGLView, fileURL: URL, isBambuMachine: Bool, mode: GCodeViewMode, lowerLayer: Int, upperLayer: Int, cameraCommand: Int, cameraViewIndex: Int, timeModeIndex: Int, legend: [[String: Any]], lowerMove: Int, upperMove: Int, bedCoordinates: [Double], isDark: Bool) {
            if lastBedCoordinates != bedCoordinates {
                lastBedCoordinates = bedCoordinates
                view.setBedShapeCoordinates(bedCoordinates.map { NSNumber(value: $0) })
            }
            view.setDarkAppearance(isDark)
            if loadedPath != fileURL.path || loadedBambuMachine != isBambuMachine {
                self.loadGCodeFile(view, fileURL: fileURL, isBambuMachine: isBambuMachine)
                return
            }
            if lastMode != mode {
                lastMode = mode
                view.setViewTypeIndex(mode.orcaViewTypeIndex)
                let items = view.legendItems().map { $0 as? [String: Any] ?? [:] }
                DispatchQueue.main.async { self.model.updateGCodeLegend(items) }
            }
            view.setLayerRangeMinimum(UInt(max(0, lowerLayer)), maximum: UInt(max(lowerLayer, upperLayer)))
            if upperLayer != lastLayerDetailsIndex {
                lastLayerDetailsIndex = upperLayer
                let details = view.layerDetails(for: UInt(max(0, upperLayer)))
                let z = details["z"]?.doubleValue ?? 0
                let time = details["time"]?.doubleValue ?? 0
                DispatchQueue.main.async { self.model.updateGCodeLayerDetails(z: z, timeSeconds: time) }
            }
            view.setMoveRangeMinimum(UInt(max(0, lowerMove)), maximum: UInt(max(lowerMove, upperMove)))
            let elapsed = view.currentElapsedSeconds
            DispatchQueue.main.async {
                self.model.updateGCodeMoveRange(lower: Int(view.visibleMoveMinimum), upper: Int(view.visibleMoveMaximum), elapsed: elapsed)
            }
            view.setTopLayerOnly(model.gcodeTopLayerOnly)
            view.setDimPreviousLayers(model.gcodeDimPreviousLayers)
            if abs(Double(view.dimPreviousLayersBrightness) - model.gcodeDimPreviousLayersBrightness) > 0.001 {
                view.setDimPreviousLayersBrightness(Float(model.gcodeDimPreviousLayersBrightness))
            }
            view.setTranslucentFilaments(model.gcodeTranslucentFilaments)
            view.setRealistic(model.gcodeRealisticView)
            if cameraCommand != lastCameraCommand {
                lastCameraCommand = cameraCommand
                if cameraViewIndex >= 0 { view.setCameraViewIndex(cameraViewIndex) }
                else { view.fitCamera() }
            }
            if timeModeIndex != lastTimeModeIndex {
                lastTimeModeIndex = timeModeIndex
                view.setTimeModeIndex(timeModeIndex)
                DispatchQueue.main.async {
                    self.model.updateGCodeTimeModes(view.availableTimeModeIndices().map { $0.intValue },
                                                     selected: view.timeModeIndex,
                                                     estimatedTimeSeconds: view.estimatedTimeSeconds)
                    let details = view.layerDetails(for: UInt(max(0, upperLayer)))
                    self.model.updateGCodeLayerDetails(z: details["z"]?.doubleValue ?? 0,
                                                       timeSeconds: details["time"]?.doubleValue ?? 0)
                }
            }
            for item in legend {
                guard let index = item["index"] as? Int,
                      let visible = item["visible"] as? Bool,
                      let kind = item["kind"] as? String else { continue }
                if kind == "role" { view.setExtrusionRoleVisible(visible, roleIndex: UInt(index)) }
                else { view.setOptionVisible(visible, optionIndex: UInt(index)) }
            }
        }

        private func loadGCodeFile(_ view: OrcaPreviewGLView, fileURL: URL, isBambuMachine: Bool) {
            loadedPath = fileURL.path
            loadedBambuMachine = isBambuMachine
            lastMode = model.gcodeViewMode
            if let lastBedCoordinates { view.setBedShapeCoordinates(lastBedCoordinates.map { NSNumber(value: $0) }) }
            view.loadGCode(atPath: fileURL.path, isBambuMachine: isBambuMachine, completion: { [weak self, weak view] (success: Bool, layerCount: UInt, errorMessage: String?) in
                guard let self, let view else { return }
                if success {
                    let preferredMode = GCodeViewMode.allCases.first { $0.orcaViewTypeIndex == Int(view.recommendedViewTypeIndex) } ?? .lineType
                    self.lastMode = preferredMode
                    self.model.setGCodeViewMode(preferredMode)
                    view.setViewTypeIndex(preferredMode.orcaViewTypeIndex)
                    view.setLayerRangeMinimum(0, maximum: layerCount > 0 ? layerCount - 1 : 0)
                    let moveCount = Int(view.moveCount)
                    let moveMinimum = Int(view.visibleMoveMinimum)
                    let moveMaximum = Int(view.visibleMoveMaximum)
                    self.model.updateGCodePreview(layerCount: Int(layerCount),
                                                  moveCount: moveCount,
                                                  visibleMoveMinimum: moveMinimum,
                                                  visibleMoveMaximum: moveMaximum,
                                                  legend: view.legendItems().map { $0 as? [String: Any] ?? [:] },
                                                  estimatedTimeSeconds: view.estimatedTimeSeconds,
                                                  currentElapsedSeconds: view.currentElapsedSeconds,
                                                  error: nil)
                    self.model.updateGCodeDisplaySettings(topLayerOnly: view.isTopLayerOnly,
                                                          dimPreviousLayers: view.isDimPreviousLayers,
                                                          dimPreviousLayersBrightness: Double(view.dimPreviousLayersBrightness),
                                                          translucentFilaments: view.isTranslucentFilaments)
                    self.model.updateGCodeTimeModes(view.availableTimeModeIndices().map { $0.intValue },
                                                     selected: view.timeModeIndex,
                                                     estimatedTimeSeconds: view.estimatedTimeSeconds)
                } else {
                    self.model.updateGCodePreview(layerCount: 0, moveCount: 0, visibleMoveMinimum: 0, visibleMoveMaximum: 0, legend: [], estimatedTimeSeconds: 0, currentElapsedSeconds: 0, error: errorMessage ?? "Orca G-code processing failed.")
                }
            })
        }
    }
}