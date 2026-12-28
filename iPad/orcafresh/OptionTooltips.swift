import Foundation
import Combine
// Option tooltips are read from Resources/option_tooltips.json ({"option_key": "text"}) when that
// file is present. Rows show an info button only for options that have an entry.
enum OptionTooltips {
    static let all: [String: String] = {
        guard let u = ProfileLocation.find(["Resources/option_tooltips.json", "option_tooltips.json"]),
              let d = try? Data(contentsOf: u),
              let o = try? JSONSerialization.jsonObject(with: d) as? [String: String] else { return [:] }
        return o
    }()
}
