import SwiftUI
import UIKit

// MARK: - Menus and pickers in the app font
// The system's menus and compact date picker can't use the app font, so a menu is a list of the app's own
// rows in a Liquid Glass panel (LiquidGlass.swift) that grows out of the button. From the toolbar it's the
// system's popover instead: only the system can turn the toolbar's own glass into the menu.

extension View {
    /// Long press for a pop-up of `AppMenuRow`s: the app's replacement for `.contextMenu`.
    func appContextMenu<Items: View>(onOpen: @escaping () -> Void = {}, @ViewBuilder items: @escaping () -> Items) -> some View {
        modifier(AppContextMenu(onOpen: onOpen, items: items))
    }
}

private struct AppContextMenu<Items: View>: ViewModifier {
    let onOpen: () -> Void
    let items: () -> Items
    @State private var open = false
    @State private var anchor = AppMenuAnchor()

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { anchor.item = $0 }
            .accessibilityAction(named: "更多選項") { anchor.touch = nil; onOpen(); open = true }
            .modifier(AppMenu(open: $open, anchor: anchor, atTouch: true, onOpen: onOpen, items: items))
    }
}

/// UIKit's long press: it cancels the tap underneath and leaves scrolling alone. The finger can go on
/// to slide onto a row of the menu and let go there.
private struct AppLongPress: UIGestureRecognizerRepresentable {
    var duration = 0.5
    let began: (CGPoint) -> Void
    let moved: (CGPoint) -> Void
    let ended: (CGPoint) -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let r = UILongPressGestureRecognizer()
        r.minimumPressDuration = duration
        return r
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        // not location(in: nil): on iPhone Duo's inner screen held upright that came back turned half way round
        let p = context.converter.location(in: .global)
        switch recognizer.state {
        case .began: began(p)
        case .changed: moved(p)
        case .ended: ended(p)
        default: break
        }
    }
}

/// Where the menu grows from, in window coordinates.
@MainActor private final class AppMenuAnchor {
    weak var view: UIView?
    var touch: CGPoint?
    /// the long-pressed item, in window coordinates
    var item: CGRect?
    /// nil when the view isn't where it looks (a toolbar button's label has no place of its own in the window)
    var frame: CGRect? {
        guard let view, view.window != nil, view.bounds.width > 0, view.bounds.height > 0 else { return nil }
        return view.convert(view.bounds, to: nil)
    }
}

/// Remembers where the window was last touched, without taking the touch from anyone.
private final class AppLastTouch: UIGestureRecognizer, UIGestureRecognizerDelegate {
    static var point = CGPoint.zero

    static func install() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes {
            for window in scene.windows where window.gestureRecognizers?.contains(where: { $0 is AppLastTouch }) != true {
                let r = AppLastTouch(target: nil, action: nil)
                r.cancelsTouchesInView = false
                r.delaysTouchesEnded = false
                r.delegate = r
                window.addGestureRecognizer(r)
            }
        }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if let t = touches.first { Self.point = t.location(in: nil) }
        state = .failed
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}

/// Whether the last touch was in a navigation bar or a toolbar, whatever the button's label is made of.
/// The side toolbar is only known by its glass's UIKit class name; if a later iOS renames it, the custom panel shows instead.
@MainActor private func appInToolbar(at point: CGPoint) -> Bool {
    let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
    var view = window?.hitTest(point, with: nil)
    while let v = view {
        if v is UINavigationBar || v is UIToolbar || (String(describing: type(of: v)).contains("GlassInteractionView") && v.bounds.height < 80) { return true }
        view = v.superview
    }
    return false
}

@MainActor private func appPicture(of rect: CGRect) -> UIImage? {
    guard let window = UIApplication.shared.connectedScenes.compactMap({ ($0 as? UIWindowScene)?.keyWindow }).first,
          rect.width > 0, rect.height > 0 else { return nil }
    return UIGraphicsImageRenderer(bounds: rect).image { _ in
        window.drawHierarchy(in: window.bounds, afterScreenUpdates: false)
    }
}

private struct AppMenuProbe: UIViewRepresentable {
    let anchor: AppMenuAnchor

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.isUserInteractionEnabled = false
        anchor.view = v
        return v
    }

    func updateUIView(_ v: UIView, context: Context) { anchor.view = v }
}

/// What to do once a menu or an alert is gone.
@MainActor private final class AppAfterClose {
    var then: (() -> Void)?
}

/// Shows the menu's panel over everything, growing out of the view this is on (or out of the finger).
private struct OptionalGesture<G: UIGestureRecognizerRepresentable>: ViewModifier {
    var on: Bool
    var g: G
    @ViewBuilder func body(content: Content) -> some View {
        if on { content.gesture(g) } else { content }
    }
}

extension View {
    /// 不用長按，由程式開關的選單（教學用）
    func appMenuOpen<Items: View>(_ open: Binding<Bool>, width: CGFloat = 260, side: Int = 1, @ViewBuilder items: @escaping () -> Items) -> some View {
        modifier(AppMenu(open: open, gesture: false, side: side, width: width, items: items))
    }
}

private struct AppMenu<Items: View>: ViewModifier {
    @Binding var open: Bool
    var gesture = true
    var side = 0
    var anchor: AppMenuAnchor? = nil
    var atTouch = false
    var width: CGFloat = 260
    var centered = false
    var onOpen: () -> Void = {}
    let items: () -> Items
    @State private var own = AppMenuAnchor()
    @State private var model = LiquidMenuModel()
    @State private var cover = false
    @State private var system = false
    @State private var after = AppAfterClose()
    @State private var moved = false
    @State private var start = CGPoint.zero
    /// 彈出視窗和全螢幕蓋層只在選單開著時才掛上：一頁 60 列各帶一組，每次有 sheet 開關都要跟著重算，關掉後會卡一下
    @State private var attached = false

    private var place: AppMenuAnchor { anchor ?? own }

    func body(content: Content) -> some View {
        content
            .background(AppMenuProbe(anchor: place))
            .onAppear { AppLastTouch.install() }
            .modifier(OptionalGesture(on: gesture, g: AppLongPress(duration: atTouch ? 0.5 : 0.25) { p in
                start = p
                moved = false
                place.touch = p
                if atTouch, AppSettings.shared.haptics { UIImpactFeedbackGenerator(style: .medium).impactOccurred() }
                onOpen()
                open = true
            } moved: { p in
                if hypot(p.x - start.x, p.y - start.y) > 12 { moved = true }
                if moved { model.track(p) }
            } ended: { p in
                model.release(at: p, commit: moved)
            }))
            .onChange(of: open) { _, now in now ? show() : hide() }
            .onChange(of: system) { _, now in if !now { open = false } }
            .background {
                if attached {
                    Color.clear.allowsHitTesting(false)
                .popover(isPresented: $system) {
                    let list = VStack(alignment: .leading, spacing: 0, content: items).padding(.vertical, 8).frame(width: width)
                    ViewThatFits(in: .vertical) {
                        list
                        ScrollView { list }.scrollEdgeEffectHidden(true, for: .all).frame(width: width)
                    }
                    .font(.app(.body))
                    .foregroundStyle(.primary)
                    .environment(\.appMenuClose) { then in
                        after.then = then
                        open = false
                    }
                    .presentationCompactAdaptation(.popover)
                    .onDisappear(perform: finish)
                }
                .appOverlay(cover, takesKeyboard: false, onDismiss: finish) {
                    LiquidMenuPanel(model: model, close: { open = false }, maxWidth: width) {
                        VStack(alignment: .leading, spacing: 0, content: items)
                    }
                    .font(.app(.body))
                    .foregroundStyle(.primary)
                    .environment(\.appMenuModel, model)
                    .environment(\.appMenuClose) { then in
                        after.then = then
                        open = false
                    }
                    .background(MenuWindowGate(model: model))
                }
                }
            }
    }

    private func show() {
        if attached { present(); return }
        attached = true
        DispatchQueue.main.async { present() }
    }

    private func present() {
        let frame = atTouch ? nil : place.frame
        if !atTouch, appInToolbar(at: AppLastTouch.point) {
            system = true
            return
        }
        // the same object every time: the cover can still hold the one from before it was shown
        model.open = false
        model.closing = false
        model.rows = [:]
        model.preview = nil
        if atTouch, let item = place.item, let picture = appPicture(of: item.insetBy(dx: 2, dy: -2)) {
            // like the system's context menu: the pressed item lifts, and the menu has its place beside it
            model.preview = picture
            model.source = item.insetBy(dx: 2, dy: -2)
        } else if let frame {
            model.source = frame
        } else {
            // VoiceOver opens a long-press menu without a touch: the middle of the row then
            let p = atTouch ? place.touch ?? place.frame.map { CGPoint(x: $0.midX, y: $0.midY) } ?? AppLastTouch.point
                            : AppLastTouch.point
            model.source = CGRect(x: p.x - 22, y: p.y - 22, width: 44, height: 44)
        }
        model.side = side
        if centered, !atTouch {
            // 面板的中線對著按鈕的中線
            model.source = CGRect(x: model.source.midX - width / 2, y: model.source.minY, width: width, height: model.source.height)
        }
        withoutAnimation { cover = true }
    }

    private func hide() {
        system = false
        guard cover else { return }
        model.closing = true
        model.highlight = nil
        let closing = model
        withAnimation(.spring(duration: 0.3, bounce: 0.1)) {
            closing.open = false
        } completion: {
            if !open { withoutAnimation { cover = false } }
        }
    }

    private func finish() {
        open = false
        attached = false
        // a sheet or an alert can't come up before the menu is gone
        let then = after.then
        after.then = nil
        if let then { Task { then() } }
    }

    private func withoutAnimation(_ change: () -> Void) {
        var t = SwiftUI.Transaction()   // SwiftData 也有一個 Transaction（交易）
        t.disablesAnimations = true
        withTransaction(t, change)
    }
}

extension EnvironmentValues {
    /// Closes the menu a row is in, then runs the closure once it's gone.
    @Entry var appMenuClose: ((_ then: (() -> Void)?) -> Void)? = nil
    @Entry var appMenuModel: LiquidMenuModel? = nil
}

// MARK: - Alerts in the app font
// The system's alert can't use the app font. `appAlert` takes what `.alert` takes: a title, buttons and
// text fields, and a message.

extension View {
    func appAlert<A: View>(_ title: String, isPresented: Binding<Bool>, @ViewBuilder actions: @escaping () -> A) -> some View {
        modifier(AppAlert(title: title, isPresented: isPresented, actions: actions, message: { EmptyView() }))
    }

    func appAlert<A: View, M: View>(_ title: String, isPresented: Binding<Bool>, @ViewBuilder actions: @escaping () -> A,
                                    @ViewBuilder message: @escaping () -> M) -> some View {
        modifier(AppAlert(title: title, isPresented: isPresented, actions: actions, message: message))
    }

    func appAlert<T, A: View, M: View>(_ title: String, isPresented: Binding<Bool>, presenting data: T?,
                                       @ViewBuilder actions: @escaping (T) -> A,
                                       @ViewBuilder message: @escaping (T) -> M) -> some View {
        appAlert(title, isPresented: isPresented) {
            if let data { actions(data) }
        } message: {
            if let data { message(data) }
        }
    }
}

private struct AppAlert<A: View, M: View>: ViewModifier {
    let title: String
    @Binding var isPresented: Bool
    let actions: () -> A
    let message: () -> M
    @State private var cover = false
    @State private var after = AppAfterClose()

    func body(content: Content) -> some View {
        content
            .onChange(of: isPresented, initial: true) { _, now in cover = now }
            .appOverlay(cover, onDismiss: finish) {
                AppAlertScreen(title: title, actions: actions, message: message) { then in
                    after.then = then
                    cover = false
                }
            }
    }

    /// The button's action runs once the card is gone, and before the caller hears that it closed, so the
    /// action still sees what was being asked about.
    private func finish() {
        guard let then = after.then else { return }
        after.then = nil
        Task { then(); isPresented = false }
    }
}

private struct AppAlertScreen<A: View, M: View>: View {
    let title: String
    let actions: () -> A
    let message: () -> M
    let close: (@escaping () -> Void) -> Void
    @State private var shown = false
    @State private var leaving = false
    /// 按鈕的停用狀態看的是呼叫端的 @State，另一個視窗不會自己收到通知：打字時重畫一次
    @State private var typed = 0

    var body: some View {
        let _ = typed
        let card = VStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text(title).font(.app(.headline))
                VStack(alignment: .leading, spacing: 4, content: message).font(.app(.subheadline)).foregroundStyle(.textSecondary)
            }
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 8).padding(.top, 4)
            Group(subviews: actions()) { items in
                AppAlertStack {
                    items
                    if items.isEmpty { Button("好") {} }
                }
            }
            .textFieldStyle(AppAlertField())
            .buttonStyle(AppAlertButton(close: leave))
        }
        .padding(.top, 8)   // the title keeps its distance from the rounder top
        .padding(AppAlertMetrics.padding)
        // concentric corners: the card's radius is the buttons' radius plus the space around them
        let corner = AppAlertMetrics.button / 2 + AppAlertMetrics.padding
        ZStack {
            AppAlertShade(shown: shown)
            ViewThatFits(in: .vertical) {
                card
                ScrollView { card }
            }
            .frame(width: 300)
            .font(.app(.body))
            .outlinedHardShadow(radius: corner, fill: .cardFill)
            .scaleEffect(shown ? 1 : leaving ? 0.92 : 1.18)
            .opacity(shown ? 1 : 0)
            .padding(.vertical, 24)
        }
        .accessibilityAddTraits(.isModal)
        .onAppear { withAnimation(.spring(duration: 0.36, bounce: 0.22)) { shown = true } }
        .onReceive(NotificationCenter.default.publisher(for: UITextField.textDidChangeNotification)) { _ in
            Task { typed += 1 }
        }
    }

    /// The card fades and settles back before its cover is taken away.
    private func leave(_ then: @escaping () -> Void) {
        guard !leaving else { return }
        leaving = true
        withAnimation(.easeIn(duration: 0.18)) { shown = false } completion: { close(then) }
    }
}

/// 視窗後面的黑色遮罩
struct AppAlertShade: View {
    let shown: Bool
    var body: some View {
        Color.black.opacity(shown ? 0.3 : 0).ignoresSafeArea()
    }
}

extension View {
    /// 蓋在獨立的最上層 UIWindow，不用 fullScreenCover：玻璃按下時變大小的手勢掛在整個視窗上，
    /// 同一個視窗裡的話，後面的按鈕照樣收得到（會動但不執行）。進退場動畫由內容自己做
    func appOverlay<V: View>(_ shown: Bool, takesKeyboard: Bool = true, onDismiss: @escaping () -> Void, @ViewBuilder content: @escaping () -> V) -> some View {
        background(AppOverlay(shown: shown, takesKeyboard: takesKeyboard, onDismiss: onDismiss, content: content))
    }
}

/// 疊層視窗：`passThrough` 時整個視窗不吃觸控（選單開始收起的那一刻起，手指直接落到底下的頁面）
final class AppOverlayWindow: UIWindow {
    var passThrough = false
    /// 選單不用打字，就不搶主視窗：搶了再還，系統會連被 sheet 蓋住的搜尋框焦點也一起恢復，鍵盤自己彈出來
    var takesKeyboard = true
    override var canBecomeKey: Bool { takesKeyboard }
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        passThrough ? nil : super.hitTest(point, with: event)
    }
}

/// 放在選單面板裡：選單收起時讓所在的疊層視窗讓出觸控，不然收起動畫期間（還要半秒左右）捲不動底下的清單
struct MenuWindowGate: View {
    let model: LiquidMenuModel
    var body: some View { Color.clear.allowsHitTesting(false).background(Setter(closing: model.closing)) }

    private struct Setter: UIViewRepresentable {
        let closing: Bool
        func makeUIView(context: Context) -> UIView { let v = UIView(); v.isUserInteractionEnabled = false; return v }
        func updateUIView(_ v: UIView, context: Context) {
            DispatchQueue.main.async { (v.window as? AppOverlayWindow)?.passThrough = closing }
        }
    }
}

private struct AppOverlay<V: View>: UIViewRepresentable {
    let shown: Bool
    let takesKeyboard: Bool
    let onDismiss: () -> Void
    let content: () -> V

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ view: Probe, context: Context) {
        view.onDismiss = onDismiss
        view.takesKeyboard = takesKeyboard
        // the other window starts with an empty environment: hand over the whole of this one
        view.root = shown ? AnyView(content().environment(\.self, context.environment)) : nil
        view.scheme = context.environment.colorScheme
        view.sync()
    }

    static func dismantleUIView(_ view: Probe, coordinator: ()) { view.close() }

    final class Probe: UIView {
        var root: AnyView?
        var onDismiss: () -> Void = {}
        var scheme = ColorScheme.light
        private var overlay: AppOverlayWindow?
        private weak var before: UIWindow?
        var takesKeyboard = true
        /// 打開前正在輸入的欄位（被 sheet 蓋住的不算），關掉後還給它
        private weak var typing: UIView?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            sync()
        }

        func sync() {
            guard let root else {
                if overlay != nil { close(); Task { self.onDismiss() } }
                return
            }
            if let host = overlay?.rootViewController as? UIHostingController<AnyView> {
                host.rootView = root
            } else if let scene = window?.windowScene {
                let host = UIHostingController(rootView: root)
                host.view.backgroundColor = .clear
                let w = AppOverlayWindow(windowScene: scene)
                w.windowLevel = .normal + 1
                w.accessibilityViewIsModal = true
                w.rootViewController = host
                before = scene.keyWindow
                typing = before?.activeField
                w.takesKeyboard = takesKeyboard
                if takesKeyboard {
                    w.makeKeyAndVisible()
                } else {
                    typing?.resignFirstResponder()   // 鍵盤在最上層，不收會蓋住選單
                    w.isHidden = false
                }
                overlay = w
            }
            overlay?.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
        }

        func close() {
            guard let w = overlay else { return }
            overlay = nil
            w.isHidden = true
            w.rootViewController = nil
            if takesKeyboard { before?.makeKey() }
            if let typing {
                typing.becomeFirstResponder()
            } else if takesKeyboard, let before {
                before.endEditing(true)
                DispatchQueue.main.async { if before.isKeyWindow { before.endEditing(true) } }
            }
        }
    }
}

private extension UIView {
    var firstResponder: UIView? {
        if isFirstResponder { return self }
        for v in subviews { if let r = v.firstResponder { return r } }
        return nil
    }
}

private extension UIWindow {
    /// 最上層頁面裡正在輸入的欄位；底下那頁的欄位可能還掛著焦點，但鍵盤早就收了，不算
    var activeField: UIView? {
        var top = rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top?.view.firstResponder
    }
}

private enum AppAlertMetrics {
    static let button: CGFloat = 48
    static let padding: CGFloat = 14
}

/// The same capsule as the buttons, so a field's corners follow the card's too.
/// The keyboard is up as soon as an alert that asks for text opens, as in the system's alert.
private struct AppAlertFocus: ViewModifier {
    @FocusState private var focused: Bool
    func body(content: Content) -> some View {
        content.focused($focused).task { focused = true }
    }
}

private struct AppAlertField: TextFieldStyle {
    func _body(configuration: TextField<Self._Label>) -> some View {
        configuration
            .modifier(AppAlertFocus())
            .padding(.horizontal, 18)
            .frame(minHeight: AppAlertMetrics.button)
            .background(Capsule().fill(Color.primary.opacity(0.08)))
    }
}

private struct AppAlertButton: PrimitiveButtonStyle {
    let close: (@escaping () -> Void) -> Void

    func makeBody(configuration: Configuration) -> some View {
        let role = configuration.role
        let primary = role == nil || role == .confirm
        Button { close { configuration.trigger() } } label: {
            configuration.label
                .multilineTextAlignment(.center)
        }
        .buttonStyle(PillButtonStyle(
            fill: primary ? .themeAccent : .cardFill,
            foreground: role == .destructive ? .red : primary ? .onAccent : .themeAccent,
            height: AppAlertMetrics.button,
            glass: primary
        ))
    }
}

/// Buttons and fields in the order written: the main action first, cancel last.
private struct AppAlertStack: Layout {
    private let gap: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.replacingUnspecifiedDimensions().width
        let heights = subviews.map { $0.sizeThatFits(ProposedViewSize(width: width, height: nil)).height }
        return CGSize(width: width, height: heights.reduce(0, +) + gap * CGFloat(max(0, heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for v in subviews {
            let p = ProposedViewSize(width: bounds.width, height: nil)
            v.place(at: CGPoint(x: bounds.minX, y: y), proposal: p)
            y += v.sizeThatFits(p).height + gap
        }
    }
}

struct AppMenuRow: View {
    let title: String
    var subtitle: String? = nil
    /// set for a row that does something rather than picks a value; shown where the checkmark goes
    var icon: String? = nil
    var on = false
    var destructive = false
    /// false for rows where more than one can be picked
    var closes = true
    /// 不留圖示欄，文字貼齊左邊
    var bare = false
    /// 點了會進到下一層（資料夾），右邊有箭頭
    var more = false
    let action: () -> Void
    @Environment(\.appMenuClose) private var close
    @Environment(\.appMenuModel) private var menu
    @State private var id = UUID()
    @State private var frame = CGRect.zero

    private func perform() {
        // an action waits for the menu to go; a choice shows at once
        if closes, icon != nil {
            close?(action)
        } else {
            action()
            if closes { close?(nil) }
        }
    }

    var body: some View {
        Button(action: perform) {
            HStack(spacing: 10) {
                if !bare {
                    LIcon(icon ?? "checkmark").font(.app(.subheadline, .semibold)).opacity(icon != nil || on ? 1 : 0).frame(width: 20)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.app(.body))
                    if let subtitle { Text(subtitle).font(.app(.caption)).foregroundStyle(.textSecondary) }
                }
                Spacer(minLength: 0)
                if more { LIcon("chevron.right").font(.app(.footnote, .semibold)).foregroundStyle(.textTertiary) }
            }
            .padding(.horizontal, 16).padding(.vertical, 6)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
            .foregroundStyle(destructive ? Color.red : Color.primary)
        }
        .buttonStyle(.press)
        .accessibilityAddTraits(on ? .isSelected : [])
        .background {
            Capsule().fill(.primary.opacity(menu?.highlight == id ? 0.1 : 0)).padding(.horizontal, 8).padding(.vertical, 1)
        }
        .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame = $0 }
        // the row's own values change (checkmarks), so register what it does now
        .onChange(of: frame) { menu?.rows[id] = (frame, perform) }
        .onDisappear { menu?.rows[id] = nil }
    }
}

/// One choice out of a few; picking closes the pop-up.
struct AppChoices<Value: Hashable>: View {
    @Binding var selection: Value
    let options: [(label: String, value: Value)]

    var body: some View {
        ForEach(options, id: \.value) { o in
            AppMenuRow(title: o.label, on: o.value == selection) { selection = o.value }
        }
    }
}

/// A list row that picks one value, with the whole row tappable.
struct AppMenuPicker<Value: Hashable>: View {
    let title: String
    var icon: String? = nil
    @Binding var selection: Value
    let options: [(label: String, value: Value)]
    @State private var open = false

    private var current: String { options.first { $0.value == selection }?.label ?? "" }

    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 12) {
                if let icon {
                    Label { Text(title) } icon: { LIcon(icon).foregroundStyle(.tint) }
                } else {
                    Text(title)
                }
                Spacer(minLength: 0)
                HStack(spacing: 4) {
                    Text(current).lineLimit(1)
                    LIcon("chevron.up.chevron.down").font(.app(.footnote, .medium))
                }
                .foregroundStyle(Color.secondary)
                // on the value, so the pop-over's arrow points there and covers none of the row
                .modifier(AppMenu(open: $open) { AppChoices(selection: $selection, options: options) })
            }
            .font(.app(.body))
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
    }
}

/// A list row for a date or a time. The value is in the app font; the calendar and wheels are iOS's own.
struct AppDateRow: View {
    let title: String
    @Binding var date: Date
    var earliest: Date = .distantPast
    var time = false
    @State private var open = false

    private var current: String {
        date.formatted(Date.FormatStyle(date: time ? .omitted : .long, time: time ? .shortened : .omitted, locale: .zh))
    }

    var body: some View {
        Button { open = true } label: {
            HStack(spacing: 12) {
                Text(title)
                Spacer(minLength: 0)
                Text(current).lineLimit(1)
                    .padding(.horizontal, 12).padding(.vertical, 6)
                    .outlinedHardShadow(radius: 16)
            }
            .font(.app(.body))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressCard)
        // a short sheet: the calendar is too wide for a pop-up beside the row
        .sheet(isPresented: $open) {
            NavigationStack {
                Group {
                    if time {
                        DatePicker(title, selection: $date, displayedComponents: .hourAndMinute)
                            .datePickerStyle(.wheel)
                    } else {
                        DatePicker(title, selection: $date, in: earliest..., displayedComponents: .date)
                            .datePickerStyle(.graphical)
                    }
                }
                .labelsHidden()
                .tint(Color.themeAccent)
                .padding(.horizontal, 16)
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .ownBarItems([OwnBarButton(title: "完成", icon: "checkmark") { open = false }], back: false)
            }
            .presentationDetents([.height(time ? 320 : 480)]).calmSheet()
        }
    }
}

struct AppMenuHeader: View {
    let title: String
    init(_ title: String) { self.title = title }

    var body: some View {
        Text(title).font(.app(.footnote, .semibold)).foregroundStyle(.textSecondary)
            .padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }
}
