import SwiftUI
import UIKit

// MARK: - 卡片、列、按鈕

/// DESIGN.md radius grammar: compact utility 8, the rare pearl button 11, cards and tiles 18; actions are pills.
enum Radius {
    static let sm: CGFloat = 8
    static let md: CGFloat = 11
    /// every card-sized surface: the corners of iOS 26's list sections
    static let section: CGFloat = 26
}

struct CardBackground: ViewModifier {
    var padding: CGFloat = 18
    var radius: CGFloat = Radius.section
    var fill: Color? = nil
    func body(content: Content) -> some View {
        content.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .outlinedHardShadow(radius: radius, fill: fill ?? Color.cardFill)
    }
}

private struct HardShadowBox: ViewModifier {
    let radius: CGFloat, fill: Color, border: Color?, lineWidth: CGFloat
    @Environment(\.cardPressed) private var pressed

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .environment(\.cardPressed, false)   // 只壓最外層這張，裡面的小卡不跟著動
            .opacity(pressed ? 0.72 : 1)
            .background(fill)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(border ?? .inkOutline, lineWidth: lineWidth)
                    .allowsHitTesting(false)
            }
            .offset(x: pressed ? 1.5 : 0, y: pressed ? 2 : 0)
            .background {
                shape.fill(Color.inkShadow).offset(x: 1.5, y: 2)
            }
            .padding(.trailing, 1.5)
            .padding(.bottom, 2)
            .containerShape(shape)   // nested ConcentricRectangle shapes follow this card's corners
    }
}

extension View {
    /// 套用墨線外框＋實心硬邊位移陰影到任意圓角卡片（依圓角邊緣裁切內容，不額外加內容 padding）
    func outlinedHardShadow(radius: CGFloat = Radius.section, fill: Color = .cardFill,
                            border: Color? = nil, lineWidth: CGFloat = 1.5) -> some View {
        modifier(HardShadowBox(radius: radius, fill: fill, border: border, lineWidth: lineWidth))
    }

    /// 同 outlinedHardShadow，但形狀自訂（例如 ConcentricRectangle：貼著螢幕底部的卡片，下方圓角跟螢幕同心）。
    /// ConcentricRectangle 不是 InsettableShape，外框用「描兩倍寬再裁回形狀內」代替 strokeBorder。
    func outlinedHardShadow<S: Shape>(_ shape: S, fill: Color = .cardFill,
                                      border: Color? = nil, lineWidth: CGFloat = 1.5) -> some View {
        self
            .background(fill)
            .clipShape(shape)
            .overlay {
                shape.stroke(border ?? .inkOutline, lineWidth: lineWidth * 2)
                    .clipShape(shape)
                    .allowsHitTesting(false)
            }
            .background {
                shape.fill(Color.inkShadow).offset(x: 1.5, y: 2)
            }
            .padding(.trailing, 1.5)
            .padding(.bottom, 2)
    }

    func card(padding: CGFloat = 18, radius: CGFloat = Radius.section, fill: Color? = nil) -> some View {
        modifier(CardBackground(padding: padding, radius: radius, fill: fill))
    }

    /// 區塊卡片內的標準列高（對齊「貼上單字清單」含膠囊按鈕的列高）
    func sectionRow() -> some View {
        padding(.vertical, 8)
            .frame(minHeight: 48)
            .labelStyle(SectionLabelStyle())
    }
}

/// 區塊列裡的 icon＋文字：icon 一律佔同樣寬度，各列的文字才會從同一條線開始（SF Symbol 本身寬度不一）
struct SectionLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 14) {
            configuration.icon.frame(width: 24)
            configuration.title
        }
    }
}

/// 統一的區塊卡片（可帶標題與腳註），供主頁、新增、我的、字庫共用
struct SectionBox<Content: View>: View {
    var header: String? = nil
    var footer: String? = nil
    var fill: Color? = nil
    var verticalPadding: CGFloat = 4
    var horizontalPadding: CGFloat = 16
    var tour: String? = nil
    @ViewBuilder let content: () -> Content

    /// 標題與腳註的左右縮排：和卡片內文（預設 16）對齊，不再各差 2pt
    private var labelInset: CGFloat { max(horizontalPadding, 16) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let header {
                Text(header)
                    .font(.app(.subheadline, .semibold))
                    .foregroundStyle(.textSecondary)
                    .padding(.horizontal, labelInset)
            }
            content()
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, verticalPadding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .outlinedHardShadow(radius: Radius.section, fill: fill ?? Color.cardFill)
                .tourSpot(tour)
            if let footer {
                Text(footer)
                    .font(.app(.footnote))
                    .foregroundStyle(.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)   // 說明長就換行，不要被擠成一行加「…」
                    .padding(.horizontal, labelInset)
            }
        }
    }
}

/// 一次只開一列：開始拖某一列就把其他已展開的收起來（和系統清單的滑動操作一樣）
@MainActor @Observable final class SwipeRowHub {
    static let shared = SwipeRowHub()
    var openID: UUID?
}

/// 左滑刪除列的手勢。用 UIKit 的：往右滑（沒展開時）和上下滑一開始就放手，系統的右滑返回和捲動才接得到。
/// SwiftUI 的 DragGesture 不能只收單一方向，往右滑也會先搶下來，從頁面中間右滑返回就沒反應。
private struct RowSwipe: UIGestureRecognizerRepresentable {
    var enabled: Bool
    var revealed: Bool
    /// 狀態、左右移動的距離、放開時的速度（往左是負的）
    let onChange: (UIGestureRecognizer.State, CGFloat, CGFloat) -> Void

    final class Gate: NSObject, UIGestureRecognizerDelegate {
        var enabled = true, revealed = false
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard enabled, let v = (g as? UIPanGestureRecognizer)?.velocity(in: g.view?.window) else { return false }
            return abs(v.x) > abs(v.y) * 1.3 && (revealed || v.x < 0)
        }
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Gate { Gate() }

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let g = UIPanGestureRecognizer()
        g.maximumNumberOfTouches = 1
        g.delegate = context.coordinator
        updateUIGestureRecognizer(g, context: context)
        return g
    }

    func updateUIGestureRecognizer(_ g: UIPanGestureRecognizer, context: Context) {
        context.coordinator.enabled = enabled
        context.coordinator.revealed = revealed
    }

    func handleUIGestureRecognizerAction(_ g: UIPanGestureRecognizer, context: Context) {
        onChange(g.state, g.translation(in: g.view?.window).x, g.velocity(in: g.view?.window).x)
    }
}

extension View {
    /// ScrollView 裡有 `SwipeToDeleteRow` 就要掛這個，iOS 27 的系統左滑才會有作用
    @ViewBuilder func systemSwipeContainer() -> some View {
        if #available(iOS 27, *) { swipeActionsContainer() } else { self }
    }
}

/// ScrollView 清單裡的左滑刪除列。iOS 27 起用系統的滑動動作（滑到底直接刪）；
/// iOS 26 的系統滑動只在 List 裡有效，沿用自己畫的那一套。
struct SwipeToDeleteRow<Content: View>: View {
    var enabled: Bool = true
    var edgeInset: CGFloat = 0
    var onTap: (() -> Void)? = nil
    var onDelete: () -> Void
    @ViewBuilder let content: () -> Content
    @State private var offsetX: CGFloat = 0
    @State private var revealed = false
    @State private var dragging = false
    @State private var tapped = false
    @State private var rowID = UUID()

    private let revealWidth: CGFloat = 72

    var body: some View {
        if #available(iOS 27, *) { system } else { drawn }
    }

    private var label: some View {
        PressHold(isPressed: tapped) { lit in content().opacity(lit ? 0.72 : 1) }
            .padding(.horizontal, edgeInset)
            .background(Color.cardFill)
            .contentShape(Rectangle())
    }

    private func tap() {
        guard let onTap else { return }
        tapped = true
        Task { @MainActor in try? await Task.sleep(for: .milliseconds(50)); tapped = false }
        onTap()
    }

    @available(iOS 27, *)
    private var system: some View {
        label
            .onTapGesture { tap() }
            .swipeActions {
                if enabled {
                    // 不用 role: .destructive：有些頁面會先問過才刪，那樣列會先消失又跑回來
                    Button { onDelete() } label: { Label("刪除", systemImage: "trash") }.tint(Color.themeAccent)
                }
            }
    }

    private var drawn: some View {
        ZStack(alignment: .trailing) {
            if offsetX < -4 {
                Button {
                    withAnimation(.snappy(duration: 0.2)) {
                        offsetX = 0
                        revealed = false
                    }
                    onDelete()
                } label: {
                    LIcon("trash")
                        .font(.app(.subheadline, .bold))
                        .foregroundStyle(Color.onAccent)
                        .frame(width: 58)
                        .frame(maxHeight: .infinity)
                        .outlinedHardShadow(radius: 18, fill: .themeAccent)
                }
                .buttonStyle(.pressCard)
                .padding(.vertical, 4)
                .padding(.trailing, 8)
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
                .accessibilityLabel("刪除")
            }

            label
                // 手勢要在位移之前：放在位移之後，點擊範圍還是原位整列的寬度，會蓋住露出來的垃圾桶
                .gesture(RowSwipe(enabled: enabled, revealed: revealed) { state, dx, speed in
                    switch state {
                    case .began, .changed:
                        if !dragging { dragging = true; SwipeRowHub.shared.openID = rowID }
                        offsetX = min(0, max(-revealWidth - 14, (revealed ? -revealWidth : 0) + dx))
                    case .ended, .cancelled, .failed:
                        guard dragging else { return }
                        let shouldOpen = state == .ended && speed < 300 && (offsetX < -revealWidth * 0.45 || speed < -500)
                        withAnimation(.snappy(duration: 0.22)) {
                            revealed = shouldOpen
                            offsetX = shouldOpen ? -revealWidth : 0
                        }
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(160))
                            dragging = false
                        }
                    default: break
                    }
                })
                .onTapGesture {
                    guard !dragging else { return }
                    if revealed {
                        withAnimation(.snappy(duration: 0.22)) {
                            revealed = false
                            offsetX = 0
                        }
                    } else {
                        tap()
                    }
                }
                .offset(x: offsetX)
        }
        .clipped()
        .onChange(of: SwipeRowHub.shared.openID) { _, now in
            if now != rowID, offsetX != 0 {
                withAnimation(.snappy(duration: 0.22)) { offsetX = 0; revealed = false }
            }
        }
        .onChange(of: enabled) { _, now in
            if !now, offsetX != 0 {
                withAnimation(.snappy(duration: 0.2)) { offsetX = 0; revealed = false }
            }
        }
    }
}

/// 所有按下反饋共用的手感：系統的 isPressed 一到就亮（0.05 秒），放開後至少停留 0.12 秒再回復，按下時輕震。
/// 不加任何手勢（加了會讓按鈕要長按才動作），只看系統的 isPressed。
struct PressHold<Content: View>: View {
    let isPressed: Bool
    @ViewBuilder let content: (_ lit: Bool) -> Content

    @State private var held = false
    @State private var since = Date.distantPast

    var body: some View {
        let lit = isPressed || held
        content(lit)
            .animation(.snappy(duration: isPressed ? 0.05 : 0.12), value: lit)
            // 按下的瞬間輕震一下（設定裡關掉「震動回饋」就不震）
            .sensoryFeedback(trigger: isPressed) { _, now in
                now && AppSettings.shared.haptics ? .impact(weight: .light) : nil
            }
            .onChange(of: isPressed) { _, now in
                if now {
                    since = .now
                    held = true
                } else if held {
                    let began = since
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(max(0, 0.12 - Date.now.timeIntervalSince(began))))
                        if since == began { held = false }
                    }
                }
            }
    }
}

/// 沒有自己外框的按鈕（清單列、圖示、文字）按下時變淡；`card` 給標籤本身是墨線卡片的按鈕，整張壓進硬陰影。
/// 全 App 用這個代替 `.plain`、`.borderless`：系統的樣式輕點時幾乎看不出來。
struct PressStyle: ButtonStyle {
    var card = false
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        PressHold(isPressed: configuration.isPressed) { lit in
            configuration.label
                .environment(\.cardPressed, card && lit)
                .opacity(!enabled ? 0.4 : lit && !card ? 0.72 : 1)
        }
    }
}

/// 停用的墨線按鈕整顆變淡（含陰影），和 Android 的 InkPress 同值
private struct DimWhenDisabled: ViewModifier {
    @Environment(\.isEnabled) private var enabled
    func body(content: Content) -> some View { content.opacity(enabled ? 1 : 0.4) }
}

extension View {
    func dimWhenDisabled() -> some View { modifier(DimWhenDisabled()) }
}

extension ButtonStyle where Self == PressStyle {
    static var press: PressStyle { PressStyle() }
    static var pressCard: PressStyle { PressStyle(card: true) }
}

extension EnvironmentValues {
    /// 外層的 `.pressCard` 按鈕正被按著：outlinedHardShadow 看到就壓下去
    @Entry var cardPressed = false
}

/// 共用的按壓下沉容器：按下時壓進硬陰影
struct OutlinedPressBox<Content: View>: View {
    let isPressed: Bool
    let fill: Color
    var border: Color? = nil
    var lineWidth: CGFloat = 1.5
    var corner: CGFloat = Radius.section
    var shadowOffset = CGSize(width: 1.5, height: 2)
    @ViewBuilder let content: () -> Content

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: corner, style: .continuous)
        PressHold(isPressed: isPressed) { lit in
            content()
                .opacity(lit ? 0.72 : 1)
                .background(fill)
                .clipShape(shape)
                .overlay {
                    shape.strokeBorder(border ?? .inkOutline, lineWidth: lineWidth)
                        .allowsHitTesting(false)
                }
                .offset(x: lit ? shadowOffset.width : 0, y: lit ? shadowOffset.height : 0)
                .background {
                    shape.fill(Color.inkShadow).offset(x: shadowOffset.width, y: shadowOffset.height)
                }
                .padding(.trailing, shadowOffset.width)
                .padding(.bottom, shadowOffset.height)
                .contentShape(shape)
        }
    }
}

/// 墨線硬陰影分段選擇器（同分頁列手感：支援點擊與 1:1 連續拖曳跟隨、按下膨脹與像素級反白遮罩）

/// 墨線硬陰影分段選擇器（同分頁列手感：支援點擊與 1:1 連續拖曳跟隨、按下膨脹與像素級反白遮罩）
struct OutlinedSegmentedPicker<Selection: Hashable>: View {
    @Binding var selection: Selection
    let options: [(value: Selection, label: String)]
    var height: CGFloat = 40

    @State private var dragX: CGFloat?
    @State private var pressing = false

    var body: some View {
        let shape = Capsule()

        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            let count = max(1, options.count)
            let pad: CGFloat = 3
            let innerW = max(1, w - pad * 2)
            let slotW = innerW / CGFloat(count)
            let minX = pad + slotW / 2
            let maxX = w - pad - slotW / 2
            let selectedIdx = options.firstIndex(where: { $0.value == selection }) ?? 0
            let restX = pad + (CGFloat(selectedIdx) + 0.5) * slotW
            let pillX = min(max(dragX ?? restX, minX), maxX)
            let pillH = max(1, h - pad * 2)
            let pillScale: CGFloat = pressing ? 1.08 : 1.0

            let labelsRow = HStack(spacing: 0) {
                ForEach(options.indices, id: \.self) { i in
                    Text(options[i].label)
                        .font(.app(.subheadline, .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .padding(.horizontal, 4)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(options[i].label)
                        .accessibilityAddTraits(options[i].value == selection ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(pad)

            ZStack {
                labelsRow.foregroundStyle(.primary)

                Capsule()
                    .fill(Color.themeAccent.opacity(pressing ? 0.8 : 0.94))
                    .frame(width: slotW, height: pillH)
                    .scaleEffect(pillScale)
                    .position(x: pillX, y: h / 2)

                labelsRow
                    .foregroundStyle(Color.onAccent)
                    .mask(alignment: .center) {
                        Capsule()
                            .frame(width: slotW, height: pillH)
                            .scaleEffect(pillScale)
                            .position(x: pillX, y: h / 2)
                    }
            }
            .animation(.spring(response: 0.28, dampingFraction: 0.76, blendDuration: 0), value: selection)
            .animation(.spring(response: 0.22, dampingFraction: 0.68, blendDuration: 0), value: pressing)
            .contentShape(Capsule())
            .onTapGesture { location in
                let clamped = min(max(location.x, minX), maxX)
                let idx = min(count - 1, max(0, Int((clamped - pad) / slotW)))
                if options.indices.contains(idx) {
                    selection = options[idx].value
                }
            }
            .gesture(
                DragGesture(minimumDistance: 6)
                    .onChanged { value in
                        guard abs(value.translation.width) >= abs(value.translation.height) || pressing else { return }
                        if !pressing { pressing = true }
                        dragX = value.location.x
                    }
                    .onEnded { value in
                        guard pressing else { return }
                        let rawX = dragX ?? value.location.x
                        let clamped = min(max(rawX, minX), maxX)
                        let idx = min(count - 1, max(0, Int((clamped - pad) / slotW)))
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.74, blendDuration: 0)) {
                            dragX = nil
                            pressing = false
                        }
                        if options.indices.contains(idx) {
                            selection = options[idx].value
                        }
                    },
                including: .all
            )
        }
        .frame(height: height)
        .background(Color.cardFill)
        .clipShape(shape)
        .overlay {
            shape.strokeBorder(Color.inkOutline, lineWidth: 1.5).allowsHitTesting(false)
        }
        .background {
            shape.fill(Color.inkShadow).offset(x: 1.5, y: 2)
        }
        .padding(.trailing, 1.5)
        .padding(.bottom, 2)
        .sensoryFeedback(.selection, trigger: selection) { _, _ in AppSettings.shared.haptics }
    }
}

/// JuanGo's buttons are native iOS 26 buttons, not hand-drawn shapes (DESIGN.md: the pill is the action signal).
/// - `glass: true` or a `fill`: Liquid Glass prominent button tinted with that colour (the main action, the answer buttons).
/// - otherwise: a plain Liquid Glass button for secondary actions.
/// Buttons up to 56 pt tall are pills; taller ones are 26 pt tiles (`Radius.section`).
struct PillButtonStyle: ButtonStyle {
    var fill: Color? = nil
    var foreground: Color? = nil
    var height: CGFloat = 50
    var glass = false

    func makeBody(configuration: Configuration) -> some View {
        let h = max(44, height)
        let isProminent = glass || fill != nil
        let bg = isProminent ? (fill ?? .themeAccent) : Color.cardFill
        let fg: AnyShapeStyle = foreground.map(AnyShapeStyle.init)
            ?? AnyShapeStyle(isProminent ? Color.onAccent : Color.themeAccent)
        let corner: CGFloat = h > 56 ? Radius.section : h / 2

        OutlinedPressBox(isPressed: configuration.isPressed, fill: bg, corner: corner) {
            configuration.label
                .font(.app(.headline))
                .lineLimit(1).minimumScaleFactor(0.6)
                .foregroundStyle(fg)
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: h)
        }
        .dimWhenDisabled()
    }
}

/// 行內／精巧膠囊按鈕：保留墨線外框、硬邊位移陰影與 ownbar 同款下沉回彈，寬度隨內容收合
struct CompactPillButtonStyle: ButtonStyle {
    var prominent = false

    func makeBody(configuration: Configuration) -> some View {
        OutlinedPressBox(isPressed: configuration.isPressed, fill: prominent ? Color.themeAccent : Color.cardFill, corner: 100) {
            configuration.label
                .font(.app(.subheadline, .semibold))
                .lineLimit(1)
                .foregroundStyle(prominent ? Color.onAccent : Color.themeAccent)
                .padding(.horizontal, 14)
                .padding(.vertical, 8)
                .frame(minHeight: 36)
        }
        .dimWhenDisabled()
    }
}
