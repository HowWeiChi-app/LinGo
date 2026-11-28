import SwiftUI
import UIKit

// MARK: - App 色彩系統
// 全 App 只使用以下顏色:背景、三種文字（標題 / 內文 / 醒目）、卡片底與卡片邊框。
// 每個顏色都會依系統淺色/深色模式自動切換。

extension Color {

    // 依系統淺色/深色模式自動切換
    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { traitCollection in
            traitCollection.userInterfaceStyle == .dark
                ? UIColor(dark)
                : UIColor(light)
        })
    }

    // 背景
    static let appBackgroundLight = Color(hex: "#EBD5D5")
    static let appBackgroundDark  = Color(hex: "#9E7373")
    static let appBackground = Color(light: .appBackgroundLight, dark: .appBackgroundDark)

    // 標題 / 內文 / 醒目
    static let appTextTitleLight    = Color(hex: "#3D2A2E")
    static let appTextTitleDark     = Color(hex: "#FBF3F0")
    static let appTextTitle = Color(light: .appTextTitleLight, dark: .appTextTitleDark)

    static let appTextBodyLight     = Color(hex: "#5A4145")
    static let appTextBodyDark      = Color(hex: "#F3E7E3")
    static let appTextBody = Color(light: .appTextBodyLight, dark: .appTextBodyDark)

    static let appTextStrikingLight = Color(hex: "#A13D4A")
    static let appTextStrikingDark  = Color(hex: "#F5C97A")
    static let appTextStriking = Color(light: .appTextStrikingLight, dark: .appTextStrikingDark)
    static let appTextStrikingF = Color(light: .appTextStrikingDark, dark: .appTextStrikingLight)

    // 卡片(資料後方的底)
    static let appCardLight = Color(hex: "#CFAEAE")
    static let appCardDark  = Color(hex: "#876464")
    static let appCard = Color(light: .appCardLight, dark: .appCardDark)

    // 卡片邊框:淺色→微深灰邊,深色→微淺白邊
    static let appCardBorder = Color(
        light: Color.black.opacity(0.08),
        dark:  Color.white.opacity(0.16)
    )
}

// MARK: - Hex 顏色轉換

extension Color {

    init(hex: String) {

        let hex =
            hex.trimmingCharacters(
                in: CharacterSet.alphanumerics.inverted
            )

        var int: UInt64 = 0

        Scanner(string: hex)
            .scanHexInt64(&int)

        let a: UInt64
        let r: UInt64
        let g: UInt64
        let b: UInt64

        switch hex.count {

        case 3:
            (a, r, g, b) = (
                255,
                (int >> 8) * 17,
                (int >> 4 & 0xF) * 17,
                (int & 0xF) * 17
            )

        case 6:
            (a, r, g, b) = (
                255,
                int >> 16,
                int >> 8 & 0xFF,
                int & 0xFF
            )

        case 8:
            (a, r, g, b) = (
                int >> 24,
                int >> 16 & 0xFF,
                int >> 8 & 0xFF,
                int & 0xFF
            )

        default:
            (a, r, g, b) = (1, 1, 1, 1)
        }

        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}
