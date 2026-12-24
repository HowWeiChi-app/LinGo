import SwiftUI
import SwiftData
import Combine

struct SummaryTab: View {
    /// 切到記帳分頁
    let record: () -> Void

    @Query(sort: \Account.name) private var accounts: [Account]
    @Query(sort: \Transaction.date, order: .reverse) private var transactions: [Transaction]
    @Query private var budgets: [Budget]

    @State private var selectedMonth = Date()
    @State private var editingTransaction: Transaction?

    // 零用錢倒數用的「現在」；回到前景或跨日時更新
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date()

    // 月份切換時資料淡出淡入的時長（和 PeriodSwitcher 對齊）
    private static let monthFadeDuration = 0.25

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SectionBox(header: now.formatted(Date.FormatStyle().month().day().weekday(.wide).locale(.zh)), verticalPadding: 14, tour: "today") {
                        VStack(spacing: 12) {
                            // 有零用錢訂閱才顯示，不受月份切換影響
                            if let countdown = AllowanceCountdown(transactions: transactions, now: now) {
                                allowanceRow(countdown)
                                Divider()
                            }
                            PeriodSwitcher(date: $selectedMonth, component: .month)
                            FadeSwap(selectedMonth, duration: Self.monthFadeDuration) { month in
                                budgetRing(for: month)
                            }
                            Button("記一筆", pulso: "plus") { record() }
                                .buttonStyle(PillButtonStyle(fill: .themeAccent, foreground: .onAccent, glass: true))
                                .padding(.bottom, 4)
                        }
                    }
                    SectionBox(header: "資產") {
                        VStack(spacing: 0) {
                            StatRow("總資產", "$\(Int(calculateTotalAssets()).formatted())", "banknote")
                            Divider().padding(.leading, 38)
                            StatRow("總負債", "$\(Int(calculateTotalLiabilities()).formatted())", "creditcard")
                            Divider().padding(.leading, 38)
                            StatRow("淨值", "$\(Int(calculateNetWorth()).formatted())", "chart.line.uptrend.xyaxis")
                        }
                    }
                    if transactions.isEmpty {
                        SectionBox(header: "最近交易") {
                            EmptyState("尚無交易", icon: "tray", message: "請至「記帳」新增第一筆。")
                        }
                    } else {
                        SectionBox(header: "最近交易", horizontalPadding: 0) {
                            VStack(spacing: 0) {
                                ForEach(Array(transactions.prefix(5).enumerated()), id: \.element.id) { i, t in
                                    if i > 0 { Divider().padding(.horizontal, 16) }
                                    TransactionItem(transaction: t, detail: {
                                        $0.date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: .zh))
                                    }) { editingTransaction = t }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .hingeCentered()
            }
            .systemSwipeContainer()
            .scrollsToTopOnReselect(.summary)
            .sheet(item: $editingTransaction) { EditTransactionView(transaction: $0) }
            .navigationTitle("摘要")
            .themedBackground(title: "摘要", tabRoot: true)
            .onAppear { now = Date() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { now = Date() }
            }
            .onReceive(
                NotificationCenter.default
                    .publisher(for: .NSCalendarDayChanged)
                    .receive(on: RunLoop.main)
            ) { _ in now = Date() }
        }
    }

    // MARK: - 零用錢倒數（同捲字主頁的考前倒數）

    private func allowanceRow(_ countdown: AllowanceCountdown) -> some View {
        HStack(spacing: 16) {
            VStack(spacing: 0) {
                Text("\(countdown.daysLeft)").font(.app(size: 34, .bold)).monospacedDigit().foregroundStyle(Color.themeAccent)
                Text("天").font(.app(.caption, .bold)).foregroundStyle(.textSecondary)
            }
            .frame(minWidth: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(countdown.daysLeft > 0 ? "距下次零用錢還有 \(countdown.daysLeft) 天" : "今天發零用錢").font(.app(.headline))
                if countdown.remaining < 0 {
                    Text("本期已超支 $\(Int(-countdown.remaining).formatted())").font(.app(.caption)).foregroundStyle(.red)
                } else {
                    Text(countdown.daysLeft > 0 ? "每天平均還能花 $\(Int(countdown.dailyAmount).formatted())" : "今天還能花 $\(Int(countdown.dailyAmount).formatted())")
                        .font(.app(.caption)).foregroundStyle(.textSecondary)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    // MARK: - 當月預算圓環（同捲字主頁的今日圓環）

    private func budgetRing(for month: Date) -> some View {
        let spent = expense(in: month)
        let total = budgetAmount
        let percent = total > 0 ? spent / total : 0
        let left = Int(total) - Int(spent)

        return HStack(spacing: 22) {
            ZStack {
                Circle().stroke(Color.themeAccent.opacity(0.22), lineWidth: 12)
                // 月份換了（看不見時）→ GrowIn 重新由 0 長出，淡入時同步成長
                GrowIn(trigger: AnyHashable(month)) { grow in
                    Circle().trim(from: 0, to: min(max(percent, 0), 1) * grow)
                        .stroke(Color.themeAccent, style: StrokeStyle(lineWidth: 12, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
                VStack(spacing: 0) {
                    Text("\(Int(percent * 100))%").font(.app(size: 34, .bold)).lineLimit(1).minimumScaleFactor(0.5)
                    Text("已用預算").font(.app(.caption, .semibold)).foregroundStyle(.textSecondary)
                }
                .padding(.horizontal, 16)
            }
            .frame(width: 112, height: 112)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("已用預算 \(Int(percent * 100))%")
            // 放得下就用原本的字級；字放大或金額很長時才縮小
            ViewThatFits(in: .horizontal) {
                statLines(spent: spent, total: total, left: left).fixedSize()
                statLines(spent: spent, total: total, left: left)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 8)
    }

    private func statLines(spent: Double, total: Double, left: Int) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            statLine("cart", "支出", "$\(Int(spent).formatted())")
            statLine("target", "預算", "$\(Int(total).formatted())")
            statLine("wallet.bifold", left >= 0 ? "剩餘" : "超支", "$\(abs(left).formatted())")
        }
    }

    private func statLine(_ icon: String, _ label: String, _ value: String) -> some View {
        HStack(spacing: 8) {
            LIcon(icon).font(.app(.subheadline, .semibold)).foregroundStyle(Color.themeAccent).frame(width: 20)
            Text(label).font(.app(.subheadline)).foregroundStyle(Color.secondary)
            Text(value).font(.app(.subheadline, .semibold)).foregroundStyle(Color.primary)
        }
        .lineLimit(1).minimumScaleFactor(0.7)   // 字放大時縮小，不要折成兩行
    }

    // MARK: - 計算

    private func expense(in month: Date) -> Double {
        let calendar = Calendar.current
        guard let interval = calendar.dateInterval(of: .month, for: month) else { return 0 }
        return transactions
            .filter {
                $0.type == .expense &&
                $0.date >= interval.start &&
                $0.date < interval.end
            }
            .reduce(0) { $0 + $1.amount }
    }

    private var budgetAmount: Double {
        budgets.first?.totalAmount ?? 10_000
    }

    private func calculateTotalAssets() -> Double {
        accounts.filter { $0.type != .creditCard }.reduce(0) { $0 + $1.balance }
    }

    private func calculateTotalLiabilities() -> Double {
        accounts.filter { $0.type == .creditCard }.reduce(0) { $0 + $1.balance }
    }

    private func calculateNetWorth() -> Double {
        calculateTotalAssets() - calculateTotalLiabilities()
    }
}
