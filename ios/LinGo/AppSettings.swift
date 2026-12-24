import SwiftUI

// MARK: - 外觀設定
// 屬性名稱和捲字 JuanGo 相同，搬過來的元件才不用改。鍵名是零記原本的，不能改（docs/專案架構.md）。

@Observable final class AppSettings {
    static let shared = AppSettings()
    @ObservationIgnored private let d = UserDefaults.standard

    /// 0 跟隨系統、1 淺色、2 深色
    var appearance: Int { didSet { d.set(appearance, forKey: "appAppearance") } }
    var themeID: String { didSet { d.set(themeID, forKey: "appThemeID") } }
    /// `AppFont.options` 的位置；存的是名稱
    var fontStyle: Int { didSet { d.set(AppFont.options[fontStyle].name, forKey: "appFontStyle") } }
    /// 選單和按鈕的震動；iPhone「設定 › 聲音與觸覺回饋」可以整個關掉
    let haptics = true

    /// 改版前的字體名稱對到現在的選項。翩翩體就是現在的「手札」；手札體改用它，雅痞體沒有對應，改回系統
    private static let oldFonts = ["預設": "系統", "翩翩體": "手札", "手札體": "手札", "宋體": "襯線", "雅痞體": "系統"]

    private init() {
        appearance = d.integer(forKey: "appAppearance")
        themeID = d.string(forKey: "appThemeID") ?? AppTheme.all[0].id
        let font = d.string(forKey: "appFontStyle") ?? ""
        fontStyle = AppFont.options.firstIndex { $0.name == Self.oldFonts[font] ?? font } ?? 0
    }

    var theme: AppTheme {
        if let t = cachedTheme, t.id == themeID { return t }
        let t = AppTheme.all.first { $0.id == themeID } ?? AppTheme.all[0]
        cachedTheme = t
        return t
    }
    @ObservationIgnored private var cachedTheme: AppTheme?
    var colorScheme: ColorScheme? { appearance == 1 ? .light : appearance == 2 ? .dark : nil }
    /// nil for 手札: any design here would swap its English face back to the system font (order = AppFont.options)
    var fontDesign: Font.Design? { [.default, nil, .serif, .monospaced, .rounded][min(4, max(0, fontStyle))] }
}
