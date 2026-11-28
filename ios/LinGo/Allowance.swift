import Foundation

// MARK: - 零用錢倒數（只讀交易資料做計算，不修改任何資料）

/// 距離下次發零用錢的天數，以及本期零用錢扣掉本期支出後每天能花多少。
/// 下次發錢日來自週期性的「收入／零用錢」交易；日期一律以「天」為單位比較。
struct AllowanceCountdown {
    /// 和 `LinGoApp.swift` 的預設收入分類同名
    static let categoryName = "零用錢"

    /// 0 代表今天是發錢日，而且這一筆還沒入帳
    let daysLeft: Int
    /// 本期收到的零用錢
    let received: Double
    /// 本期支出（所有帳戶；轉帳不算）
    let spent: Double

    var remaining: Double { received - spent }

    var dailyAmount: Double { max(remaining, 0) / Double(max(daysLeft, 1)) }

    /// 沒有零用錢訂閱時回傳 nil
    init?(transactions: [Transaction], now: Date = Date(), calendar: Calendar = .current) {
        let allowances = transactions.filter {
            $0.type == .income && $0.category?.name == Self.categoryName
        }
        let today = calendar.startOfDay(for: now)

        // 有多個零用錢訂閱時，取最快發錢的那一個
        let upcoming = allowances
            .compactMap { Self.upcomingPayday(of: $0, today: today, calendar: calendar) }
            .min { $0.date < $1.date }

        guard
            let upcoming,
            let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
            let cycleStartDate = calendar.date(byAdding: upcoming.step, value: -1, to: upcoming.date),
            let previousStartDate = calendar.date(byAdding: upcoming.step, value: -1, to: cycleStartDate)
        else { return nil }

        let cycleStart = calendar.startOfDay(for: cycleStartDate)
        let previousStart = calendar.startOfDay(for: previousStartDate)
        let arrived = allowances.filter { $0.date < tomorrow }

        // 本期從這個週期第一次收到零用錢那天算起。
        // 週期內還沒收到（例如發錢幾天後才設為訂閱），就往前一個週期找最近的一次。
        let periodStart = calendar.startOfDay(for:
            arrived.filter { $0.date >= cycleStart }.map(\.date).min()
            ?? arrived.filter { $0.date >= previousStart }.map(\.date).max()
            ?? cycleStart
        )
        // 已經記下、日期在下次發錢日之前的支出也算本期
        let periodEnd = max(calendar.startOfDay(for: upcoming.date), tomorrow)

        daysLeft = calendar.dateComponents(
            [.day], from: today, to: calendar.startOfDay(for: upcoming.date)
        ).day ?? 0
        received = arrived
            .filter { $0.date >= periodStart }
            .reduce(0) { $0 + $1.amount }
        spent = transactions
            .filter { $0.type == .expense && $0.date >= periodStart && $0.date < periodEnd }
            .reduce(0) { $0 + $1.amount }
    }

    /// 這筆訂閱今天（含）以後的第一個發錢時間；不是訂閱就回傳 nil
    private static func upcomingPayday(
        of transaction: Transaction, today: Date, calendar: Calendar
    ) -> (date: Date, step: Calendar.Component)? {
        guard
            transaction.isRecurring,
            let step = transaction.recurrence.component,
            var due = transaction.nextDueDate
        else { return nil }

        // 訂閱的第一筆日期設在未來：那天就是下次發錢日
        if calendar.startOfDay(for: transaction.date) > today {
            return (transaction.date, step)
        }

        // 自動入帳還沒跑到時 nextDueDate 可能已經過期，這裡只在計算上往後推
        while due < today {
            guard let next = calendar.date(byAdding: step, value: 1, to: due) else { return nil }
            due = next
        }
        return (due, step)
    }
}
