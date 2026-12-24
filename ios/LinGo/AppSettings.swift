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
    /// 選單、按鈕和存檔的震動
    var haptics: Bool { didSet { d.set(haptics, forKey: "haptics") } }
    /// 看過開場和登入
    var welcomed: Bool { didSet { d.set(welcomed, forKey: "welcomed") } }
    /// 完成初始設定
    var onboarded: Bool { didSet { d.set(onboarded, forKey: "onboarded") } }

    /// 有歡迎畫面之前就在用的人：已經有帳本資料，不用再走一次
    func skipWelcome(hasData: Bool) {
        guard hasData, d.object(forKey: "onboarded") == nil else { return }
        welcomed = true
        onboarded = true
    }

    /// 改版前的字體名稱對到現在的選項。翩翩體就是現在的「手札」；手札體改用它，雅痞體沒有對應，改回系統
    private static let oldFonts = ["預設": "系統", "翩翩體": "手札", "手札體": "手札", "宋體": "襯線", "雅痞體": "系統"]

    private init() {
        appearance = d.integer(forKey: "appAppearance")
        haptics = d.object(forKey: "haptics") as? Bool ?? true
        welcomed = d.bool(forKey: "welcomed")
        onboarded = d.bool(forKey: "onboarded")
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
    /// 給可以切換外觀的視窗（設定）用：開著時改回「跟隨系統」，SwiftUI 不會清掉視窗上原本的深淺色，要直接指定系統目前的。
    /// 看螢幕的：切換的當下，場景回報的還是舊的
    var sheetScheme: ColorScheme {
        colorScheme ?? ((UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.traitCollection.userInterfaceStyle == .dark ? .dark : .light)
    }
    /// nil for 手札: any design here would swap its English face back to the system font (order = AppFont.options)
    var fontDesign: Font.Design? { [.default, nil, .serif, .monospaced, .rounded][min(4, max(0, fontStyle))] }
}
