import Foundation

// Layout types of the Printer and Filament editors. The pages themselves are generated from
// Tab.cpp (TabPrinter / TabFilament) into PrinterSchema.swift and FilamentSchema.swift.

struct EditorOption {
    let key: String
    var label: String? = nil       // label override (e.g. "Target" / "Minimal" in a line)
    var fullWidth = false          // option.opt.full_width
    var isCode = false             // option.opt.is_code (G-code text)
    var height = 0                 // option.opt.height (lines of a multi-line field)
    var override = false           // filament "Setting Overrides": checkbox "use printer value"
}

enum EditorItem {
    case option(EditorOption)
    case line(label: String, tooltip: String, options: [EditorOption])
    case widget(String)            // special control built in code (bed shape, compatible printers, ...)
}

struct EditorGroup {
    let title: String
    let items: [EditorItem]
}

struct EditorPage: Identifiable {
    let title: String
    let groups: [EditorGroup]
    var id: String { title }
}
