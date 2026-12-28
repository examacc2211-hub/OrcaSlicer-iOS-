import Foundation
import Combine
enum PresetKind: String, CaseIterable {
    case machine, filament, process

    var title: String {
        switch self {
        case .machine: return "Printer"
        case .filament: return "Filament"
        case .process: return "Process"
        }
    }
}

struct Preset: Identifiable, Hashable {
    let kind: PresetKind
    let name: String
    let vendor: String       // empty for user presets
    let isSystem: Bool
    let own: PresetConfig    // only the keys written in this preset's own file

    var id: String { "\(kind.rawValue)|\(isSystem ? vendor : "user")|\(name)" }

    var inherits: String? {
        let s = own["inherits"]?.scalar ?? ""
        return s.isEmpty ? nil : s
    }

    // System base templates (e.g. fdm_process_common) have instantiation "false".
    var isInstantiable: Bool { own["instantiation"]?.scalar != "false" }

    static func == (a: Preset, b: Preset) -> Bool { a.id == b.id }
    func hash(into h: inout Hasher) { h.combine(id) }
}

struct ModelInfo: Identifiable {
    let vendor: String
    let name: String
    let modelId: String
    let nozzles: [String]
    let family: String
    let defaultMaterials: [String]
    var id: String { vendor + "|" + name }
}
