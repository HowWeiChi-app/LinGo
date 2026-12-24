// 從捲字 JuanGo 搬來的 Liquid Glass 元件：玻璃材質用系統的 glassEffect（折射、高光、深淺色、減少透明度都跟著系統），
// 形變、手指跟隨、震動和字體是自己寫的。用在全 App 的選單、確認框和工具列。

import SwiftUI

@MainActor enum LiquidHaptic {
    static func press() { if AppSettings.shared.haptics { UIImpactFeedbackGenerator(style: .light).impactOccurred() } }
    static func tick() { if AppSettings.shared.haptics { UISelectionFeedbackGenerator().selectionChanged() } }
}

// MARK: - 選單
// 工具列以外的選單（Components.swift 的 AppMenu）畫成這個面板：從按鈕長出來、沒有箭頭，用透明的全螢幕層呈現，
// 導覽列和 sheet 裡的按鈕也蓋得過去。座標一律是視窗座標。

@MainActor @Observable final class LiquidMenuModel {
    var side = 0                        // 1 選單在 source 下方、-1 在上方、0 蓋住 source 往下長
    var source: CGRect = .zero          // 按鈕在視窗上的位置
    var open = false
    var highlight: UUID?
    var panel: CGRect = .zero
    var closing = false
    var page = EdgeInsets()             // 自製工具列：頁面的安全區域
    var preview: UIImage?               // 長按的那一項：浮起來，選單固定在它旁邊（source 是它的位置）
    @ObservationIgnored var rows: [UUID: (frame: CGRect, perform: () -> Void)] = [:]

    private func row(at p: CGPoint) -> UUID? {
        guard open, panel.contains(p) else { return nil }
        return rows.first { $0.value.frame.contains(p) }?.key
    }

    func track(_ p: CGPoint) {
        let id = row(at: p)
        guard id != highlight else { return }
        highlight = id
        if id != nil { LiquidHaptic.tick() }
    }

    /// 手指放開：commit 是有滑動過（原地放開只是開選單，不能選到底下那一項）
    func release(at p: CGPoint, commit: Bool) {
        let id = row(at: p)
        highlight = nil
        if commit, let id, let row = rows[id] {
            LiquidHaptic.press()
            row.perform()
        }
    }
}

struct LiquidMenuPanel<Content: View>: View {
    let model: LiquidMenuModel
    let close: () -> Void
    var maxWidth: CGFloat = 260
    @ViewBuilder let content: () -> Content
    @State private var height: CGFloat = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { geo in
            let insets = geo.safeAreaInsets
            let screen = CGRect(x: 0, y: 0, width: geo.size.width + insets.leading + insets.trailing,
                                height: geo.size.height + insets.top + insets.bottom)
            let safe = CGRect(x: insets.leading, y: insets.top, width: geo.size.width, height: geo.size.height)
                .insetBy(dx: 12, dy: 8)
            let panel = frame(in: safe)
            ZStack(alignment: .topLeading) {
                Color.black.opacity(model.preview != nil && model.open ? 0.4 : 0.001)
                    .onTapGesture(perform: close)
                    .accessibilityLabel("關閉選單")
                if let preview = model.preview {
                    Image(uiImage: preview)
                        .clipShape(.rect(cornerRadius: 20))
                        .shadow(color: .black.opacity(model.open ? 0.35 : 0), radius: 18, y: 8)
                        .scaleEffect(model.open && !reduceMotion ? 1.03 : 1)
                        .offset(x: model.source.minX, y: model.source.minY)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
                glass(panel, scrolls: height > panel.height + 1)
            }
            .frame(width: screen.width, height: screen.height, alignment: .topLeading)
            .ignoresSafeArea()
            .onChange(of: panel, initial: true) { model.panel = panel }
        }
        .ignoresSafeArea(.keyboard)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { old, new in
            if old != new { close() }       // 旋轉、折疊時位置會錯，直接收起
        }
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, close)
    }

    /// 蓋住按鈕往下長；下面放不下就往上
    private func frame(in safe: CGRect) -> CGRect {
        let source = model.source
        let width = min(maxWidth, safe.width), h = min(height, safe.height)
        if model.side != 0 {
            let y = model.side > 0 ? min(source.maxY + 10, safe.maxY - h) : max(safe.minY, source.minY - 10 - h)
            return CGRect(x: min(max(source.midX - width / 2, safe.minX), safe.maxX - width), y: y, width: width, height: h)
        }
        if model.preview != nil {
            // 固定位置：項目下方、左緣對齊；下面放不下就在上方
            let below = source.maxY + 10 + h <= safe.maxY
            let y = below ? source.maxY + 10 : max(safe.minY, source.minY - 10 - h)
            return CGRect(x: min(max(source.minX, safe.minX), safe.maxX - width), y: y, width: width, height: h)
        }
        var x = source.midX > safe.midX ? source.maxX - width : source.minX
        var y = source.minY + h <= safe.maxY ? source.minY : source.maxY - h
        x = min(max(x, safe.minX), safe.maxX - width)
        y = min(max(y, safe.minY), safe.maxY - h)
        return CGRect(x: x, y: y, width: width, height: h)
    }

    private func glass(_ panel: CGRect, scrolls: Bool) -> some View {
        let open = model.open
        let down = panel.midY > model.source.midY
        // 有浮起的項目時，從貼著它的那個角長出來
        let seed = model.preview == nil ? model.source
            : CGRect(x: panel.minX, y: down ? panel.minY : panel.maxY - 44, width: 44, height: 44)
        let frame = open || reduceMotion ? panel : seed
        let corner = open ? 30 : min(30, min(seed.width, seed.height) / 2)
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        return ScrollView {
            content()
                .padding(.vertical, 8)
                .frame(width: panel.width, alignment: .leading)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { new in
                    let first = height == 0
                    withAnimation(first ? nil : .snappy) { height = new }
                    if first {
                        LiquidHaptic.press()
                        Task { withAnimation(.spring(duration: 0.42, bounce: 0.24)) { model.open = !model.closing } }
                    }
                }
        }
        // 選單長在導覽列旁邊時，系統會在捲動區頂端加一層模糊，蓋住前兩列
        .scrollEdgeEffectHidden(true, for: .all)
        .scrollDisabled(!scrolls)
        .frame(width: panel.width, height: max(panel.height, 1))
        .opacity(open ? 1 : 0)
        .blur(radius: open || reduceMotion ? 0 : 10)
        .scaleEffect(open || reduceMotion ? 1 : 0.7, anchor: down ? .top : .bottom)
        .frame(width: frame.width, height: frame.height, alignment: down ? .top : .bottom)
        .contentShape(shape)
        .outlinedHardShadow(radius: corner, fill: .cardFill)
        // 淡入淡出：縮回按鈕上的那塊玻璃不淡掉，會像放大鏡一樣蓋著按鈕直到收走
        .opacity(height == 0 || !open ? 0 : 1)
        // 打開後在選單裡滑動，放開時選手指下的那一項；內容要捲動時讓給捲動
        .highPriorityGesture(
            DragGesture(minimumDistance: 12, coordinateSpace: .global)
                .onChanged { model.track($0.location) }
                .onEnded { model.release(at: $0.location, commit: true) },
            including: scrolls ? .subviews : .all
        )
        .offset(x: frame.minX, y: frame.minY)
    }
}

// MARK: - 自製工具列

/// 一塊玻璃：收起時是按鈕，打開時同一塊長大成選單（系統工具列做不到的就是這個，所以工具列也自己畫）。
struct LiquidMorph<Closed: View, Items: View>: View {
    @Binding var open: Bool
    let model: LiquidMenuModel
    let size: CGSize                    // 收起時的大小
    let anchor: Alignment               // 從哪個角往外長
    var width: CGFloat = 260
    let maxHeight: CGFloat
    @ViewBuilder let closed: () -> Closed
    @ViewBuilder let items: () -> Items
    @State private var content: CGFloat = 0
    @State private var touch: CGPoint?              // 按著的位置（玻璃自己的座標）
    @State private var glow = UnitPoint.center
    @State private var since = Date.distantPast
    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var animation: Animation? { reduceMotion ? nil : .spring(duration: 0.42, bounce: 0.24) }

    var body: some View {
        let height = expanded ? min(content, maxHeight) : size.height
        let corner = expanded ? 30 : min(size.width, size.height) / 2
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        let pressed = touch != nil && !expanded && !reduceMotion
        ZStack(alignment: anchor) {
            ScrollView {
                VStack(alignment: .leading, spacing: 0, content: items)
                    .padding(.vertical, 8)
                    .frame(width: width, alignment: .leading)
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { content = $0 }
            }
            // 選單長在導覽列旁邊時，系統會在捲動區頂端加一層模糊，蓋住前兩列
            .scrollEdgeEffectHidden(true, for: .all)
            .scrollDisabled(content <= maxHeight)
            .frame(width: width, height: min(max(content, 1), maxHeight))
            .opacity(expanded ? 1 : 0)
            .blur(radius: expanded || reduceMotion ? 0 : 10)
            .scaleEffect(expanded || reduceMotion ? 1 : 0.7, anchor: anchor == .top ? .top : anchor == .topLeading ? .topLeading : .topTrailing)
            .allowsHitTesting(expanded)
            .accessibilityHidden(!expanded)
            closed()
                .frame(width: size.width, height: size.height)
                .opacity(expanded ? 0 : 1)
                .blur(radius: expanded && !reduceMotion ? 8 : 0)
                .allowsHitTesting(!expanded)
                .accessibilityHidden(expanded)
        }
        .frame(width: expanded ? width : size.width, height: height, alignment: anchor)
        .background(Color.cardFill)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(Color.inkOutline, lineWidth: 1.5)
                .allowsHitTesting(false)
        }
        .offset(x: pressed ? 1.5 : 0, y: pressed ? 2 : 0)
        .background {
            shape.fill(Color.inkShadow).offset(x: 1.5, y: 2)
        }
        .padding(.trailing, 1.5)
        .padding(.bottom, 2)
        .contentShape(shape)
        .animation(.snappy(duration: 0.12), value: pressed)
        .gesture(TouchDown { point in
            if let point {
                if touch == nil { since = .now }
                touch = point
                glow = UnitPoint(x: point.x / max(size.width, 1), y: point.y / max(size.height, 1))
            } else {
                // 輕點太快會看不到，至少亮一下
                let began = since
                Task {
                    try? await Task.sleep(for: .seconds(max(0, 0.18 - Date.now.timeIntervalSince(began))))
                    if since == began { touch = nil }
                }
            }
        })
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { model.panel = $0 }
        .highPriorityGesture(
            DragGesture(minimumDistance: 12, coordinateSpace: .global)
                .onChanged { model.track($0.location) }
                .onEnded { model.release(at: $0.location, commit: true) },
            including: expanded && content <= maxHeight ? .all : .subviews
        )
        .animation(animation, value: expanded)
        .onChange(of: open) { _, now in
            model.open = now
            model.highlight = nil
            if now {
                LiquidHaptic.press()
                let wasPressed = pressed
                touch = nil
                if wasPressed {
                    // 等 pressed 復原動畫（0.12s）完整彈回原位後再展開選單，長按或重按也不會互吃
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(150))
                        if open { expanded = true }
                    }
                } else {
                    expanded = true
                }
            } else {
                expanded = false
            }
        }
        .environment(\.appMenuModel, model)
        .environment(\.appMenuClose) { then in
            open = false
            if let then { Task { try? await Task.sleep(for: .milliseconds(300)); then() } }
        }
        .font(.app(.body))
        .foregroundStyle(.primary)
    }
}

/// 手指碰到就回報位置、離開回報 nil。SwiftUI 的手勢會被裡面的按鈕搶走，所以用 UIKit 的辨識器並行收。
private struct TouchDown: UIGestureRecognizerRepresentable {
    let change: (CGPoint?) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let g = UILongPressGestureRecognizer()
        g.minimumPressDuration = 0
        g.allowableMovement = .greatestFiniteMagnitude
        g.cancelsTouchesInView = false
        g.delegate = context.coordinator
        return g
    }

    func handleUIGestureRecognizerAction(_ g: UILongPressGestureRecognizer, context: Context) {
        switch g.state {
        case .began, .changed: change(context.converter.localLocation)
        default: change(nil)
        }
    }
}

/// 展開型按鈕的按壓回饋。不用 glassEffect 的 interactive：它放開時一定先縮回去，接著展開就像彈兩下。
/// 整塊膠囊的鼓起在 LiquidMorph；這裡是按到的那顆圖示再放大。
struct LiquidSwell: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.65 : 1)
            .animation(.snappy(duration: 0.12), value: configuration.isPressed)
    }
}

/// 點一下放開就打開；按住或往外滑也會打開，不放手滑到選項上再放開就選它。
/// 不在碰到的瞬間打開，按下的鼓起回饋才看得到。
struct LiquidPressSlide: ViewModifier {
    @Binding var open: Bool
    let model: LiquidMenuModel
    @State private var hold: Task<Void, Never>?
    @State private var moved = false

    func body(content: Content) -> some View {
        content.highPriorityGesture(
            DragGesture(minimumDistance: 0, coordinateSpace: .global)
                .onChanged { drag in
                    if hold == nil {
                        moved = false
                        hold = Task {
                            try? await Task.sleep(for: .milliseconds(250))
                            if !Task.isCancelled { open = true }
                        }
                    }
                    if hypot(drag.translation.width, drag.translation.height) > 12 { moved = true; open = true }
                    if moved { model.track(drag.location) }
                }
                .onEnded { drag in
                    hold?.cancel()
                    hold = nil
                    open = true
                    model.release(at: drag.location, commit: moved)
                }
        )
    }
}

/// 自製工具列上的一顆按鈕。`showsTitle` 為 true 時顯示文字（例如「加入 9 個」），寬度照文字算
struct OwnBarButton {
    let title: String
    let icon: String
    var showsTitle = false
    /// 新手導覽介紹到這顆按鈕時的 id
    var tour: String? = nil
    let action: () -> Void

    /// 這顆按鈕在膠囊裡的寬度：圖示固定 48，文字照 App 字體量
    var width: CGFloat {
        guard showsTitle else { return 48 }
        let font = AppFont.shared.uiFont(style: .headline, size: nil, weight: .semibold)
        return max(48, ceil((title as NSString).size(withAttributes: [.font: font]).width) + 32)
    }
}

extension View {
    /// 導覽列右側的按鈕換成自己畫的玻璃膠囊，最後一顆打開選單時整塊膠囊長成它。
    /// 返回鈕、標題、側滑返回仍是系統的。呼叫的頁面不要再放系統的右側按鈕。
    func ownBarItems<Items: View>(_ buttons: [OwnBarButton], menu: (title: String, icon: String)? = nil,
                                  menuFirst: Bool = false, back: Bool = true, @ViewBuilder items: @escaping () -> Items = { EmptyView() }) -> some View {
        modifier(OwnBarItems(buttons: buttons, menu: menu, menuFirst: menuFirst, back: back, items: items))
    }

    /// 推入子頁面時自動把系統左上角液態玻璃返回鈕換成 48×48 墨線硬陰影圓鈕（保留右滑返回手勢）
    func ownBackButton() -> some View {
        modifier(OwnBackButton())
    }

    /// 導覽列左上角（非 push 返回時）換成 48×48 墨線硬陰影圓鈕
    func ownLeadingButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        modifier(OwnLeadingButton(icon: icon, label: label, action: action))
    }
}

/// 頁面上有自製的關閉鈕：同頁的膠囊要讓出它那一格
private struct OwnLeadingKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) { value = value || nextValue() }
}

private struct OwnLeadingButton: ViewModifier {
    let icon: String
    let label: String
    let action: () -> Void
    @State private var hitRect: CGRect = .zero
    @State private var model = LiquidMenuModel()

    func body(content: Content) -> some View {
        content.onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { model.page = $0 }
        .preference(key: OwnLeadingKey.self, value: true)
        .background {
            AboveNavigationBar(hit: { hitRect }) { navTop in
                GeometryReader { geo in
                    let at = ownLeadingOffset(width: geo.size.width, page: model.page, navTop: navTop)
                    SearchCircleButton(icon: icon, label: label, action: action)
                        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { hitRect = $0 }
                        .offset(at)
                }
                .ignoresSafeArea()
            }
        }
    }
}

private struct OwnBackButton: ViewModifier {
    @Environment(\.dismiss) private var dismiss
    @State private var canPop = false
    @State private var hitRect: CGRect = .zero
    @State private var model = LiquidMenuModel()

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { model.page = $0 }
            // 一律藏：等量到「這頁是推進來的」才藏，第一次打開時系統的返回鈕會先閃出來。首頁本來就沒有返回鈕
            .navigationBarBackButtonHidden(true)
            .background {
                NavPopObserver { canPop = $0 }
                if canPop {
                    AboveNavigationBar(hit: { hitRect }) { navTop in
                        GeometryReader { geo in
                            let at = ownLeadingOffset(width: geo.size.width, page: model.page, navTop: navTop)
                            SearchCircleButton(icon: "chevron.left", label: "返回") { dismiss() }
                                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { hitRect = $0 }
                                .offset(at)
                        }
                        .ignoresSafeArea()
                    }
                }
            }
    }
}

private struct NavPopObserver: UIViewControllerRepresentable {
    var onChange: (Bool) -> Void

    func makeUIViewController(context: Context) -> Observer { Observer(onChange: onChange) }
    func updateUIViewController(_ vc: Observer, context: Context) {
        vc.onChange = onChange
        vc.report()
    }

    final class Observer: UIViewController {
        var onChange: (Bool) -> Void
        private var lastPushed: Bool?
        init(onChange: @escaping (Bool) -> Void) { self.onChange = onChange; super.init(nibName: nil, bundle: nil) }
        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            report()
        }
        override func viewWillAppear(_ animated: Bool) {
            super.viewWillAppear(animated)
            report()
        }
        func report() {
            guard let nav = navigationController else { return }
            // 看這一頁自己在堆疊的第幾層，不是看堆疊有幾頁：子頁開著時首頁也會重繪（例如剛登入），
            // 只看頁數的話首頁會長出返回鈕。已經不在堆疊裡（返回中，含右滑到一半）就維持原樣，按鈕留到頁面離開。
            var page: UIViewController = self
            while let p = page.parent, p !== nav { page = p }
            guard let index = nav.viewControllers.firstIndex(where: { $0 === page }) else { return }
            let pushed = index > 0
            if pushed {
                // 同步隱藏系統返回鈕，避免 push 過渡的第一幀閃出系統液態玻璃按鈕
                page.navigationItem.setHidesBackButton(true, animated: false)
                parent?.navigationItem.setHidesBackButton(true, animated: false)
                nav.interactivePopGestureRecognizer?.isEnabled = true
                nav.interactivePopGestureRecognizer?.delegate = nil
            }
            if pushed != lastPushed {
                lastPushed = pushed
                Task { @MainActor in onChange(pushed) }
            }
        }
    }
}

private struct OwnBarItems<Items: View>: ViewModifier {
    let buttons: [OwnBarButton]
    let menu: (title: String, icon: String)?
    let menuFirst: Bool
    let back: Bool
    let items: () -> Items
    @State private var open = false
    @State private var model = LiquidMenuModel()
    @State private var leading = false

    func body(content: Content) -> some View {
        // 系統導覽列蓋在頁面上面、會吃掉觸控，所以膠囊掛到導覽控制器的最上層
        // 頁面的安全區域放進 model：掛到導覽控制器上層的那份拿不到側欄那一邊，而且它得自己看得到變化，
        // 第一次出現時量到的值才不會漏掉
        content.onGeometryChange(for: EdgeInsets.self) { $0.safeAreaInsets } action: { model.page = $0 }
        .onPreferenceChange(OwnLeadingKey.self) { leading = $0 }
        .background {
            if !buttons.isEmpty || menu != nil {
                AboveNavigationBar(hit: { open ? nil : model.panel }) { bar(navTop: $0) }
            }
        }
    }

    private func bar(navTop: CGFloat) -> some View {
        GeometryReader { geo in
            let back = self.back || leading
            let insets = geo.safeAreaInsets
            let side = model.page.trailing > 60
            let width = geo.size.width + insets.leading + insets.trailing
            let height = geo.size.height + insets.top + insets.bottom
            let status = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first?.safeAreaInsets.top ?? 0
            // 跟為你精選同一套位置：Duo 直式靠左跟時間同高（有返回鈕就排在它右邊），側欄時在右欄
            let level = !side && width >= 600 && status > 60
            // 側欄時系統返回鈕佔掉右欄第一格，膠囊排在它下面；其餘直接對齊系統導覽列頂端
            let top: CGFloat = side ? (width < 600 ? 174 : 124) + (back ? 60 : 0) : level ? 24 : max(navTop + 2, 10)
            let count = buttons.count + (menu == nil ? 0 : 1)
            // 每顆的寬度：圖示 48，文字按鈕照文字算
            let widths = buttons.map(\.width) + (menu == nil ? [] : [48])
            let long = side ? CGFloat(count) * 48 + CGFloat(count - 1) * 4 : widths.reduce(0, +) + CGFloat(count - 1) * 4
            let size = side ? CGSize(width: widths.max() ?? 48, height: long) : CGSize(width: long, height: 48)
            let layout = side ? AnyLayout(VStackLayout(spacing: 4)) : AnyLayout(HStackLayout(spacing: 4))
            ZStack(alignment: .topLeading) {
                if open {
                    Color.black.opacity(0.001).onTapGesture { open = false }.accessibilityLabel("關閉選單")
                }
                LiquidMorph(open: $open, model: model, size: size, anchor: level ? .topLeading : .topTrailing,
                            maxHeight: height - top - max(24, model.page.bottom + 8)) {   // 長選單停在分頁列上方
                    layout {
                        if menuFirst { menuButton }
                        ForEach(buttons.indices, id: \.self) { i in
                            Button { LiquidHaptic.press(); buttons[i].action() } label: {
                                if buttons[i].showsTitle {
                                    Text(buttons[i].title).font(.app(.headline, .semibold)).lineLimit(1)
                                        .frame(width: buttons[i].width, height: 48).contentShape(Rectangle())
                                } else {
                                    icon(buttons[i].icon)
                                }
                            }
                            .accessibilityLabel(buttons[i].title)
                            .tourSpot(buttons[i].tour)
                        }
                        if !menuFirst { menuButton }
                    }
                    .buttonStyle(LiquidSwell())
                    .font(.app(.title3))
                    .foregroundStyle(Color.themeAccent)
                } items: { items() }
                .frame(width: level ? width : width - (side ? (open ? model.page.trailing : 22.5) : 16),
                       alignment: level ? .topLeading : .topTrailing)
                .offset(x: level ? (back ? 84 : 28) : 0, y: top)
                .animation(.spring(duration: 0.42, bounce: 0.24), value: open)
            }
            .frame(width: width, height: height, alignment: .topLeading)
            .ignoresSafeArea()
        }
    }

    @ViewBuilder private var menuButton: some View {
        if let menu {
            Button { open = true } label: { icon(menu.icon) }
                .modifier(LiquidPressSlide(open: $open, model: model))
                .accessibilityLabel(menu.title)
        }
    }

    private func icon(_ name: String) -> some View {
        LIcon(name).frame(width: 48, height: 48).contentShape(Rectangle())
    }
}

/// 返回／關閉鈕的位置。Duo 的左上角是標題，有側欄時放進側欄第一格（跟右上膠囊、分頁列同一條中線）
private func ownLeadingOffset(width: CGFloat, page: EdgeInsets, navTop: CGFloat) -> CGSize {
    page.trailing > 60
        ? CGSize(width: width - 72, height: width < 600 ? 174 : 124)
        : CGSize(width: 16, height: max(navTop + 2, 10))
}

/// 把 SwiftUI 內容放到導覽控制器最上層（導覽列之上）。`hit` 回傳可以點的範圍（window 座標），nil 表示整面都收。
private struct AboveNavigationBar<Content: View>: UIViewRepresentable {
    let hit: () -> CGRect?
    @ViewBuilder let content: (CGFloat) -> Content

    func makeUIView(context: Context) -> Anchor { Anchor() }

    func updateUIView(_ anchor: Anchor, context: Context) {
        // 深淺色看畫面目前的：分頁在背景時這裡不會更新，切回來會停在舊的顏色（捲字也是這段，尚未修）
        anchor.render = { navTop, scheme in
            AnyView(content(navTop).environment(\.colorScheme, scheme).environment(\.self, context.environment))
        }
        anchor.overlay.hit = hit
        anchor.refresh()
    }

    static func dismantleUIView(_ anchor: Anchor, coordinator: ()) { anchor.hide() }

    /// 留在頁面裡的空 view：頁面在畫面上時掛膠囊，離開時拿掉
    final class Anchor: UIView {
        let host = UIHostingController(rootView: AnyView(EmptyView()))
        let overlay = Overlay()
        var render: (CGFloat, ColorScheme) -> AnyView = { _, _ in AnyView(EmptyView()) }

        private var link: CADisplayLink?
        private var lastTop: CGFloat = -1
        private weak var page: UIViewController?
        private weak var navigation: UINavigationController?

        private var navTop: CGFloat {
            guard let nav = navigation else { return 0 }
            let barY = nav.navigationBar.frame.minY
            return barY > 0 ? barY : nav.view.safeAreaInsets.top
        }

        override init(frame: CGRect) {
            super.init(frame: frame)
            registerForTraitChanges([UITraitUserInterfaceStyle.self]) { (view: Anchor, _: UITraitCollection) in view.refresh() }
        }

        @available(*, unavailable) required init?(coder: NSCoder) { fatalError() }

        func refresh() {
            let t = navTop
            lastTop = t
            host.rootView = render(t, traitCollection.userInterfaceStyle == .dark ? .dark : .light)
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            let chain = window == nil ? [] : Array(sequence(first: self as UIResponder, next: \.next))
            guard let n = chain.firstIndex(where: { $0 is UINavigationController }),
                  let nav = chain[n] as? UINavigationController else { return hide() }
            navigation = nav
            page = chain[..<n].last { $0 is UIViewController } as? UIViewController
            refresh()
            host.view.backgroundColor = .clear
            host.view.frame = overlay.bounds
            host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            overlay.addSubview(host.view)
            overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            overlay.isUserInteractionEnabled = true
            let sliding = nav.transitionCoordinator != nil
            if overlay.superview == nil { overlay.alpha = sliding ? 1 : 0 }
            place()
            if link == nil {
                link = CADisplayLink(target: self, selector: #selector(place))
                link?.add(to: .main, forMode: .common)
            }
            UIView.animate(withDuration: 0.25, delay: 0, options: [.curveEaseInOut, .allowUserInteraction, .beginFromCurrentState]) {
                self.overlay.alpha = 1
            }
        }

        /// At rest the capsule sits above the navigation bar, which would otherwise take its touches. During a
        /// push, pop or swipe back it is part of the page itself, so it slides with that page and is covered by
        /// the page on top like everything else on it.
        @objc private func place() {
            guard let navigation else { return }
            let t = navTop
            if abs(t - lastTop) > 0.5 { refresh() }
            let home: UIView? = navigation.transitionCoordinator != nil ? page?.view : navigation.view
            guard let home, overlay.superview !== home else { return }
            UIView.performWithoutAnimation {
                overlay.frame = home.bounds
                home.addSubview(overlay)
                overlay.layoutIfNeeded()
            }
        }

        func hide() {
            link?.invalidate()
            link = nil
            overlay.isUserInteractionEnabled = false
            UIView.animate(withDuration: 0.2, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
                self.overlay.alpha = 0
            } completion: { done in
                if done { self.overlay.removeFromSuperview() }
            }
        }
    }

    final class Overlay: UIView {
        var hit: () -> CGRect? = { .zero }
        override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
            guard let rect = hit() else { return super.point(inside: point, with: event) }
            return rect.contains(convert(point, to: nil))
        }
    }
}

// MARK: - 進度提示

extension View {
    /// 置中的玻璃進度提示。progress 是（目前第幾個, 全部幾個），nil 時收起
    func liquidProgress(_ progress: (Int, Int)?, text: @escaping (Int, Int) -> String) -> some View {
        overlay {
            ZStack {
                if let progress {
                    Color.black.opacity(0.18).ignoresSafeArea().allowsHitTesting(false).transition(.opacity)
                    LiquidProgressCard(done: progress.0, total: progress.1, text: text(progress.0, progress.1))
                        .transition(.scale(scale: 1.12).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.35, bounce: 0.2), value: progress != nil)
        }
    }
}

private struct LiquidProgressCard: View {
    let done, total: Int
    let text: String

    var body: some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            Text(text).font(.app(.headline)).multilineTextAlignment(.center)
                .contentTransition(.numericText(value: Double(done)))
            if total > 1 {
                // done 是正在處理的那一個，做完的是前面的
                ProgressView(value: Double(max(done - 1, 0)), total: Double(total)).tint(.themeAccent)
            }
        }
        .padding(24)
        .frame(width: 240)
        .outlinedHardShadow(radius: 28, fill: .cardFill)
        .animation(.snappy, value: done)
        .accessibilityElement(children: .combine)
        .onChange(of: done) { LiquidHaptic.tick() }
    }
}

// MARK: - Sheet

extension View {
    /// 半高的 sheet 用不互動的玻璃：系統預設的玻璃一碰就亮起一團光、整張跟著伸縮回彈（鋪了不透明底色也一樣）。
    /// 全高的 sheet 沒有這個效果，不用加。
    /// 換掉玻璃後系統不再替 sheet 鋪底，沒有自己底色的內容會直接疊在後面的畫面上，所以這裡一起鋪 App 的底色。
    func calmSheet() -> some View {
        background(CalmSheet())
            .presentationBackground { ZStack { AppSettings.shared.theme.background; PaperGrainView() } }
    }
}

extension UISheetPresentationController {
    func calm() {
        guard #available(iOS 26.1, *) else { return }
        for detent in detents where detent.identifier != .large && detent.backgroundEffect == nil {
            let glass = UIGlassEffect(style: .regular)
            glass.isInteractive = false
            detent.backgroundEffect = glass
        }
    }
}

private struct CalmSheet: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { Hook() }
    func updateUIView(_ view: UIView, context: Context) { (view as? Hook)?.apply() }

    final class Hook: UIView {
        override init(frame: CGRect) { super.init(frame: frame); isUserInteractionEnabled = false }
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }
        override func didMoveToWindow() { super.didMoveToWindow(); apply() }
        // SwiftUI 換高度時會重建 detents，大小一變就再設一次
        override func layoutSubviews() { super.layoutSubviews(); apply() }

        func apply() {
            guard window != nil else { return }
            var next: UIResponder? = self
            while let r = next, !(r is UIViewController) { next = r.next }
            guard var vc = next as? UIViewController else { return }
            while let parent = vc.parent { vc = parent }
            guard vc.presentingViewController != nil else { return }
            vc.sheetPresentationController?.calm()
        }
    }
}
