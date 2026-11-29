import SwiftUI

// MARK: - 內容層卡片背景
// 依 Apple 對 Liquid Glass 的建議，內容層（列表、卡片、統計數據）不套用 Liquid Glass，
// 該效果應保留給導覽層（工具列、分頁列）。內容層改用一般系統材質（Material）即可，
// 這樣也能自動配合系統的透明度／降低動態效果等輔助功能設定。
extension View {
    func cardBackground(cornerRadius: CGFloat = 20, material: Material = .regularMaterial) -> some View {
        background(material, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

// MARK: - 數字鍵盤收鍵盤打勾按鈕
// 數字鍵盤沒有 return 鍵，全 App 統一在輸入框右側放這顆打勾：
// appTextStriking 實心底 + 鏤空透明勾勾，按下執行傳入的動作（通常是收鍵盤）。
struct KeyboardDismissCheckmark: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(Color.appTextStriking)
                .frame(width: 30, height: 30)
                .overlay {
                    Image(systemName: "checkmark")
                        .appFont(.system(size: 15, weight: .bold))
                        .blendMode(.destinationOut)   // 勾勾挖成透明
                }
                .compositingGroup()                   // 挖除只作用在這個圓內
        }
        .buttonStyle(.plain)
    }
}

// MARK: - 選單選擇器（取代選單式 Picker，才能套用自選字體）
// 用法：
//   AppMenuPicker(title: "支付帳戶", options: opts, selection: $account)
//   AppMenuPicker(title: "區間", options: opts, selection: $range, showsTitle: false)
//
// 說明：
//   - title / Spacer 留在外層 HStack，Menu 只包右側「值 + chevron」，
//     彈窗才會從右側出現（而非從整列中間彈出）。
//   - 下拉內容改用 .inline 的 Picker，交回系統繪製，取得原生勾勾與對齊；
//     外層觸發按鈕仍維持自選字體。
struct AppMenuPicker<Value: Hashable>: View {
    let title: String
    let options: [(label: String, value: Value)]
    @Binding var selection: Value
    var icon: String? = nil
    var showsTitle: Bool = true

    private var currentLabel: String {
        options.first(where: { $0.value == selection })?.label ?? ""
    }

    var body: some View {
        HStack(spacing: 8) {
            if showsTitle {
                if let icon {
                    Image(systemName: icon)
                        .environment(\.locale, Locale(identifier: "en"))   // 強制顯示 Aa
                        .foregroundStyle(Color.appTextBody)
                }
                Text(title)
                    .appFont(.body)
                    .foregroundStyle(Color.appTextBody)
                Spacer(minLength: 12)
            }

            // Menu 只包右側 → 彈窗從右邊出現
            Menu {
                Picker(title, selection: $selection) {
                    ForEach(options.indices, id: \.self) { index in
                        Text(options[index].label).tag(options[index].value)
                    }
                }
                .pickerStyle(.inline)   // 原生勾勾 + 對齊
            } label: {
                HStack(spacing: 4) {
                    Text(currentLabel)
                        .appFont(.body)
                        .foregroundStyle(Color.appTextStriking)
                        .lineLimit(1)

                    Image(systemName: "chevron.up.chevron.down")
                        .appFont(size: 12, weight: .semibold)
                        .foregroundStyle(Color.appTextStriking.opacity(0.6))
                }
                .contentShape(Rectangle())
            }
            .tint(Color.appTextStriking)
        }
        .accessibilityLabel(title)
    }
}

// MARK: - 期間切換器（月 / 週 / 年）
struct PeriodSwitcher: View {
    @Binding var date: Date
    let component: Calendar.Component
    var onShift: ((Int) -> Void)? = nil

    // ★★ 速度／時長改這個數字（秒，越大越慢）★★
    private static let fadeDuration = 0.25

    @State private var displayedTitle = ""
    @State private var opacity: Double = 1
    @State private var animToken = 0
    @State private var selfDriven = false
    @State private var lastShiftTime = Date.distantPast

    private var calendar: Calendar { .current }

    private var isCurrent: Bool {
        calendar.isDate(date, equalTo: Date(), toGranularity: component)
    }

    private func title(for d: Date) -> String {
        switch component {
        case .weekOfYear:
            guard let i = calendar.dateInterval(of: .weekOfYear, for: d) else { return "" }
            let end = i.end.addingTimeInterval(-1)
            return "\(i.start.formatted(.dateTime.month().day())) – \(end.formatted(.dateTime.month().day()))"
        case .year:
            return d.formatted(.dateTime.year())
        default:
            return d.formatted(.dateTime.year().month())
        }
    }

    var body: some View {
        ZStack {
            Text(displayedTitle)
                .appFont(.headline)
                .foregroundStyle(Color.appTextTitle)
                .opacity(opacity)
                // ★ 關鍵：綁在 opacity 上的動畫，List 重載吃不掉它
                .animation(.easeInOut(duration: Self.fadeDuration), value: opacity)

            HStack {
                Button { shift(-1) } label: { Image(systemName: "chevron.left") }
                Spacer()
                Button { shift(1) } label: { Image(systemName: "chevron.right") }
                    .disabled(isCurrent)
            }
        }
        .frame(maxWidth: .infinity)
        .buttonStyle(.borderless)
        .tint(Color.appTextStriking)
        .onAppear {
            if displayedTitle.isEmpty { displayedTitle = title(for: date) }
        }
        .onChange(of: date) { _, newDate in
            if selfDriven { selfDriven = false; return }
            animToken += 1
            displayedTitle = title(for: newDate)
            opacity = 1
        }
        .onChange(of: component) { _, _ in
            animToken += 1
            displayedTitle = title(for: date)
            opacity = 1
        }
    }

    private func shift(_ value: Int) {
        guard let newDate = calendar.date(byAdding: component, value: value, to: date) else { return }

        onShift?(value)

        // 日期永遠即時更新（不吞）
        selfDriven = true
        date = newDate

        let now = Date()
        let rapid = now.timeIntervalSince(lastShiftTime) < (Self.fadeDuration * 2)
        lastShiftTime = now

        animToken += 1
        let token = animToken
        let newTitle = title(for: newDate)

        // 快速連點：直接換最新、保持可見（opacity 維持 1 → 不會觸發淡出）
        if rapid {
            displayedTitle = newTitle
            opacity = 1
            return
        }

        // 慢點：淡出 → 換標題（此時不可見，不閃舊值） → 淡入
        opacity = 0
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.fadeDuration) {
            guard token == animToken else { return }
            displayedTitle = newTitle
            opacity = 1
        }
    }
}

// MARK: - 值變更時「舊的淡出 → 隱藏時換新 → 新的淡入」
// 內容以持有值 shown 繪製，淡出期間仍顯示舊資料，不會先閃新值；
// 快速連續變更則直接 snap 到最新、保持可見（與 PeriodSwitcher 一致）。
struct FadeSwap<Value: Equatable, Content: View>: View {
    let value: Value
    let duration: Double
    @ViewBuilder let content: (Value) -> Content

    @State private var shown: Value
    @State private var opacity = 1.0
    @State private var token = 0
    @State private var lastChange = Date.distantPast

    init(_ value: Value, duration: Double = 0.25,
         @ViewBuilder content: @escaping (Value) -> Content) {
        self.value = value
        self.duration = duration
        self.content = content
        _shown = State(initialValue: value)
    }

    var body: some View {
        content(shown)
            .opacity(opacity)
            .animation(.easeInOut(duration: duration), value: opacity)
            .onChange(of: value) { _, newValue in
                let now = Date()
                let rapid = now.timeIntervalSince(lastChange) < duration * 2
                lastChange = now
                token += 1
                let t = token

                if rapid {
                    shown = newValue      // 連點：保持可見、直接換最新
                    opacity = 1
                    return
                }

                opacity = 0               // 淡出舊的
                DispatchQueue.main.asyncAfter(deadline: .now() + duration) {
                    guard t == token else { return }
                    shown = newValue      // 看不見時才換資料
                    opacity = 1           // 淡入新的
                }
            }
    }
}

// MARK: - 「從零長出」動畫
// GrowIn 持有 0 → 1 的進度，出現時只播一次。內容必須是「自己會內插進度」的 View
// （GrowBar / Animatable 的圖表 / Shape），這樣每一幀只重畫該元件，不會重算整個頁面，
// 才能維持高幀率。

struct GrowIn<Content: View>: View {
    let duration: Double
    let delay: Double
    let trigger: AnyHashable?
    let isActive: Bool
    let content: (Double) -> Content

    @State private var progress: Double = 0

    init(duration: Double = 0.9,
         delay: Double = 0,
         trigger: AnyHashable? = nil,
         isActive: Bool = true,
         @ViewBuilder content: @escaping (Double) -> Content) {
        self.duration = duration
        self.delay = delay
        self.trigger = trigger
        self.isActive = isActive
        self.content = content
    }

    var body: some View {
        content(progress)
            .onAppear {
                guard progress == 0, isActive else { return }
                animateIn()
            }
            .onChange(of: trigger) { _, _ in
                progress = 0
                if isActive { animateIn() }
            }
            .onChange(of: isActive) { _, active in
                guard active, progress == 0 else { return }
                animateIn()
            }
    }

    private func animateIn() {
        DispatchQueue.main.async {
            withAnimation(.easeOut(duration: duration).delay(delay)) {
                progress = 1
            }
        }
    }
}

// MARK: - 區塊進場觸發器

/// 區塊頂端距離可視頁面底部 260pt 時才開始動畫；每往下一個 hstack 延遲 0.25 秒（若一開始即直接捲動到底部則無延遲）。
struct SectionAnimationTrigger<Content: View>: View {
    let resetKey: AnyHashable?
    let index: Int
    let content: (Bool, Int) -> Content
    @State private var isActive = false
    @State private var animationSession = 0
    @State private var latestFrame = CGRect.zero

    init(resetKey: AnyHashable? = nil,
         index: Int = 0,
         @ViewBuilder content: @escaping (Bool, Int) -> Content) {
        self.resetKey = resetKey
        self.index = index
        self.content = content
    }

    var body: some View {
        content(isActive, animationSession)
            .background {
                GeometryReader { proxy in
                    Color.clear
                        .onAppear {
                            let frame = proxy.frame(in: .global)
                            latestFrame = frame
                            checkAndActivate(frame)
                        }
                        .onChange(of: proxy.frame(in: .global)) { _, frame in
                            latestFrame = frame
                            checkAndActivate(frame)
                        }
                }
            }
            .onChange(of: resetKey) { _, _ in
                isActive = false
                animationSession += 1
                checkAndActivate(latestFrame)
            }
    }

    private func checkAndActivate(_ frame: CGRect) {
        let viewport = UIScreen.main.bounds
        let distanceFromBottom = viewport.maxY - frame.minY
        let sectionReachedPageBottom = frame.maxY <= viewport.maxY
        let reached260 = distanceFromBottom >= 260

        // 判斷條件：是否為「直接到底部」（一開始 frame 就已經在頁面底部以內，未經過 260pt 慢慢滾上來的過渡）
        // 這裡我們用區頂端是否一開始就小於等於 260 判定，或者以是否由底部觸發來區分
        let isDirectlyAtBottom = sectionReachedPageBottom && distanceFromBottom < 260

        let shouldBeActive = reached260 || sectionReachedPageBottom

        if shouldBeActive {
            if !isActive {
                let delay = isDirectlyAtBottom ? 0.0 : Double(index) * 0.25
                if delay > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        let currentViewport = UIScreen.main.bounds
                        let currentDist = currentViewport.maxY - latestFrame.minY
                        if currentDist >= 260 || latestFrame.maxY <= currentViewport.maxY {
                            isActive = true
                        }
                    }
                } else {
                    isActive = true
                }
            }
        } else {
            if isActive {
                isActive = false
            }
        }
    }
}

private struct SectionFadeModifier<Key: Hashable>: ViewModifier {
    let key: Key
    @State private var opacity = 1.0

    func body(content: Content) -> some View {
        content
            .opacity(opacity)
            .onChange(of: key) { _, _ in
                withAnimation(.easeOut(duration: 0.12)) { opacity = 0 }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                    withAnimation(.easeIn(duration: 0.18)) { opacity = 1 }
                }
            }
    }
}

extension View {
    /// 時段資料更新時，只淡出淡入文字／數值，不影響 section 的版面。
    func sectionFade<Key: Hashable>(key: Key) -> some View {
        modifier(SectionFadeModifier(key: key))
    }
}

/// 將實際 row 的位置回報給整個 section 使用，讓 ForEach 內的多列能共用一次觸發。
struct SectionAnimationReporter: View {
    let resetKey: AnyHashable?
    let index: Int
    let onActivate: () -> Void
    @State private var hasActivated = false
    @State private var latestFrame = CGRect.zero

    init(resetKey: AnyHashable? = nil, index: Int = 0, onActivate: @escaping () -> Void) {
        self.resetKey = resetKey
        self.index = index
        self.onActivate = onActivate
    }

    var body: some View {
        GeometryReader { proxy in
            Color.clear
                .onAppear {
                    let frame = proxy.frame(in: .global)
                    latestFrame = frame
                    activateIfNeeded(frame)
                }
                .onChange(of: proxy.frame(in: .global)) { _, frame in
                    latestFrame = frame
                    activateIfNeeded(frame)
                }
        }
        .onChange(of: resetKey) { _, _ in
            hasActivated = false
            activateIfNeeded(latestFrame)
        }
    }

    private func activateIfNeeded(_ frame: CGRect) {
        guard frame != .zero else { return }
        let viewport = UIScreen.main.bounds
        let distanceFromBottom = viewport.maxY - frame.minY
        let sectionReachedPageBottom = frame.maxY <= viewport.maxY
        let reached260 = distanceFromBottom >= 260
        let isDirectlyAtBottom = sectionReachedPageBottom && distanceFromBottom < 260

        let shouldBeActive = reached260 || sectionReachedPageBottom

        if shouldBeActive {
            if !hasActivated {
                let delay = isDirectlyAtBottom ? 0.0 : Double(index) * 0.25
                if delay > 0 {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        let currentViewport = UIScreen.main.bounds
                        let currentDist = currentViewport.maxY - latestFrame.minY
                        if currentDist >= 260 || latestFrame.maxY <= currentViewport.maxY {
                            hasActivated = true
                            onActivate()
                        }
                    }
                } else {
                    hasActivated = true
                    onActivate()
                }
            }
        } else {
            hasActivated = false
        }
    }
}

// MARK: - 進度條（寬度由 value 內插，從左長出）
struct GrowBar: View, Animatable {
    /// 0...1，已乘上 GrowIn 的進度
    var value: Double
    var tint: Color
    var track: Color = Color.appTextBody.opacity(0.15)
    var height: CGFloat = 6

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        GeometryReader { geo in
            let filledWidth = geo.size.width * min(max(value, 0), 1)
            ZStack(alignment: .leading) {
                Capsule().fill(track)
                Capsule()
                    .fill(tint)
                    // 極小比例仍以一個完整膠囊顯示，兩側都能保有正確圓角。
                    .frame(width: filledWidth == 0 ? 0 : max(filledWidth, height), height: height)
            }
        }
        .frame(height: height)
    }
}

// MARK: - 數字顯示（整數不帶小數點）
extension Double {
    var plainString: String {
        truncatingRemainder(dividingBy: 1) == 0 ? String(Int(self)) : String(self)
    }
}

// MARK: - 切換分頁的淡入淡出（比照捲字 JuanGo）

/// 離開中分頁的畫面截圖壓在分頁列下方，在新分頁上淡出；分頁列本身不淡。
@MainActor enum TabCrossfade {
    static func run() {
        // 找裝著分頁的那個視窗，不看哪個是 keyWindow（鎖定遮罩是另一個視窗）
        let windows = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
        // 走到這裡時 UIKit 已經選到新分頁，但畫面還沒更新：
        // 要抓整個分頁容器「目前顯示的樣子」，抓分頁本身只會抓到還沒畫好的新分頁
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
