import SwiftUI
import SwiftData

struct SummaryTab: View {
    @Query(sort: \Account.name) private var accounts: [Account]
    @Query(sort: \Transaction.date, order: .reverse) private var transactions: [Transaction]
    @Query private var budgets: [Budget]

    @State private var selectedMonth = Date()

    // 月份切換時資料淡出淡入的時長（和 PeriodSwitcher 對齊）
    private static let monthFadeDuration = 0.25

    var body: some View {
        NavigationStack {
            List {
                // MARK: 月份範圍選擇（純 row）
                Section("月份範圍選擇") {
                    PeriodSwitcher(date: $selectedMonth, component: .month)
                        .listRowBackground(Color.appCard)
                }

                // MARK: 1. 本月消費總額
                Section("本月消費總額") {
                    FadeSwap(selectedMonth, duration: Self.monthFadeDuration) { month in
                        Text("NT$ \(Int(expense(in: month)))")
                            .appFont(.largeTitle)
                            .foregroundStyle(Color.appTextTitle)
                            .padding(.vertical, 4)
                    }
                    .listRowBackground(Color.appCard)
                }

                // MARK: 2. 本月預算監控
                Section("本月預算監控") {
                    FadeSwap(selectedMonth, duration: Self.monthFadeDuration) { month in
                        budgetProgress(for: month)
                    }
                    .listRowBackground(Color.appCard)
                }

                // MARK: 3. 資產淨值摘要
                Section("資產淨值摘要") {
                    netWorthSummary
                        .listRowBackground(Color.appCard)
                }

                // MARK: 4. 最近交易紀錄
                Section("最近交易紀錄") {
                    if transactions.isEmpty {
                        Text("暫無交易明細，點擊下方「記帳」開始")
                            .appFont(.footnote)
                            .foregroundStyle(Color.appTextBody.opacity(0.7))
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 20)
                            .listRowBackground(Color.appCard)
                    } else {
                        ForEach(transactions.prefix(5)) { transaction in
                            recentTransactionRow(transaction)
                                .listRowBackground(Color.appCard)
                        }
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle("摘要")
        }
    }

    // MARK: - 本月預算監控內容（依指定月份）

    private func budgetProgress(for month: Date) -> some View {
        let spent = expense(in: month)
        let total = budgetAmount
        let percent = total > 0 ? spent / total : 0

        return VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("已花費：$\(Int(spent))")
                Spacer()
                Text("總預算：$\(Int(total))")
            }
            .appFont(.caption)
            .foregroundStyle(Color.appTextBody.opacity(0.7))

            HStack(spacing: 12) {
                // 月份換了（看不見時）→ GrowIn 重新由 0 長出，淡入時同步成長
                GrowIn(trigger: AnyHashable(month)) {
                    GrowBar(
                        value: min(max(percent, 0), 1) * $0,
                        tint: Color.appTextStriking,
                        height: 9
                    )
                }

                Text("\(Int(percent * 100))%")
                    .appFont(.subheadline)
                    .bold()
                    .foregroundStyle(Color.appTextStriking)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - 資產淨值內容

    private var netWorthSummary: some View {
        HStack(spacing: 15) {
            VStack(alignment: .leading) {
                Text("總資產")
                    .appFont(.caption2)
                    .foregroundStyle(Color.appTextBody.opacity(0.7))
                Text("$\(Int(calculateTotalAssets()))")
                    .appFont(.subheadline).bold()
                    .foregroundStyle(Color.appTextTitle)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            VStack(alignment: .leading) {
                Text("總負債")
                    .appFont(.caption2)
                    .foregroundStyle(Color.appTextBody.opacity(0.7))
                Text("$\(Int(calculateTotalLiabilities()))")
                    .appFont(.subheadline).bold()
                    .foregroundStyle(Color.appTextStriking)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            Divider()

            VStack(alignment: .leading) {
                Text("淨值")
                    .appFont(.caption2)
                    .foregroundStyle(Color.appTextBody.opacity(0.7))
                Text("$\(Int(calculateNetWorth()))")
                    .appFont(.subheadline).bold()
                    .foregroundStyle(Color.appTextStriking)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 4)
    }

    // MARK: - 最近交易單列

    private func recentTransactionRow(_ transaction: Transaction) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(transaction.type == .transfer ? "轉帳" : displayMerchantName(for: transaction))
                    .appFont(.headline)
                    .foregroundStyle(Color.appTextTitle)
                Text(transaction.date.formatted(date: .abbreviated, time: .shortened))
                    .appFont(.caption2)
                    .foregroundStyle(Color.appTextBody.opacity(0.7))
            }

            Spacer()

            Text(amountText(transaction))
                .appFont(.headline, weight: .bold)
                .foregroundStyle(amountColor(transaction))
        }
        .padding(.vertical, 4)
    }

    private func amountText(_ t: Transaction) -> String {
        switch t.type {
        case .expense:  return "- $\(Int(t.amount))"
        case .income:   return "+ $\(Int(t.amount))"
        case .transfer: return " $\(Int(t.amount))"
        }
    }

    private func amountColor(_ t: Transaction) -> Color {
        switch t.type {
        case .expense:  return Color.appTextTitle
        case .income:   return Color.appTextStriking
        case .transfer: return Color.appTextBody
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

// MARK: - 顯示商店名稱

private func displayMerchantName(for transaction: Transaction) -> String {
    transaction.note.isEmpty ? (transaction.category?.name ?? "未分類") : transaction.note
}
