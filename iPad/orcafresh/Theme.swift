import SwiftUI
#if canImport(UIKit)
import UIKit
import Combine
extension UIColor {
    convenience init(hex: UInt32) {
        self.init(red: CGFloat((hex >> 16) & 0xFF) / 255,
                  green: CGFloat((hex >> 8) & 0xFF) / 255,
                  blue: CGFloat(hex & 0xFF) / 255,
                  alpha: 1)
    }
}
#endif

extension Color {
    // Same idea as StateColor::darkModeColorFor: give the light color and the dark one comes from
    // the table in DarkColors.swift (unmapped colors stay unchanged, as in the source).
    // `dark:` overrides the table where the source sets a dark value explicitly or I adapted it.
    init(light: UInt32, dark: UInt32? = nil) {
        let d = dark ?? DarkColors.map[light] ?? light
        #if canImport(UIKit)
        self.init(UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(hex: d) : UIColor(hex: light)
        })
        #else
        self.init(red: Double((light >> 16) & 0xFF) / 255,
                  green: Double((light >> 8) & 0xFF) / 255,
                  blue: Double(light & 0xFF) / 255)
        #endif
    }
}

enum Theme {
    // BBLTopbar.cpp / Notebook.cpp
    static let accent = Color(light: 0x009688)
    static let topBar = Color(light: 0x3B4446)
    static let tabHover = Color(light: 0x6B6B6B)
    static let tabText = Color(light: 0xFEFEFE)
    // ChangeLightness(70) of the top bar color, approximated by scaling RGB to 70%
    static let tabBarBorder = Color(light: 0x293031, dark: 0x1F1F22)

    // Plater.cpp / ParamsPanel.cpp
    static let sidebarTitle = Color(light: 0xF1F1F1)
    static let sidebarContent = Color(light: 0xFFFFFF)
    static let activeText = Color(light: 0x000000)
    static let line = Color(light: 0xA6A9AA)
    // ADAPTED: (86,86,86) has no entry in the dark table; uses the "dimmed text" dark value
    static let inactiveText = Color(light: 0x565656, dark: 0x909090)

    // TabCtrl.cpp: normal tab text #262E30, unselected 0x6B6B6C, separator line
    static let tabCtrlText = Color(light: 0x262E30)
    static let tabCtrlDimmed = Color(light: 0x6B6B6C)
    static let separator = Color(light: 0xEEEEEE)
    static let inputBorder = Color(light: 0xDBDBDB)

    // AuiMgr.cpp: sash colors in both themes
    static let sash = Color(light: 0xD4D4D4, dark: 0x242428)

    // PLACEHOLDER (not verified): canvas colors
    static let canvas = Color(light: 0xE8E8E8)
    static let grid = Color(light: 0xB5B5B5, dark: 0x4D4D54)
}
