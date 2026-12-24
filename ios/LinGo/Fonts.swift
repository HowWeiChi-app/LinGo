import SwiftUI
import UIKit
import CoreText

/// The 字體 setting changes Chinese too, not only English: SF Rounded is paired with 圓體 (Yuanti TC), New York
/// with 宋體 (Songti TC) and Chalkboard SE with 手札 (HanziPen TC, formerly 翩翩體). The Chinese faces are Apple system fonts that
/// iOS downloads on demand, so nothing is bundled; until a download finishes (or with no network) the Chinese falls
/// back to 蘋方 and nothing breaks.
@MainActor @Observable
final class AppFont {
    static let shared = AppFont()

    struct Option {
        let name: String
        let design: UIFontDescriptor.SystemDesign
        let swiftDesign: Font.Design
        /// light / regular / bold PostScript names of the Chinese face, nil = 蘋方 (the system default)
        let cjk: [String]?
        let cjkName: String
        /// light / regular / bold PostScript names of an English face to use instead of the system design
        var latin: [String]? = nil
    }
    static let options: [Option] = [
        .init(name: "系統", design: .default, swiftDesign: .default, cjk: nil, cjkName: "蘋方"),
        // 手札（HanziPen TC，舊名翩翩體）has no light weight
        .init(name: "手札", design: .default, swiftDesign: .default,
              cjk: ["HanziPenTC-W3", "HanziPenTC-W3", "HanziPenTC-W5"], cjkName: "手札",
              latin: ["ChalkboardSE-Light", "ChalkboardSE-Regular", "ChalkboardSE-Bold"]),
        .init(name: "襯線", design: .serif, swiftDesign: .serif,
              cjk: ["STSongti-TC-Light", "STSongti-TC-Regular", "STSongti-TC-Bold"], cjkName: "宋體"),
        // there is no monospaced Chinese face; CJK glyphs are already fixed-width, so 蘋方 stays
        .init(name: "等寬", design: .monospaced, swiftDesign: .monospaced, cjk: nil, cjkName: "蘋方"),
        .init(name: "圓體", design: .rounded, swiftDesign: .rounded,
              cjk: ["STYuanti-TC-Light", "STYuanti-TC-Regular", "STYuanti-TC-Bold"], cjkName: "圓體"),
    ]


    /// bumped when a Chinese face finishes downloading, so every `Font.app` is rebuilt
    private(set) var version = 0
    private(set) var downloading: String?
    /// false while the Chinese face picked in 字體 is still being loaded at launch; the launch mask waits for it
    private(set) var ready = false
    private(set) var failed: String?
    @ObservationIgnored private var cache: [String: Font] = [:]
    @ObservationIgnored private var requested: Set<String> = []
    @ObservationIgnored private var readyCache: [Int: Bool] = [:]

    /// whether the current option's Chinese faces are on the device (cached; checked again after a download)
    private var cjkReady: Bool {
        let i = AppSettings.shared.fontStyle
        if let r = readyCache[i] { return r }
        let r = option.cjk.map { $0.allSatisfy(Self.installed) } ?? false
        readyCache[i] = r
        return r
    }

    var option: Option { Self.options[min(Self.options.count - 1, max(0, AppSettings.shared.fontStyle))] }

    /// 系統字級最大用到這一級（內文 23 pt，約 1.35 倍）；輔助使用的更大字級也停在這裡
    static let largestSize = DynamicTypeSize.xxxLarge
    private static var sizeTraits: UITraitCollection {
        let now = UIApplication.shared.preferredContentSizeCategory
        return UITraitCollection(preferredContentSizeCategory: now > .extraExtraExtraLarge ? .extraExtraExtraLarge : now)
    }

    static func installed(_ name: String) -> Bool { UIFont(name: name, size: 12) != nil }

    /// Downloads the current option's Chinese faces if iOS doesn't have them yet.
    func prepare() {
        guard let names = option.cjk, !names.allSatisfy(Self.installed) else { ready = true; return }
        let key = names.joined()
        guard !requested.contains(key) else { return }
        requested.insert(key)
        downloading = option.cjkName
        failed = nil
        let label = option.cjkName
        let descriptors = names.map { CTFontDescriptorCreateWithNameAndSize($0 as CFString, 0) } as CFArray
        CTFontDescriptorMatchFontDescriptorsWithProgressHandler(descriptors, nil) { state, progress in
            switch state {
            case .didFinish:
                Task { @MainActor in
                    let s = AppFont.shared
                    s.downloading = nil
                    s.ready = true
                    if !names.allSatisfy(Self.installed) { s.failed = label; s.requested.remove(key) }
                    s.cache = [:]; s.readyCache = [:]; s.version += 1
                    s.applyAppearance()
                }
            case .didFailWithError:
                Task { @MainActor in
                    let s = AppFont.shared
                    s.downloading = nil; s.failed = label; s.requested.remove(key)
                    s.ready = true
                }
            default: break
            }
            return true
        }
    }

    /// Called when the 字體 setting changes.
    func styleChanged() {
        cache = [:]
        readyCache = [:]
        version += 1
        prepare()
        applyAppearance()
    }

    /// The UIKit-drawn parts (navigation titles, segmented controls, bar buttons) get the
    /// same font and theme colours as the SwiftUI text. Alerts, menus and the date picker can't be restyled.
    func applyAppearance() {
        let a = Attrs(self)
        let nav = UINavigationBar.appearance()
        nav.largeTitleTextAttributes = [.font: a.large]
        nav.titleTextAttributes = [.font: a.inline]
        let seg = UISegmentedControl.appearance()
        seg.setTitleTextAttributes(a.segment(selected: false), for: .normal)
        seg.setTitleTextAttributes(a.segment(selected: true), for: .selected)
        seg.selectedSegmentTintColor = a.accent
        for state: UIControl.State in [.normal, .highlighted, .disabled] {
            UIBarButtonItem.appearance().setTitleTextAttributes([.font: a.body], for: state)
        }
        Task { @MainActor in self.refreshLiveViews(a) }
    }

    /// Appearance proxies only reach controls made later; restyle the ones already on screen.
    @MainActor private func refreshLiveViews(_ a: Attrs) {
        func visit(_ v: UIView) {
            if let s = v as? UISegmentedControl {
                s.setTitleTextAttributes(a.segment(selected: false), for: .normal)
                s.setTitleTextAttributes(a.segment(selected: true), for: .selected)
                s.selectedSegmentTintColor = a.accent
            } else if let n = v as? UINavigationBar {
                n.largeTitleTextAttributes = [.font: a.large]
                n.titleTextAttributes = [.font: a.inline]
                let std = n.standardAppearance
                std.largeTitleTextAttributes[.font] = a.large
                std.titleTextAttributes[.font] = a.inline
                n.standardAppearance = std
                if let edge = n.scrollEdgeAppearance {
                    edge.largeTitleTextAttributes[.font] = a.large
                    edge.titleTextAttributes[.font] = a.inline
                    n.scrollEdgeAppearance = edge
                }
                n.setNeedsLayout()
            }
            v.subviews.forEach(visit)
        }
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes { scene.windows.forEach(visit) }
    }

    private struct Attrs {
        let large, inline, body, segmentFont, segmentBold: UIFont
        let accent: UIColor
        init(_ f: AppFont) {
            large = f.uiFont(style: .largeTitle, size: nil, weight: .bold)
            inline = f.uiFont(style: .headline, size: nil, weight: .semibold)
            body = f.uiFont(style: .body, size: nil, weight: .regular)
            segmentFont = f.uiFont(style: .subheadline, size: nil, weight: .medium)
            segmentBold = f.uiFont(style: .subheadline, size: nil, weight: .semibold)
            accent = UIColor(AppSettings.shared.theme.accent)
        }
        func segment(selected: Bool) -> [NSAttributedString.Key: Any] {
            selected ? [.font: segmentBold, .foregroundColor: UIColor.white] : [.font: segmentFont, .foregroundColor: UIColor.label]
        }
    }

    // MARK: building fonts

    func font(_ style: Font.TextStyle?, size: CGFloat?, weight: Font.Weight?) -> Font {
        _ = version   // observed: rebuild after a download or a setting change
        let opt = option
        let w = weight ?? (style == .headline ? .semibold : .regular)
        // 系統 / 等寬, or the Chinese face isn't on the device yet: plain SwiftUI fonts (keep live Dynamic Type)
        guard opt.latin != nil || (opt.cjk != nil && cjkReady) else {
            if let style { return .system(style, design: opt.swiftDesign, weight: w) }
            return .system(size: size ?? 17, weight: w, design: opt.swiftDesign)
        }
        let key = "\(AppSettings.shared.fontStyle)|\(style.map { "\($0)" } ?? "-")|\(size ?? 0)|\(w)"
        if let f = cache[key] { return f }
        let f = Font(uiFont(style: style.map(Self.uiStyle), size: size, weight: Self.uiWeight(w)) as CTFont)
        cache[key] = f
        return f
    }

    func uiFont(style: UIFont.TextStyle?, size: CGFloat?, weight: UIFont.Weight) -> UIFont {
        let opt = option
        let pointSize = size ?? UIFont.preferredFont(forTextStyle: style ?? .body, compatibleWith: Self.sizeTraits).pointSize
        var base = UIFont.systemFont(ofSize: pointSize, weight: weight)
        if let d = base.fontDescriptor.withDesign(opt.design) { base = UIFont(descriptor: d, size: pointSize) }
        let i = weight >= .semibold ? 2 : weight <= .light ? 0 : 1
        if let latin = opt.latin, let f = UIFont(name: latin[i], size: pointSize) { base = f }
        guard let names = opt.cjk, cjkReady else { return base }
        return Self.cascade(base, names[i])
    }

    /// `base` for what it can draw, the Chinese face `name` for the rest.
    private static func cascade(_ base: UIFont, _ name: String) -> UIFont {
        // 翩翩體 has no 「・」; left to the system it becomes Japanese Mincho, and so does the Chinese after it
        let dot = UIFontDescriptor(fontAttributes: [
            .name: "HiraginoSans-W3",
            .init(rawValue: kCTFontCharacterSetAttribute as String): CharacterSet(charactersIn: "・"),
        ])
        // The Chinese faces (and Chalkboard SE) draw IPA letters (ə ɪ ɔ ˈ ˌ ː …) wrongly or not at all, so
        // phonetics came out unreadable. Send those characters to the system font, which has all of them.
        var ipaSet = CharacterSet(charactersIn: UnicodeScalar(0x0250)!...UnicodeScalar(0x036F)!)   // IPA ext., modifiers, combining marks
        ipaSet.formUnion(CharacterSet(charactersIn: UnicodeScalar(0x1D00)!...UnicodeScalar(0x1DBF)!))
        ipaSet.insert(charactersIn: "ɡæðŋθ")   // also used by the phonetics, but outside the ranges above
        let ipa = UIFont.systemFont(ofSize: base.pointSize).fontDescriptor.addingAttributes(
            [.init(rawValue: kCTFontCharacterSetAttribute as String): ipaSet])
        let desc = base.fontDescriptor.addingAttributes(
            [.cascadeList: [ipa, UIFontDescriptor(name: name, size: base.pointSize), dot]])
        return UIFont(descriptor: desc, size: base.pointSize)
    }

    private static func uiStyle(_ s: Font.TextStyle) -> UIFont.TextStyle {
        switch s {
        case .largeTitle: .largeTitle
        case .title: .title1
        case .title2: .title2
        case .title3: .title3
        case .headline: .headline
        case .subheadline: .subheadline
        case .callout: .callout
        case .footnote: .footnote
        case .caption: .caption1
        case .caption2: .caption2
        default: .body
        }
    }

    private static func uiWeight(_ w: Font.Weight) -> UIFont.Weight {
        switch w {
        case .ultraLight: .ultraLight
        case .thin: .thin
        case .light: .light
        case .medium: .medium
        case .semibold: .semibold
        case .bold: .bold
        case .heavy: .heavy
        case .black: .black
        default: .regular
        }
    }
}

extension Font {
    /// The app's font for a text style: the 字體 setting's English face plus the matching Chinese face.
    @MainActor static func app(_ style: Font.TextStyle, _ weight: Font.Weight? = nil) -> Font {
        AppFont.shared.font(style, size: nil, weight: weight)
    }
    @MainActor static func app(size: CGFloat, _ weight: Font.Weight? = nil) -> Font {
        AppFont.shared.font(nil, size: size, weight: weight ?? .regular)
    }
}

// MARK: search field

/// 搜尋框右側的常駐按鈕設定（未搜尋時顯示，搜尋時原地過渡成關閉鈕）
struct SearchAccessory {
    let icon: String
    var color: Color? = nil
    let label: String
    let action: () -> Void
}

/// The app's one search field: an outlined hard-shadow capsule in the app font, as the first row of a List, so it scrolls
/// with the page and never covers the title or the rows. It keeps its own focus, so every page animates it the same.
struct SearchRow<AccessoryMenu: View>: View {
    @Binding var text: String
    let prompt: String
    var inList: Bool = true
    var accessory: SearchAccessory? = nil
    var onSubmit: () -> Void = {}
    @ViewBuilder var accessoryMenu: () -> AccessoryMenu
    @FocusState private var focused: Bool
    @State private var active = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isActive: Bool { focused || !text.isEmpty }

    private var row: some View {
        HStack(spacing: 10) {
            field
            if accessory != nil || active {
                SearchCircleButton(
                    icon: active ? "xmark" : (accessory?.icon ?? "xmark"),
                    color: active ? nil : accessory?.color,
                    label: active ? "關閉搜尋" : (accessory?.label ?? "關閉搜尋")
                ) {
                    if active {
                        text = ""
                        focused = false
                    } else {
                        accessory?.action()
                    }
                }
                .overlay { accessoryMenu().allowsHitTesting(false) }
                .transition(.scale(scale: 0.72).combined(with: .opacity))
            }
        }
        .onChange(of: isActive, initial: true) { _, newValue in
            withAnimation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.14)) {
                active = newValue
            }
        }
    }

    var body: some View {
        if inList {
            Section {
                row
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
                    .listRowSeparator(.hidden)
            }
            .listSectionSpacing(12)
        } else {
            row
        }
    }

    private var field: some View {
        HStack(spacing: 8) {
            LIcon("magnifyingglass").foregroundStyle(.textSecondary)
            TextField(prompt, text: $text)
                .focused($focused)
                .submitLabel(.search)
                .onSubmit(onSubmit)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            // 框裡不放清除鈕：有字時右邊一定有關閉鈕，它就會清字
        }
        .font(.app(.body))
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, minHeight: 48)
        .contentShape(.capsule)
        .onTapGesture { focused = true }   // the text field is shorter than the capsule
        .outlinedHardShadow(radius: 24)
    }
}

/// 搜尋列旁與關閉鈕共用的 48×48 圓形墨線圖示按鈕（按下時下沉壓進硬陰影）
struct SearchCircleButton: View {
    let icon: String
    var color: Color? = nil
    let label: String
    /// 放在一列裡的小顆（每日新字的加減）用 36
    var size: CGFloat = 48
    let action: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            LIcon(icon)
                .font(.app(size < 48 ? .subheadline : .body, .medium))
                .foregroundStyle(color ?? Color.themeAccent)   // 按鈕的圖示一律主題色
                .contentTransition(.symbolEffect(.replace))
                .animation(reduceMotion ? nil : .spring(duration: 0.3, bounce: 0.14), value: icon)
                .frame(width: size, height: size)
        }
        .buttonStyle(CirclePressStyle(corner: size / 2))
        .accessibilityLabel(label)
    }
}

private struct CirclePressStyle: ButtonStyle {
    var corner: CGFloat = 24
    func makeBody(configuration: Configuration) -> some View {
        OutlinedPressBox(isPressed: configuration.isPressed, fill: Color.cardFill, corner: corner) {
            configuration.label
        }
        .dimWhenDisabled()
    }
}

extension SearchRow where AccessoryMenu == EmptyView {
    init(text: Binding<String>, prompt: String, inList: Bool = true, onSubmit: @escaping () -> Void = {}) {
        self.init(text: text, prompt: prompt, inList: inList, accessory: nil, onSubmit: onSubmit) { EmptyView() }
    }
}
