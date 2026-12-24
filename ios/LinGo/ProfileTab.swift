import SwiftUI
import SwiftData

// MARK: - 我的（同捲字的「我的」：連續天數、統計、日曆；設定在右上角）

struct ProfileTab: View {
    @Query(sort: \Account.name) private var accounts: [Account]
    @Query private var transactions: [Transaction]
    @State private var selectedDay: Date?
    @State private var showSettings = false
    @State private var openBackup = false   // 打開設定後直接進「自動備份」（新手導覽最後一步）
    @State private var dayRecords: DayRecords?
    /// 只記日期：那一頁裡可以刪除交易，帶著交易過去會讀到已刪除的資料
    struct DayRecords: Identifiable { let day: Date; var id: Date { day } }

    /// iPhone Duo（內外螢幕短邊 466／669）：一般 iPhone 最寬 440
    private var isDuo: Bool {
        guard let b = (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.bounds else { return false }
        return min(b.width, b.height) > 450
    }

    private var accountSummary: String {
        accounts.isEmpty ? "尚未新增" : accounts.map(\.name).joined(separator: "、")
    }

    var body: some View {
        let s = RecordStats(transactions)   // 每讀一次就把整本帳算一遍：body 裡只算一次，再傳給各張卡片
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SectionBox(verticalPadding: 14) { streakCard(s) }
                    SectionBox(header: "統計") {
                        VStack(spacing: 0) {
                            StatRow("今天記帳", "\(s.today) 筆", "checklist")
                            Divider().padding(.leading, 38)
                            StatRow("本月記帳", "\(s.thisMonth) 筆", "calendar")
                            Divider().padding(.leading, 38)
                            StatRow("全部交易", "\(s.total) 筆", "tray.full")
                            Divider().padding(.leading, 38)
                            StatRow("記帳天數", "\(s.activeDays) 天", "book.pages")
                        }
                    }
                    SectionBox(verticalPadding: 6) {
                        SettingsRow("creditcard.fill", "帳戶", accountSummary) { AccountSettings() }
                    }
                    SectionBox(verticalPadding: 14) { calendarCard(s) }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .hingeCentered()
            }
            .scrollsToTopOnReselect(.profile)
            .navigationTitle("我的")
            .themedBackground(title: "我的", tabRoot: true)
            .ownBarItems([OwnBarButton(title: "設定", icon: "slider.horizontal.3", tour: "backup") { showSettings = true }], back: false)
            // Duo 的 sheet 四邊內縮：右上角會繞著時間那欄切一個弧，✓ 也對不上側欄，改全螢幕
            .sheet(isPresented: Binding(get: { showSettings && !isDuo }, set: { showSettings = $0 })) { SettingsView(openBackup: openBackup) }
            .fullScreenCover(isPresented: Binding(get: { showSettings && isDuo }, set: { showSettings = $0 })) { SettingsView(openBackup: openBackup) }
            .onChange(of: Tour.shared.opensBackup) { _, on in if on { Tour.shared.opensBackup = false; openBackup = true; showSettings = true } }
            .onChange(of: showSettings) { _, on in if !on { openBackup = false } }
            .sheet(item: $dayRecords) { DayRecordsView(day: $0.day) }
        }
    }

    /// Streak up front, drawn in the flame colour.
    private func streakCard(_ stats: RecordStats) -> some View {
        HStack(spacing: 16) {
            LIcon("lingo.flame").font(.app(size: 40))
                .foregroundStyle(Color.themeAccent)
                .symbolEffect(.bounce, value: stats.streak)
                .frame(width: 64, height: 64)
                .background(Color.themeAccent.opacity(0.12))
                .outlinedHardShadow(radius: Radius.section, fill: .cardFill)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text("\(stats.streak)").font(.app(size: 40, .bold))
                    Text("天連續記帳").font(.app(.headline))
                }
                Text(stats.today > 0 ? "今天已記帳。" : "今天尚未記帳，請維持連續紀錄。")
                    .font(.app(.subheadline)).foregroundStyle(.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }

    /// The last five weeks as a calendar grid; darker squares mean more transactions that day.
    private func calendarCard(_ stats: RecordStats) -> some View {
        let cal = Calendar(identifier: .iso8601)
        let today = cal.startOfDay(for: .now)
        let weekStart = cal.date(from: cal.dateComponents([.yearForWeekOfYear, .weekOfYear], from: today))!
        let first = cal.date(byAdding: .day, value: -28, to: weekStart)!
        let days = (0..<35).map { cal.date(byAdding: .day, value: $0, to: first)! }
        let counts = days.map { stats.count(on: $0) }
        let top = max(1, counts.max() ?? 1)
        let chosen = selectedDay ?? today
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("記帳日曆").font(.app(.headline, .bold))
                Spacer()
                Text("近 5 週・\(counts.filter { $0 > 0 }.count) 天有記帳").font(.app(.caption, .semibold)).foregroundStyle(.textSecondary)
            }
            VStack(spacing: 6) {
                HStack(spacing: 6) {
                    ForEach(["一", "二", "三", "四", "五", "六", "日"], id: \.self) {
                        Text($0).font(.app(.caption2, .bold)).foregroundStyle(.textSecondary).frame(maxWidth: .infinity)
                    }
                }
                ForEach(0..<5, id: \.self) { week in
                    HStack(spacing: 6) {
                        ForEach(0..<7, id: \.self) { wd in
                            let k = week * 7 + wd, d = days[k], n = counts[k], future = d > today
                            Button { selectedDay = d } label: {
                                RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                                    .fill(future ? Color.clear : n == 0 ? Color.secondary.opacity(0.10) : Color.themeAccent.opacity(0.25 + 0.75 * Double(n) / Double(top)))
                                    .aspectRatio(1, contentMode: .fit)
                                    .overlay(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous)
                                        .strokeBorder(cal.isDate(d, inSameDayAs: chosen) ? Color.primary : (future ? Color.secondary.opacity(0.25) : .clear), lineWidth: 1.5))
                                    .overlay {
                                        Text(d.formatted(.dateTime.day())).font(.app(size: 10, .semibold))
                                            .foregroundStyle(n > 0 && Double(n) / Double(top) > 0.4 ? Color.onAccent : Color.secondary)
                                    }
                            }
                            .buttonStyle(.press)
                            .disabled(future)
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel("\(d.formatted(.dateTime.month().day().locale(.zh)))，\(n == 0 ? "沒有記帳" : "記了 \(n) 筆")")
                            .accessibilityAddTraits(cal.isDate(d, inSameDayAs: chosen) ? .isSelected : [])
                        }
                    }
                }
            }
            // 選到那一天的交易
            Button { dayRecords = DayRecords(day: cal.startOfDay(for: chosen)) } label: {
                HStack {
                    Text(chosen.formatted(.dateTime.month().day().weekday().locale(.zh))).foregroundStyle(.primary)
                    Spacer()
                    Text("記帳 \(stats.count(on: chosen)) 筆").fontWeight(.bold).foregroundStyle(.primary)
                    if stats.count(on: chosen) > 0 { LIcon("chevron.right").font(.app(.footnote, .semibold)).foregroundStyle(.textTertiary) }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.press)
            .disabled(stats.count(on: chosen) == 0)
            .font(.app(.subheadline))
        }
    }
}

// MARK: - 記帳統計

/// 以交易日期計算（補記過去的日子也算）；日期在明天以後的不算
struct RecordStats {
    let total: Int, thisMonth: Int, today: Int, activeDays: Int, streak: Int
    private let perDay: [Date: Int]

    init(_ transactions: [Transaction], now: Date = .now) {
        let cal = Calendar.current
        let start = cal.startOfDay(for: now)
        var counts: [Date: Int] = [:]
        for t in transactions {
            let d = cal.startOfDay(for: t.date)
            if d <= start { counts[d, default: 0] += 1 }
        }
        // 今天還沒記也不算斷，從昨天往回數
        var day = start, n = 0
        if counts[day] == nil { day = cal.date(byAdding: .day, value: -1, to: day)! }
        while counts[day] != nil { n += 1; day = cal.date(byAdding: .day, value: -1, to: day)! }
        total = transactions.count
        thisMonth = counts.reduce(0) { cal.isDate($1.key, equalTo: now, toGranularity: .month) ? $0 + $1.value : $0 }
        today = counts[start] ?? 0
        activeDays = counts.count
        streak = n
        perDay = counts
    }

    func count(on day: Date) -> Int { perDay[Calendar.current.startOfDay(for: day)] ?? 0 }
}

// MARK: - 某一天的交易

struct DayRecordsView: View {
    let day: Date
    @Environment(\.dismiss) private var dismiss
    @Query private var transactions: [Transaction]
    @State private var editing: Transaction?

    init(day: Date) {
        self.day = day
        let start = day, end = Calendar.current.date(byAdding: .day, value: 1, to: day)!
        _transactions = Query(filter: #Predicate<Transaction> { $0.date >= start && $0.date < end }, sort: \Transaction.date, order: .reverse)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if transactions.isEmpty {
                        EmptyState("這天沒有交易", icon: "tray").frame(maxWidth: .infinity).padding(.top, 40)
                    } else {
                        SectionBox(header: day.formatted(.dateTime.month().day().weekday().locale(.zh)), horizontalPadding: 0) {
                            VStack(spacing: 0) {
                                ForEach(Array(transactions.enumerated()), id: \.element.id) { i, t in
                                    if i > 0 { Divider().padding(.horizontal, 16) }
                                    TransactionItem(transaction: t, detail: { $0.date.formatted(.dateTime.hour().minute().locale(.zh)) }) { editing = t }
                                }
                            }
                        }
                    }
                }
                .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28).hingeCentered()
            }
            .systemSwipeContainer()
            .themedBackground(title: "記帳紀錄")
            .navigationTitle("記帳紀錄")
            .ownBarItems([OwnBarButton(title: "完成", icon: "checkmark") { dismiss() }], back: false)
            .sheet(item: $editing) { EditTransactionView(transaction: $0) }
        }
    }
}
