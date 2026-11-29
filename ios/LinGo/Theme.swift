import SwiftUI
import UIKit

// MARK: - App 色彩系統
// 全 App 只使用以下顏色:背景、三種文字（標題 / 內文 / 醒目）、卡片底與卡片邊框。
// 顏色由目前的主題色決定，並依淺色/深色模式自動切換。

/// 一套主題色。「玫瑰」是零記原本的配色，其餘和捲字 JuanGo 同名同色。
struct AppTheme: Identifiable {
    let id: String
    let name: String
    let background: Color
    let title: Color
    let body: Color
    let striking: Color
    /// 淺深相反的醒目色（和醒目色並排時用來區分）
    let strikingInverse: Color
    /// 放在醒目色色塊上的圖示
    let onStriking: Color
    let card: Color
    /// 主題格預覽用，固定淺色
    let swatch: Color
    let swatchAccent: Color

    static let rose = AppTheme(
        id: "rose", name: "玫瑰",
        background: Color(light: Color(hex: "#EBD5D5"), dark: Color(hex: "#9E7373")),
        title: Color(light: Color(hex: "#3D2A2E"), dark: Color(hex: "#FBF3F0")),
        body: Color(light: Color(hex: "#5A4145"), dark: Color(hex: "#F3E7E3")),
        striking: Color(light: Color(hex: "#A13D4A"), dark: Color(hex: "#F5C97A")),
        strikingInverse: Color(light: Color(hex: "#F5C97A"), dark: Color(hex: "#A13D4A")),
        onStriking: Color(light: .white, dark: Color(hex: "#3D2A2E")),
        card: Color(light: Color(hex: "#CFAEAE"), dark: Color(hex: "#876464")),
        swatch: Color(hex: "#EBD5D5"),
        swatchAccent: Color(hex: "#A13D4A")
    )

    static let all: [AppTheme] = [
        rose,
        AppTheme(id: "phoenix",  name: "鳳凰紅", accent: "#A3162E", paper: "#F8F2EA"),
        AppTheme(id: "amber",    name: "琥珀",   accent: "#B0661A", paper: "#F9F1E3"),
        AppTheme(id: "pine",     name: "松針",   accent: "#2F6B4F", paper: "#F1F3EA"),
        AppTheme(id: "ink",      name: "墨藍",   accent: "#24407A", paper: "#F1F1F0"),
        AppTheme(id: "plum",     name: "梅子",   accent: "#7A2C5C", paper: "#F7EFF0"),
        AppTheme(id: "graphite", name: "石墨",   accent: "#3B3A38", paper: "#F4F2EE"),
        AppTheme(id: "action",   name: "天空藍", accent: "#0066CC", paper: "#F5F5F7")
    ]
}

extension AppTheme {
    /// 由一個主色推出整套顏色；底色與卡片的色調算法和捲字相同。
    init(id: String, name: String, accent: String, paper: String) {
        let base = Color(hex: accent)
        var hue: CGFloat = 0, saturation: CGFloat = 0, brightness: CGFloat = 0, alpha: CGFloat = 0
        UIColor(base).getHue(&hue, saturation: &saturation, brightness: &brightness, alpha: &alpha)
        let k = min(1, saturation / 0.6)   // 灰色系（石墨）維持中性灰

        func tone(_ s: Double, _ b: Double) -> Color {
            Color(hue: Double(hue), saturation: s * Double(k), brightness: b)
        }

        self.init(
            id: id, name: name,
            background: Color(light: tone(0.07, 0.975), dark: tone(0.30, 0.20)),
            title: Color(light: tone(0.30, 0.20), dark: tone(0.03, 0.98)),
            body: Color(light: tone(0.25, 0.32), dark: tone(0.05, 0.92)),
            striking: Color(light: base, dark: base.mix(with: .white, by: 0.55)),
            strikingInverse: Color(light: base.mix(with: .white, by: 0.5), dark: base.mix(with: .white, by: 0.18)),
            onStriking: Color(light: .white, dark: tone(0.30, 0.20)),
            card: Color(light: tone(0.13, 0.915), dark: tone(0.30, 0.135)),
            swatch: Color(hex: paper),
            swatchAccent: base
        )
    }
}

/// 目前的主題色。畫面讀到下面的 Color.app… 時會跟著它更新。
@Observable final class ThemeStore {
    static let shared = ThemeStore()
    private static let storageKey = "appThemeID"

    var themeID: String = UserDefaults.standard.string(forKey: ThemeStore.storageKey) ?? AppTheme.rose.id {
        didSet { UserDefaults.standard.set(themeID, forKey: ThemeStore.storageKey) }
    }

    var theme: AppTheme { AppTheme.all.first { $0.id == themeID } ?? .rose }
}

/// 外觀：跟隨系統 / 淺色 / 深色
enum AppearanceMode: Int, CaseIterable {
    case system, light, dark

    static let storageKey = "appAppearance"

    static var current: AppearanceMode {
        AppearanceMode(rawValue: UserDefaults.standard.integer(forKey: storageKey)) ?? .system
    }

    var name: String {
        switch self {
        case .system: return "跟隨系統"
        case .light:  return "淺色"
        case .dark:   return "深色"
        }
    }

    var style: UIUserInterfaceStyle {
        switch self {
        case .system: return .unspecified
        case .light:  return .light
        case .dark:   return .dark
        }
    }

    /// 套到所有視窗（sheet 和選單跟著視窗走）
    static func apply() {
        for scene in UIApplication.shared.connectedScenes {
            (scene as? UIWindowScene)?.windows.forEach { $0.overrideUserInterfaceStyle = current.style }
        }
    }
}

extension Color {

    // 依淺色/深色模式自動切換
    init(light: Color, dark: Color) {
        self.init(uiColor: UIColor { traitCollection in
            traitCollection.userInterfaceStyle == .dark
                ? UIColor(dark)
                : UIColor(light)
        })
    }

    // 背景
    static var appBackground: Color { ThemeStore.shared.theme.background }

    // 標題 / 內文 / 醒目
    static var appTextTitle: Color { ThemeStore.shared.theme.title }
    static var appTextBody: Color { ThemeStore.shared.theme.body }
    static var appTextStriking: Color { ThemeStore.shared.theme.striking }
    static var appTextStrikingF: Color { ThemeStore.shared.theme.strikingInverse }
    static var appOnStriking: Color { ThemeStore.shared.theme.onStriking }

    // 卡片(資料後方的底)
    static var appCard: Color { ThemeStore.shared.theme.card }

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
