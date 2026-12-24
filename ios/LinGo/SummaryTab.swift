import SwiftUI
import SwiftData
import Combine

struct SummaryTab: View {
    @Query(sort: \Account.name) private var accounts: [Account]
    @Query(sort: \Transaction.date, order: .reverse) private var transactions: [Transaction]
    @Query private var budgets: [Budget]

    @State private var selectedMonth = Date()

    // 零用錢倒數用的「現在」；回到前景或跨日時更新
    @Environment(\.scenePhase) private var scenePhase
    @State private var now = Date()

    // 月份切換時資料淡出淡入的時長（和 PeriodSwitcher 對齊）
    private static let monthFadeDuration = 0.25

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // 有零用錢訂閱才顯示，不受月份切換影響
                    if let countdown = AllowanceCountdown(transactions: transactions, now: now) {
                        SectionBox(header: "零用錢倒數", verticalPadding: 14) { allowanceSummary(countdown) }
                    }
                    SectionBox(header: "消費與預算") {
                        VStack(alignment: .leading, spacing: 0) {
                            PeriodSwitcher(date: $selectedMonth, component: .month)
                            Divider()
                            FadeSwap(selectedMonth, duration: Self.monthFadeDuration) { month in
                                monthSummary(for: month)
                            }
                            .padding(.vertical, 12)
                        }
                    }
                    SectionBox(header: "資產淨值", verticalPadding: 14) {
                        HStack(alignment: .top, spacing: 8) {
                            StatNumber(value: "$\(Int(calculateTotalAssets()))", label: "總資產")
                            StatNumber(value: "$\(Int(calculateTotalLiabilities()))", label: "總負債")
                            StatNumber(value: "$\(Int(calculateNetWorth()))", label: "淨值", color: .themeAccent)
                        }
                    }
                    SectionBox(header: "最近交易紀錄") {
                        if transactions.isEmpty {
                            EmptyState("暫無交易明細", icon: "tray", message: "點擊下方「記帳」開始。")
                        } else {
                            VStack(spacing: 0) {
                                ForEach(Array(transactions.prefix(5).enumerated()), id: \.element.id) { i, t in
                                    if i > 0 { Divider().padding(.leading, 42) }
                                    TransactionRow(transaction: t, detail: t.date.formatted(
                                        Date.FormatStyle(date: .abbreviated, time: .shortened, locale: .zh)))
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
            .scrollsToTopOnReselect(.summary)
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

    // MARK: - 零用錢倒數內容（版面同捲字的考試倒數）

    private func allowanceSummary(_ countdown: AllowanceCountdown) -> some View {
        HStack(spacing: 16) {
            VStack(spacing: 0) {
                Text("\(countdown.daysLeft)").font(.app(size: 34, .bold)).monospacedDigit().foregroundStyle(Color.themeAccent)
                Text("天").font(.app(.caption, .bold)).foregroundStyle(.textSecondary)
            }
            .frame(minWidth: 64)
            VStack(alignment: .leading, spacing: 3) {
                Text(countdown.daysLeft > 0
                     ? "距離下次發零用錢還有 \(countdown.daysLeft) 天，每天平均還能花 $\(Int(countdown.dailyAmount))"
                     : "今天發零用錢，今天還能花 $\(Int(countdown.dailyAmount))")
                    .font(.app(.headline)).fixedSize(horizontal: false, vertical: true)
                if countdown.remaining < 0 {
                    Text("本期已超支 $\(Int(-countdown.remaining))").font(.app(.caption)).foregroundStyle(.red)
                }
            }
            Spacer(minLength: 0)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - 消費總額與預算內容（依指定月份）

    private func monthSummary(for month: Date) -> some View {
        let spent = expense(in: month)
        let total = budgetAmount
        let percent = total > 0 ? spent / total : 0
        let left = Int(total) - Int(spent)

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("NT$ \(Int(spent))").font(.app(size: 40, .bold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                Text("已用 \(Int(percent * 100))%").font(.app(.subheadline)).foregroundStyle(.textSecondary).monospacedDigit()
            }
            // 月份換了（看不見時）→ GrowIn 重新由 0 長出，淡入時同步成長
            GrowIn(trigger: AnyHashable(month)) {
                GrowBar(value: min(max(percent, 0), 1) * $0)
            }
            HStack {
                Text("總預算 $\(Int(total))")
                Spacer()
                Text(left >= 0 ? "剩餘 $\(left)" : "超支 $\(-left)").foregroundStyle(left >= 0 ? Color.textSecondary : .red)
            }
            .font(.app(.footnote, .semibold)).foregroundStyle(.textSecondary).monospacedDigit()
        }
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
