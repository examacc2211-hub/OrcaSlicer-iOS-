import Foundation

/// The view modes exposed by OrcaSlicer's original libvgcode renderer.
/// The case order mirrors Orca's Preview dropdown; the explicit mapping targets upstream EViewType.
enum GCodeViewMode: String, CaseIterable, Identifiable {
    case summary = "Summary"
    case lineType = "Line Type"
    case colorPrint = "Filament"
    case speed = "Speed"
    case actualSpeed = "Actual Speed"
    case acceleration = "Acceleration"
    case jerk = "Jerk"
    case layerHeight = "Layer Height"
    case lineWidth = "Line Width"
    case flow = "Flow"
    case actualFlow = "Actual Flow"
    case layerTime = "Layer Time"
    case layerTimeLog = "Layer Time (log)"
    case fanSpeed = "Fan Speed"
    case temperature = "Temperature"
    case pressureAdvance = "Pressure Advance"
    case tool = "Tool"

    var id: String { rawValue }
    var orcaViewTypeIndex: Int {
        switch self {
        case .summary: return 0
        case .lineType: return 1
        case .colorPrint: return 2
        case .speed: return 3
        case .actualSpeed: return 4
        case .layerHeight: return 5
        case .lineWidth: return 6
        case .flow: return 7
        case .actualFlow: return 8
        case .layerTime: return 9
        case .layerTimeLog: return 10
        case .fanSpeed: return 11
        case .temperature: return 12
        case .pressureAdvance: return 13
        case .acceleration: return 14
        case .jerk: return 15
        case .tool: return 16
        }
    }
}