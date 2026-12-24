import SwiftUI
import UIKit

// MARK: - Theme

struct AppTheme: Identifiable, Hashable {
    let id: String
    let name: String
    let accentHex: UInt32
    let bgHex: UInt32

    /// 深色模式把強調色往白色提亮的比例：全部主題在頁底與卡面上都要有 4.5:1 的對比
    /// （琥珀本來就夠亮；石墨本色最暗，要提得更多）。
    private var darkLift: CGFloat { id == "amber" ? 0.38 : (id == "graphite" ? 0.55 : 0.46) }
    /// In dark mode the accent is lifted towards white so it stays readable on the dark paper.
    var accent: Color {
        Color(UIColor { t in
            let base = UIColor(Color(hex: accentHex))
            return t.userInterfaceStyle == .dark ? base.mix(with: .white, by: darkLift) : base
        })
    }
    /// Swatch paper colour, only used to preview the theme in the theme picker.
    var swatch: Color { Color(hex: bgHex) }
    /// Page paper: a faint wash of the theme's own hue (light: almost white, dark: deep tinted night).
    var background: Color { Self.tones(for: self).background }
    /// Section surface: the same hue one step deeper than the page, so stacks read as pressed-in
    /// blocks of colour instead of white cards (light and dark both go darker).
    var section: Color { Self.tones(for: self).section }

    /// Built once per theme: a fresh dynamic UIColor on every access made SwiftUI see a "new" colour on each
    /// render and repaint every row background.
    @MainActor private static var toneCache: [String: (background: Color, section: Color)] = [:]
    @MainActor private static func tones(for t: AppTheme) -> (background: Color, section: Color) {
        if let c = toneCache[t.id] { return c }
        let c = (t.tone(light: (0.07, 0.975), dark: (0.30, 0.20)), t.tone(light: (0.13, 0.915), dark: (0.30, 0.135)))
        toneCache[t.id] = c
        return c
    }

    /// A colour with the accent's hue at the given saturation/brightness. Saturation is scaled by
    /// how colourful the accent is, so a grey theme (石墨) stays a neutral grey.
    private func tone(light: (s: CGFloat, b: CGFloat), dark: (s: CGFloat, b: CGFloat)) -> Color {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(Color(hex: accentHex)).getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        let k = min(1, s / 0.6)
        return Color(UIColor { t in
            let v = t.userInterfaceStyle == .dark ? dark : light
            return UIColor(hue: h, saturation: v.s * k, brightness: v.b, alpha: 1)
        })
    }

    /// 前七個和捲字 JuanGo 同名同色；「玫瑰」是零記原本的主色，留給已經選它的人。
    static let all: [AppTheme] = [
        .init(id: "phoenix", name: "鳳凰紅", accentHex: 0xA3162E, bgHex: 0xF8F2EA),
        .init(id: "amber", name: "琥珀", accentHex: 0x8E5010, bgHex: 0xF9F1E3),
        .init(id: "pine", name: "松針", accentHex: 0x2F6B4F, bgHex: 0xF1F3EA),
        .init(id: "ink", name: "墨藍", accentHex: 0x24407A, bgHex: 0xF1F1F0),
        .init(id: "plum", name: "梅子", accentHex: 0x7A2C5C, bgHex: 0xF7EFF0),
        .init(id: "graphite", name: "石墨", accentHex: 0x3B3A38, bgHex: 0xF4F2EE),
        .init(id: "action", name: "天空藍", accentHex: 0x0059B3, bgHex: 0xF5F5F7),
        .init(id: "rose", name: "玫瑰", accentHex: 0xA13D4A, bgHex: 0xEBD5D5),
    ]
}

extension UIColor {
    func mix(with other: UIColor, by t: CGFloat) -> UIColor {
        var (r1, g1, b1, a1, r2, g2, b2, a2): (CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0, 0, 0, 0, 0)
        getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        other.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return UIColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }
}

extension Color {
    init(hex: UInt32) {
        self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    /// Section / card surface of the current theme (one step deeper than the page background).
    static var cardFill: Color { AppSettings.shared.theme.section }
    /// 墨線描邊與硬邊位移陰影（淺色為深墨黑、深色模式改為柔和微亮外框＋深黑陰影，不刺眼）
    static let inkOutline = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor.white.withAlphaComponent(0.24) : UIColor.black.withAlphaComponent(0.82) })
    static let inkShadow = Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor.black.withAlphaComponent(0.72) : UIColor.black.withAlphaComponent(0.82) })
}

extension ShapeStyle where Self == Color {
    /// The current theme's accent. `Color.accentColor` only reflects the asset catalog
    /// colour inside presented screens, so views read the theme directly instead.
    static var themeAccent: Color { AppSettings.shared.theme.accent }
    /// 次要文字：系統的 secondaryLabel 在淺色卡面上只有約 3:1（測試者回報對比不足），淺色加深到 4.5:1 以上；深色本來就夠，沿用系統值。
    static var textSecondary: Color { Color(UIColor { $0.userInterfaceStyle == .dark ? .secondaryLabel : UIColor(red: 0x56 / 255, green: 0x56 / 255, blue: 0x5B / 255, alpha: 1) }) }
    /// 第三級文字（箭頭、佔位等）：淺色至少 3:1，深色略提亮。
    static var textTertiary: Color { Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(red: 235 / 255, green: 235 / 255, blue: 245 / 255, alpha: 0.46) : UIColor(red: 0x72 / 255, green: 0x72 / 255, blue: 0x7A / 255, alpha: 1) }) }
    /// Text on an accent fill: white on the deep light-mode accent, near-black on the pastel dark-mode one.
    static var onAccent: Color { Color(UIColor { $0.userInterfaceStyle == .dark ? UIColor(white: 0.08, alpha: 1) : .white }) }
}

extension Locale {
    /// The UI is Traditional Chinese regardless of the device language, so dates follow it too.
    static let zh = Locale(identifier: "zh-Hant-TW")
}

struct ThemeGrid: View {
    @Binding var selection: String
    /// Swatches: a paper square with the theme colour as a band along the bottom.
    /// The name is written in the paper colour, which stays readable when dark mode lightens the band.
    var body: some View {
        StackGrid(items: AppTheme.all, columns: 3, spacing: 10) { t in
                Button { selection = t.id } label: {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("Aa").font(.app(.title3, .bold)).foregroundStyle(t.accent)
                            .frame(maxWidth: .infinity, alignment: .leading).padding(10)
                        Spacer(minLength: 0)
                        HStack {
                            Text(t.name).font(.app(.caption, .bold)).foregroundStyle(t.swatch)
                            Spacer()
                            if selection == t.id { LIcon("checkmark").font(.app(.caption, .bold)).foregroundStyle(t.swatch) }
                        }
                        .padding(.horizontal, 10).frame(height: 28)
                    }
                    .frame(height: 76)
                    // 紙色和色帶畫在同一層：色帶另外當背景的話，外框裁切會把它的上緣兩角也切圓
                    .background(LinearGradient(stops: [.init(color: t.swatch, location: 48.0 / 76), .init(color: t.accent, location: 48.0 / 76)],
                                               startPoint: .top, endPoint: .bottom))
                    // 每張色票同一個圓角、同一圈墨線；選中的只加一圈主題色在外面，不改形狀
                    .clipShape(RoundedRectangle(cornerRadius: Radius.md + 7, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: Radius.md + 7, style: .continuous)
                        .strokeBorder(Color.inkOutline, lineWidth: 1.5))
                    .background { if selection == t.id { SwatchRing(color: t.accent) } }
                    .padding(3)
                }.buttonStyle(.press)
                .accessibilityAddTraits(selection == t.id ? .isSelected : [])
        }
    }
}

/// 選中的外圈：沿著色票同一條路徑往外描，1pt 的縫加 2pt 的圈。另畫一個半徑加大的超圓角不會和色票平行，轉角的縫會忽寬忽窄。
private struct SwatchRing: View {
    let color: Color
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Radius.md + 7, style: .continuous)
        ZStack {
            shape.stroke(color, lineWidth: 6)
            shape.stroke(.black, lineWidth: 2).blendMode(.destinationOut)
        }
        .compositingGroup()
    }
}
