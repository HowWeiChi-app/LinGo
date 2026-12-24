import SwiftUI
import UIKit

/// The widest a column of content gets: iPhone Duo's inner screen is wider than this.
private let readableWidth: CGFloat = 640

/// Screen background with the theme tint; used by each tab's NavigationStack.
/// 輕量紙質磨砂紋理：程式啟動時生成一次 128×128 無縫微噪點圖並平鋪於底色上（不依賴 MetalToolchain）
struct PaperGrainView: View {
    @Environment(\.colorScheme) private var scheme

    private static let tile: UIImage = {
        let size = 128
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        var state: UInt64 = 0x5DEECE66D
        for i in 0..<(size * size) {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            let v = UInt8((state >> 56) & 0xFF)
            let p = i * 4
            pixels[p] = v
            pixels[p + 1] = v
            pixels[p + 2] = v
            pixels[p + 3] = 255
        }
        let provider = CGDataProvider(data: Data(pixels) as CFData)!
        let cg = CGImage(width: size, height: size, bitsPerComponent: 8, bitsPerPixel: 32,
                         bytesPerRow: size * 4, space: CGColorSpaceCreateDeviceRGB(),
                         bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                         provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)!
        return UIImage(cgImage: cg)
    }()

    var body: some View {
        Image(uiImage: Self.tile)
            .resizable(resizingMode: .tile)
            .blendMode(scheme == .dark ? .softLight : .multiply)
            .opacity(scheme == .dark ? 0.14 : 0.09)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}


/// On a wide window lists and scroll views keep their content in a centred column; the background still fills it.
struct ThemedBackground: ViewModifier {
    var insetsScrollContent = true
    /// the page's large title, to line it up with the column
    var title: String?
    /// 五個分頁的首頁：只有它們顯示分頁列，其他頁面一律收起來
    var tabRoot = false
    @Environment(AppSettings.self) private var settings
    @State private var width: CGFloat = 0
    /// 停在最上面：系統的頂部底色和細線不畫，捲動後才出現
    @State private var atTop = true
    @ViewBuilder private func page(_ content: Content) -> some View {
        if tabRoot { content } else { content.hidesTabBar() }
    }
    /// nil leaves the system's own margins (every ordinary iPhone width)
    private var margin: CGFloat? {
        insetsScrollContent && width > readableWidth + 40 ? (width - readableWidth) / 2 : nil
    }
    func body(content: Content) -> some View {
        page(content).scrollContentBackground(.hidden)
            .scrollEdgeEffectHidden(atTop, for: .top)
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top <= 4 } action: { _, top in atTop = top }
            .ownBackButton()
            .contentMargins(.horizontal, margin, for: .scrollContent)
            // 取整數：Duo 展開時量到的寬度會在 867 和 867.0000000000001 之間跳，原值拿來排版會無限重排
            .onGeometryChange(for: CGFloat.self) { $0.size.width.rounded() } action: { width = $0 }
            .background {
                ZStack {
                    settings.theme.background
                    PaperGrainView()
                }
                .ignoresSafeArea()
            }
            // the system's large title stays at the window's edge; in a centred column it moves in with the content
            .toolbar {
                if let title, let margin {
                    ToolbarItem(placement: .largeTitle) {
                        Text(title).font(.app(.largeTitle, .bold))
                            .accessibilityAddTraits(.isHeader)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.leading, max(0, margin - 20))
                    }
                }
            }
    }
}
/// On the iPhone Duo the status column and tab bar take the right side only. Open, the same room is left
/// on the left so a page is centred on the screen's middle (the hinge); and with no top inset there, the
/// page is held off the top edge. For screens that aren't one scroll view: a List or ScrollView that runs
/// under the side bar already centres its own margins. Nothing changes where the side insets are even (every other iPhone).
struct HingeCentered: ViewModifier {
    private nonisolated struct Edges: Equatable { var lean: CGFloat = 0, top: CGFloat = 0 }
    @State private var edges = Edges()
    func body(content: Content) -> some View {
        content
            .safeAreaPadding(.leading, edges.lean)
            .safeAreaPadding(.top, edges.top)
            .onGeometryChange(for: Edges.self) { g in
                let i = g.safeAreaInsets, side = i.trailing - i.leading
                guard side > 40 else { return Edges() }
                // the outer screen is too narrow to give the room up twice
                return Edges(lean: g.size.width > 600 ? side.rounded() : 0, top: max(0, 20 - i.top).rounded())
            } action: { edges = $0 }
    }
}

/// An inline title sits at the window's edge. On a wide window it's drawn in the content instead, level with
/// the column's edge. Goes on the page before `readableColumn()`.
struct ColumnTitle: ViewModifier {
    let title: String
    var subtitle = ""
    @Environment(\.horizontalSizeClass) private var sizeClass
    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            // drawn as a toolbar item: `navigationSubtitle` ignores the app's font
            .toolbar {
                if !subtitle.isEmpty, sizeClass != .regular {
                    ToolbarItem(placement: .subtitle) { Text(subtitle).font(.app(.caption)).foregroundStyle(.textSecondary) }
                }
            }
            .toolbar(removing: sizeClass == .regular ? .title : nil)
            .safeAreaInset(edge: .top, spacing: 8) {
                if sizeClass == .regular {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title).font(.app(.title2, .bold)).accessibilityAddTraits(.isHeader)
                        if !subtitle.isEmpty { Text(subtitle).font(.app(.subheadline)).foregroundStyle(.textSecondary) }
                    }
                    .padding(.horizontal, 20)
                    .frame(maxWidth: readableWidth, alignment: .leading)
                    .frame(maxWidth: .infinity)
                }
            }
    }
}

extension View {
    func columnTitle(_ title: String, subtitle: String = "") -> some View { modifier(ColumnTitle(title: title, subtitle: subtitle)) }

    func hingeCentered() -> some View { modifier(HingeCentered()) }

    /// 每一頁都要套：底色、返回鈕、收起分頁列都在這裡。分頁的首頁傳 `tabRoot: true`
    func themedBackground(insetsScrollContent: Bool = true, title: String? = nil, tabRoot: Bool = false) -> some View {
        modifier(ThemedBackground(insetsScrollContent: insetsScrollContent, title: title, tabRoot: tabRoot))
    }
    /// For screens that aren't one list: the whole screen becomes a centred column on a wide window.
    func readableColumn() -> some View { frame(maxWidth: readableWidth).frame(maxWidth: .infinity) }

    /// For a scroll view in a narrow column: cut at its top and bottom only, so a page or card sliding in
    /// sideways isn't sliced off at the column's hard edge.
    func clippedVertically() -> some View { scrollClipDisabled().mask { Rectangle().padding(.horizontal, -1000) } }
}


/// A short dissolve between tabs: a picture of the tab being left, laid under the tab bar, fades out over the new one.
/// A plain theme-coloured cover over the first screen while the Chinese face picked in 字體 loads, so the text doesn't
/// draw in 蘋方 and then jump. Gives up after a few seconds (no network on the first download) and fades out.
struct FontLoadingMask: View {
    @Environment(AppSettings.self) private var settings
    @State private var gone = false
    private var font: AppFont { .shared }

    var body: some View {
        ZStack {
            if !gone && !font.ready {
                settings.theme.background
                    .ignoresSafeArea()
                .transition(.opacity)
            }
        }
        .animation(.easeOut(duration: 0.35), value: font.ready)
        .animation(.easeOut(duration: 0.35), value: gone)
        .allowsHitTesting(!gone && !font.ready)
        .task {
            try? await Task.sleep(for: .seconds(4))
            gone = true
        }
    }
}

/// 離開中分頁的畫面截圖壓在分頁列下方，在新分頁上淡出（同零記 LinGo：整個畫面一起淡，只有分頁列不淡）。
@MainActor enum TabCrossfade {
    static func run() {
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        // UIKit has already picked the new tab but not drawn it: the whole tab container as it looks now,
        // not just the page, so the bars and buttons around the page fade with it
        guard let tabs = windows.lazy.compactMap({ find($0.rootViewController) }).first,
              let picture = tabs.view.snapshotView(afterScreenUpdates: false) else { return }
        picture.isUserInteractionEnabled = false
        picture.frame = tabs.view.bounds
        if let bar = tabs.view.subviews.first(where: { tabs.tabBar.isDescendant(of: $0) }) {
            tabs.view.insertSubview(picture, belowSubview: bar)
        } else {
            tabs.view.addSubview(picture)
        }
        UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseInOut, .allowUserInteraction]) {
            picture.alpha = 0
        } completion: { _ in picture.removeFromSuperview() }
    }

    private static func find(_ vc: UIViewController?) -> UITabBarController? {
        guard let vc else { return nil }
        if let t = vc as? UITabBarController { return t }
        for c in vc.children { if let t = find(c) { return t } }
        return nil
    }
}
