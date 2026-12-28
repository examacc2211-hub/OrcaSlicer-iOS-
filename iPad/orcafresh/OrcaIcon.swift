import SwiftUI
import Combine
// PLACEHOLDER ICONS: each case maps to an official file at
// resources/images/<rawValue>.svg. SF Symbols stand in until the real images are added.
enum OrcaIcon: String, CaseIterable {
    case tabHome = "tab_home_active"
    case tabPrepare = "tab_3d_active"
    case tabPreview = "tab_preview_active"
    case tabDevice = "tab_monitor_active"
    case tabProject = "tab_auxiliary_active"
    case tabCalibration = "tab_calibration_active"
    case topbarFile = "topbar_file"
    case topbarDropdown = "topbar_dropdown"
    case topbarSave = "topbar_save"
    case topbarUndo = "topbar_undo"
    case topbarRedo = "topbar_redo"
    case calib = "calib_sf"
    case printer = "printer"
    case filament = "filament"
    case process = "process"
    case filamentAdd = "add_filament"
    case filamentDelete = "delete_filament"
    case filamentSync = "ams_fila_sync"
    case filamentSettings = "settings"
    case edit = "edit"
    case compare = "compare"
    case table = "table"
    case advanced = "advanced"

    var repoPath: String { "resources/images/\(rawValue).svg" }

    var placeholderSymbol: String {
        switch self {
        case .tabHome: return "house"
        case .tabPrepare: return "cube"
        case .tabPreview: return "eye"
        case .tabDevice: return "display"
        case .tabProject: return "folder"
        case .tabCalibration: return "scope"
        case .topbarFile: return "doc"
        case .topbarDropdown: return "chevron.down"
        case .topbarSave: return "square.and.arrow.down"
        case .topbarUndo: return "arrow.uturn.backward"
        case .topbarRedo: return "arrow.uturn.forward"
        case .calib: return "gauge"
        case .printer: return "printer"
        case .filament: return "circle.circle"
        case .process: return "slider.horizontal.3"
        case .filamentAdd: return "plus.circle"
        case .filamentDelete: return "minus.circle"
        case .filamentSync: return "arrow.triangle.2.circlepath"
        case .filamentSettings: return "gearshape"
        case .edit: return "pencil"
        case .compare: return "rectangle.split.2x1"
        case .table: return "tablecells"
        case .advanced: return "gearshape.2"
        }
    }
}

struct OrcaIconView: View {
    let icon: OrcaIcon
    var size: CGFloat = 16

    var body: some View {
        Image(systemName: icon.placeholderSymbol)
            .font(.system(size: size))
    }
}
