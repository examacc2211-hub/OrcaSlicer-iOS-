import SwiftUI
import Combine
// Editing foundation for every preset kind (printer, filament, process): a draft keeps only the
// changed keys over the preset's resolved configuration, and saves them as a user preset that
// inherits from the system preset. The future printer and filament pages are built on this.
final class PresetDraft: ObservableObject {
    let base: Preset
    private let resolvedConfig: PresetConfig
    @Published private(set) var changes: PresetConfig = [:]

    init(base: Preset, store: PresetStore) {
        self.base = base
        self.resolvedConfig = store.resolved(base)
    }

    func value(_ key: String) -> ConfigValue? { changes[key] ?? resolvedConfig[key] }

    func set(_ key: String, _ v: ConfigValue) {
        if resolvedConfig[key] == v { changes[key] = nil } else { changes[key] = v }
    }

    var isModified: Bool { !changes.isEmpty }

    func discard() { changes = [:] }

    @discardableResult
    func save(as name: String, store: PresetStore) throws -> Preset {
        try store.saveUser(kind: base.kind, name: name, base: base, changes: changes)
    }
}
