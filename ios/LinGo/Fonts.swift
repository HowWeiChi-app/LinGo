import SwiftUI
import UIKit
import CoreText

// MARK: - 字體選項

enum AppFontStyle: String, CaseIterable, Identifiable {
    case system    = "預設"
    case hannotate = "手札體"
    case songti    = "宋體"
    case hanzipen  = "翩翩體"
    case yuppy     = "雅痞體"

    /// AppStorage 共用的 key
    static let storageKey  = "appFontStyle"
    /// 字體下載完成後 +1，讓畫面重新計算字體
    static let revisionKey = "appFontRevision"

    var id: String { rawValue }

    /// iOS 系統字體家族名稱（nil = 系統預設）
    var familyName: String? {
        switch self {
        case .system:    return nil
        case .hannotate: return "Hannotate TC"
        case .songti:    return "Songti TC"
        case .hanzipen:  return "HanziPen TC"
        case .yuppy:     return "Yuppy TC"
        }
    }

    /// 該家族常見的 PostScript 名稱（冷啟動時 fontNames(forFamilyName:) 可能是空的，
    /// 改用 UIFont(name:) 直接問系統比較可靠）
    private var postScriptNames: [String] {
        switch self {
        case .system:
            return []
        case .hannotate:
            return ["HannotateTC-W5", "HannotateTC-W7"]
        case .songti:
            return ["STSongti-TC-Regular", "STSongti-TC-Bold", "STSongti-TC-Light", "STSongti-TC-Black"]
        case .hanzipen:
            return ["HanziPenTC-W3", "HanziPenTC-W5"]
        case .yuppy:
            return ["YuppyTC-Regular"]
        }
    }

    /// 依字重挑 PostScript 名稱（備援用）
    private func postScriptName(bold: Bool) -> String? {
        switch self {
        case .system:    return nil
        case .hannotate: return bold ? "HannotateTC-W7" : "HannotateTC-W5"
        case .songti:    return bold ? "STSongti-TC-Bold" : "STSongti-TC-Regular"
        case .hanzipen:  return bold ? "HanziPenTC-W5" : "HanziPenTC-W3"
        case .yuppy:     return "YuppyTC-Regular"   // 只有一種字重
        }
    }

    /// 字體目前能不能用（手札體 / 宋體 / 翩翩體 / 雅痞體可能尚未下載）
    var isAvailable: Bool {
        guard let familyName else { return true }
        if !UIFont.fontNames(forFamilyName: familyName).isEmpty { return true }
        return postScriptNames.contains { UIFont(name: $0, size: 12) != nil }
    }

    static var current: AppFontStyle {
        AppFontStyle(rawValue: UserDefaults.standard.string(forKey: storageKey) ?? "") ?? .system
    }

    // MARK: 字級 / 字重

    /// 與 iOS 預設動態字級下各文字樣式的大小一致
    private static func baseSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle:  return 34
        case .title:       return 28
        case .title2:      return 22
        case .title3:      return 20
        case .headline:    return 17
        case .body:        return 17
        case .callout:     return 16
        case .subheadline: return 15
        case .footnote:    return 13
        case .caption:     return 12
        case .caption2:    return 11
        @unknown default:  return 17
        }
    }

    /// 系統預設字重（headline 本來就是半粗體）
    private static func defaultWeight(_ style: Font.TextStyle) -> Font.Weight {
        style == .headline ? .semibold : .regular
    }

    private static let weightOrder: [Font.Weight] = [
        .ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black
    ]

    /// 「粗體文字」開啟時，字重往上加一階（regular → semibold、bold → heavy）
    private static func boldTextWeight(_ weight: Font.Weight) -> Font.Weight {
        let index = weightOrder.firstIndex(of: weight) ?? 3
        return weightOrder[min(max(index, 4) + 1, 7)]
    }

    // MARK: SwiftUI 字體

    /// 依文字樣式取字體
    /// - weight: nil = 使用該樣式的系統預設字重
    /// - legibility: 傳入 \.legibilityWeight（裝置的「粗體文字」設定）
    func font(_ textStyle: Font.TextStyle = .body,
              weight: Font.Weight? = nil,
              legibility: LegibilityWeight? = nil) -> Font {
        guard let familyName, isAvailable else {
            // 系統字體：字級與「粗體文字」都交給系統處理
            if let weight { return Font.system(textStyle).weight(weight) }
            return Font.system(textStyle)
        }

        var resolved = weight ?? Self.defaultWeight(textStyle)
        if legibility == .bold { resolved = Self.boldTextWeight(resolved) }

        return Font.custom(familyName, size: Self.baseSize(textStyle), relativeTo: textStyle)
            .weight(resolved)
    }

    /// 固定字級（對應原本的 .system(size:weight:design:)）
    func font(size: CGFloat,
              weight: Font.Weight = .regular,
              design: Font.Design = .default,
              legibility: LegibilityWeight? = nil) -> Font {
        guard let familyName, isAvailable else {
            return .system(size: size, weight: weight, design: design)
        }
        var resolved = weight
        if legibility == .bold { resolved = Self.boldTextWeight(resolved) }
        return Font.custom(familyName, fixedSize: size).weight(resolved)
    }

    /// 全域預設字體（body）；系統預設回傳 nil
    func baseFont(legibility: LegibilityWeight?) -> Font? {
        guard familyName != nil, isAvailable else { return nil }
        return font(.body, legibility: legibility)
    }

    // MARK: UIKit（導覽列標題 / 分段選擇器 / 分頁列）

    private static let uiWeightOrder: [UIFont.Weight] = [
        .ultraLight, .thin, .light, .regular, .medium, .semibold, .bold, .heavy, .black
    ]

    /// - scaled: 是否隨動態字級縮放（分頁列不縮放，避免標籤過大）
    func uiFont(textStyle: UIFont.TextStyle,
                size: CGFloat,
                weight: UIFont.Weight,
                scaled: Bool = true) -> UIFont {
        var resolved = weight
        if UIAccessibility.isBoldTextEnabled {
            let index = Self.uiWeightOrder.firstIndex(of: weight) ?? 3
            resolved = Self.uiWeightOrder[min(max(index, 4) + 1, 7)]
        }

        var base: UIFont
        if let familyName, isAvailable {
            let descriptor = UIFontDescriptor(fontAttributes: [
                .family: familyName,
                .traits: [UIFontDescriptor.TraitKey.weight: resolved.rawValue]
            ])
            base = UIFont(descriptor: descriptor, size: size)

            // 家族名稱比對失敗（冷啟動常見）→ 改用 PostScript 名稱
            if base.familyName != familyName,
               let ps = postScriptName(bold: resolved.rawValue >= UIFont.Weight.semibold.rawValue),
               let fallback = UIFont(name: ps, size: size) {
                base = fallback
            }
        } else {
            base = .systemFont(ofSize: size, weight: resolved)
        }

        return scaled ? UIFontMetrics(forTextStyle: textStyle).scaledFont(for: base) : base
    }

    private func segmentedAttributes(selected: Bool) -> [NSAttributedString.Key: Any] {
        [
            .font: uiFont(textStyle: .footnote, size: 13, weight: selected ? .semibold : .regular),
            .foregroundColor: UIColor(selected ? Color.appTextStriking : Color.appTextBody)
        ]
    }

    private func tabBarAttributes() -> [NSAttributedString.Key: Any] {
        // 只設字體，顏色交給 tint（選取色）與系統處理
        [.font: uiFont(textStyle: .caption2, size: 10, weight: .medium, scaled: false)]
    }

    /// 導覽列標題、分段選擇器（segmented Picker）、分頁列字體。
    /// appearance 只影響「之後建立」的元件，所以最後會再掃描目前畫面上已存在的元件，
    /// 直接套用，不必重開 App。
    func applyUIKitAppearance() {
        // 導覽列
        let nav = UINavigationBar.appearance()
        nav.tintColor = UIColor(Color.appTextStriking)
        nav.titleTextAttributes = [
            .font: uiFont(textStyle: .headline, size: 17, weight: .semibold)
        ]
        nav.largeTitleTextAttributes = [
            .font: uiFont(textStyle: .largeTitle, size: 34, weight: .bold)
        ]

        // 分段選擇器（setTitleTextAttributes 會整組取代，所以顏色也要一起設）
        let segmented = UISegmentedControl.appearance()
        segmented.selectedSegmentTintColor = UIColor(Color.appCard)
        segmented.backgroundColor = UIColor(Color.appBackground)
        segmented.setTitleTextAttributes(segmentedAttributes(selected: true), for: .selected)
        segmented.setTitleTextAttributes(segmentedAttributes(selected: false), for: .normal)

        // 分頁列
        let tabItem = UITabBarItem.appearance()
        let tabAttrs = tabBarAttributes()
        tabItem.setTitleTextAttributes(tabAttrs, for: .normal)
        tabItem.setTitleTextAttributes(tabAttrs, for: .selected)

        // 已經顯示在畫面上的元件：直接更新
        let style = self
        Task { @MainActor in style.refreshLiveViews() }
    }

    /// 掃描所有 window 的 view 階層，把字體直接套到已存在的 UIKit 元件
    @MainActor
    func refreshLiveViews() {
        let tabAttrs = tabBarAttributes()
        let selectedSeg = segmentedAttributes(selected: true)
        let normalSeg = segmentedAttributes(selected: false)
        let titleFont = uiFont(textStyle: .headline, size: 17, weight: .semibold)
        let largeTitleFont = uiFont(textStyle: .largeTitle, size: 34, weight: .bold)

        func visit(_ view: UIView) {
            if let tabBar = view as? UITabBar {
                tabBar.items?.forEach { item in
                    item.setTitleTextAttributes(tabAttrs, for: .normal)
                    item.setTitleTextAttributes(tabAttrs, for: .selected)
                }
            } else if let segmented = view as? UISegmentedControl {
                segmented.selectedSegmentTintColor = UIColor(Color.appCard)
                segmented.backgroundColor = UIColor(Color.appBackground)
                segmented.setTitleTextAttributes(selectedSeg, for: .selected)
                segmented.setTitleTextAttributes(normalSeg, for: .normal)
            } else if let navBar = view as? UINavigationBar {
                navBar.tintColor = UIColor(Color.appTextStriking)
                navBar.titleTextAttributes = [.font: titleFont]
                navBar.largeTitleTextAttributes = [.font: largeTitleFont]
            }
            view.subviews.forEach(visit)
        }

        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            windowScene.windows.forEach(visit)
        }
    }

    // MARK: 啟動時確保字體就緒

    /// 冷啟動 / 回到前景時呼叫：
    /// 若使用者選的字體還沒就緒，就向系統啟用它，完成後通知畫面重新套用。
    static func prepareOnLaunch() {
        let style = current
        guard style.familyName != nil, !style.isAvailable else { return }

        download(style) { success in
            guard success else { return }
            let defaults = UserDefaults.standard
            defaults.set(defaults.integer(forKey: revisionKey) + 1, forKey: revisionKey)
            style.applyUIKitAppearance()
        }
    }

    // MARK: 下載系統字體

    /// 手札體 / 宋體 / 翩翩體 / 雅痞體屬於 iOS 的「隨選下載」字體，尚未下載時向系統要求下載。
    static func download(_ style: AppFontStyle,
                         completion: @escaping @MainActor (Bool) -> Void) {
        guard let family = style.familyName, !style.isAvailable else {
            Task { @MainActor in completion(true) }
            return
        }

        let descriptor = CTFontDescriptorCreateWithAttributes(
            [kCTFontFamilyNameAttribute: family] as CFDictionary
        )

        CTFontDescriptorMatchFontDescriptorsWithProgressHandler(
            [descriptor] as CFArray, nil
        ) { state, _ in
            switch state {
            case .didFinish:
                Task { @MainActor in completion(style.isAvailable) }
                return true
            case .didFailWithError:
                Task { @MainActor in completion(false) }
                return true
            default:
                return true
            }
        }
    }
}

// MARK: - 全域字體（放在根視圖）

private struct AppFontEnvironmentModifier: ViewModifier {
    @AppStorage(AppFontStyle.storageKey)  private var raw = AppFontStyle.system.rawValue
    @AppStorage(AppFontStyle.revisionKey) private var revision = 0
    @Environment(\.legibilityWeight) private var legibility

    func body(content: Content) -> some View {
        let _ = revision
        content.environment(
            \.font,
            (AppFontStyle(rawValue: raw) ?? .system).baseFont(legibility: legibility)
        )
    }
}

// MARK: - 個別文字字體（取代 .font(...)）

private struct AppFontModifier: ViewModifier {
    @AppStorage(AppFontStyle.storageKey)  private var raw = AppFontStyle.system.rawValue
    @AppStorage(AppFontStyle.revisionKey) private var revision = 0
    @Environment(\.legibilityWeight) private var legibility

    enum Spec {
        case style(Font.TextStyle, Font.Weight?)
        case fixed(CGFloat, Font.Weight, Font.Design)
    }
    let spec: Spec

    func body(content: Content) -> some View {
        let _ = revision
        let style = AppFontStyle(rawValue: raw) ?? .system
        switch spec {
        case .style(let textStyle, let weight):
            content.font(style.font(textStyle, weight: weight, legibility: legibility))
        case .fixed(let size, let weight, let design):
            content.font(style.font(size: size, weight: weight, design: design, legibility: legibility))
        }
    }
}

extension View {
    /// 全域字體，放在根視圖
    func appFontEnvironment() -> some View {
        modifier(AppFontEnvironmentModifier())
    }

    /// 取代 .font(.headline) 這類寫法：Text("標題").appFont(.headline)
    func appFont(_ textStyle: Font.TextStyle, weight: Font.Weight? = nil) -> some View {
        modifier(AppFontModifier(spec: .style(textStyle, weight)))
    }

    /// 取代 .font(.system(size:weight:design:))
    func appFont(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> some View {
        modifier(AppFontModifier(spec: .fixed(size, weight, design)))
    }

    /// 讓 .font(.headline.weight(.bold)) 這類寫法在整批取代後仍能編譯（維持系統字體）
    @_disfavoredOverload
    func appFont(_ font: Font?) -> some View {
        self.font(font)
    }
}
