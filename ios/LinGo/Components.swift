import SwiftUI
import SwiftData

// MARK: - 期間切換器（月 / 週 / 年）
struct PeriodSwitcher: View {
    @Binding var date: Date
    let component: Calendar.Component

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
            let day = Date.FormatStyle().month().day().locale(.zh)
            return "\(i.start.formatted(day)) – \(end.formatted(day))"
        case .year:
            return d.formatted(.dateTime.year().locale(.zh))
        default:
            return d.formatted(.dateTime.year().month().locale(.zh))
        }
    }

    var body: some View {
        HStack(spacing: 8) {
            SearchCircleButton(icon: "chevron.left", label: "上一期", size: 36) { shift(-1) }
            Text(displayedTitle)
                .font(.app(.headline))
                .lineLimit(1).minimumScaleFactor(0.7)
                .opacity(opacity)
                .animation(.easeInOut(duration: Self.fadeDuration), value: opacity)
                .frame(maxWidth: .infinity)
            SearchCircleButton(icon: "chevron.right", label: "下一期", size: 36) { shift(1) }
                .disabled(isCurrent)
        }
        .sectionRow()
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

// MARK: - 進度條（寬度由 value 內插，從左長出；樣式同捲字「考試進度預估」）
struct GrowBar: View, Animatable {
    /// 0...1，已乘上 GrowIn 的進度
    var value: Double
    var tint: Color = .themeAccent

    var animatableData: Double {
        get { value }
        set { value = newValue }
    }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Color.secondary.opacity(0.18)
                tint.frame(width: geo.size.width * min(max(value, 0), 1))
            }
        }
        .frame(height: 8)
        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
        .accessibilityHidden(true)
    }
}

// MARK: - 數字顯示（整數不帶小數點）
extension Double {
    var plainString: String {
        truncatingRemainder(dividingBy: 1) == 0 ? String(Int(self)) : String(self)
    }
}

// MARK: - 統計列（同捲字「我的」的統計）

struct StatRow: View {
    let title: String, value: String, icon: String

    init(_ title: String, _ value: String, _ icon: String) {
        self.title = title
        self.value = value
        self.icon = icon
    }

    var body: some View {
        LabeledContent {
            Text(value).font(.app(.body, .semibold)).monospacedDigit()
        } label: {
            HStack(spacing: 14) {
                LIcon(icon).foregroundStyle(Color.themeAccent).frame(width: 24)
                Text(title)
            }
        }
        .sectionRow()
    }
}

// MARK: - 交易列（主頁、帳本、記帳日曆共用）

struct TransactionRow: View {
    let transaction: Transaction
    /// 標題下面的小字
    let detail: String
    /// 點了會打開的列，右邊放箭頭
    var opens = false
    /// 多選時有沒有選取；nil 是沒有在多選
    var selected: Bool? = nil

    private var isTransfer: Bool { transaction.type == .transfer }

    var body: some View {
        // 刪除後列還會多畫一次，讀已刪除的資料會閃退
        if !transaction.isDeleted, transaction.modelContext != nil { content }
    }

    private var content: some View {
        HStack(spacing: 14) {
            if let selected {
                LIcon(selected ? "checkmark.circle.fill" : "circle").foregroundStyle(selected ? Color.themeAccent : .secondary)
            }
            LIcon(isTransfer ? "arrow.left.arrow.right" : transaction.category?.iconName ?? "questionmark.circle")
                .foregroundStyle(Color.themeAccent).frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.app(.headline)).foregroundStyle(.primary).lineLimit(1)
                Text(detail).font(.app(.caption)).foregroundStyle(.textSecondary).lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Text(amount).font(.app(.body, .semibold)).monospacedDigit().foregroundStyle(amountColor)
                .lineLimit(1).fixedSize()
            if opens, selected == nil { LIcon("chevron.right").font(.app(.footnote, .semibold)).foregroundStyle(.textTertiary) }
        }
        .sectionRow()
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected == true ? .isSelected : [])
    }

    private var title: String {
        if !transaction.note.isEmpty { return transaction.note }
        return isTransfer ? "轉帳" : transaction.category?.name ?? "未分類"
    }

    private var amount: String {
        switch transaction.type {
        case .expense:  "- $\(Int(transaction.amount).formatted())"
        case .income:   "+ $\(Int(transaction.amount).formatted())"
        case .transfer: "$\(Int(transaction.amount).formatted())"
        }
    }

    private var amountColor: Color {
        switch transaction.type {
        case .expense:  .primary
        case .income:   .themeAccent
        case .transfer: .textSecondary
        }
    }
}

// MARK: - 交易清單的一列（同捲字的清單：點一下打開、左滑刪除、長按出選單）

/// 放在 `SectionBox(horizontalPadding: 0)` 裡，外層 ScrollView 要加 `systemSwipeContainer()`
struct TransactionItem: View {
    let transaction: Transaction
    let detail: (Transaction) -> String
    var selected: Bool? = nil
    var pick: () -> Void = {}
    let edit: () -> Void
    @Environment(\.modelContext) private var modelContext

    var body: some View {
        SwipeToDeleteRow(enabled: selected == nil, edgeInset: 16, onTap: selected == nil ? edit : pick, onDelete: delete) {
            // 刪除後列還會多畫一次，讀已刪除的資料會閃退（detail 也會讀，所以要在這裡先擋）
            if !transaction.isDeleted, transaction.modelContext != nil {
                TransactionRow(transaction: transaction, detail: detail(transaction), opens: true, selected: selected)
            }
        }
        .appContextMenu {
            AppMenuRow(title: "編輯", icon: "pencil") { edit() }
            AppMenuRow(title: "刪除", icon: "trash", destructive: true) { delete() }
        }
    }

    private func delete() { modelContext.remove([transaction]) }
}

extension ModelContext {
    /// 刪除交易並還原帳戶餘額
    func remove(_ transactions: [Transaction]) {
        for t in transactions where !t.isDeleted && t.modelContext != nil {
            t.revertBalanceEffect()      // 先還原餘額
            delete(t)
        }
        try? save()
    }
}

// MARK: - 金額輸入（數字鍵盤沒有完成鍵，輸入時右邊放一顆打勾）

struct AmountField<Field: Hashable>: View {
    let prompt: String
    @Binding var text: String
    var decimal = false
    var focus: FocusState<Field?>.Binding
    let field: Field

    var body: some View {
        HStack(spacing: 8) {
            TextField(prompt, text: $text)
                .keyboardType(decimal ? .decimalPad : .numberPad)
                .focused(focus, equals: field)
            if focus.wrappedValue == field {
                SearchCircleButton(icon: "checkmark", label: "完成輸入", size: 36) { focus.wrappedValue = nil }
            }
        }
        .frame(minHeight: 40)   // 打勾鈕出現時列高不變
    }
}
