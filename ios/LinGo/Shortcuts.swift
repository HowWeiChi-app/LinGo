import AppIntents
import SwiftData
import Foundation

// MARK: - 帳戶實體（供捷徑下拉選擇）

struct AccountEntity: AppEntity {
    let id: String      // 用帳戶名稱當識別
    let name: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "帳戶"
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    static var defaultQuery = AccountQuery()
}

struct AccountQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [AccountEntity] {
        try allAccounts().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [AccountEntity] {
        try allAccounts()
    }

    @MainActor
    private func allAccounts() throws -> [AccountEntity] {
        let context = DataController.shared.mainContext
        return try context
            .fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.name)]))
            .map { AccountEntity(id: $0.name, name: $0.name) }
    }
}

// MARK: - 分類實體（只提供支出分類）

struct CategoryEntity: AppEntity {
    let id: String      // 用分類名稱當識別
    let name: String

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "分類"
    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    static var defaultQuery = CategoryQuery()
}

struct CategoryQuery: EntityQuery {
    @MainActor
    func entities(for identifiers: [String]) async throws -> [CategoryEntity] {
        try expenseCategories().filter { identifiers.contains($0.id) }
    }

    @MainActor
    func suggestedEntities() async throws -> [CategoryEntity] {
        try expenseCategories()
    }

    @MainActor
    private func expenseCategories() throws -> [CategoryEntity] {
        let context = DataController.shared.mainContext
        return try context
            .fetch(FetchDescriptor<Category>())
            .filter { $0.isExpense }
            .sorted { $0.order < $1.order }
            .map { CategoryEntity(id: $0.name, name: $0.name) }
    }
}

// MARK: - 唯一動作：記一筆支出

struct AddExpenseIntent: AppIntent {
    static var title: LocalizedStringResource = "記一筆支出"
    static var description = IntentDescription("快速記錄一筆支出。")

    @Parameter(title: "金額")
    var amount: Double

    @Parameter(title: "分類")
    var category: CategoryEntity?

    @Parameter(title: "支付帳戶（預設 VISA）")
    var account: AccountEntity?

    @Parameter(title: "商店名稱/消費品項（可留空）", default: "")
    var item: String

    @Parameter(title: "交易日期（MM/DD，留空用今天）", default: "")
    var dateText: String

    @Parameter(title: "交易時間（HH:mm，留空用現在）", default: "")
    var timeText: String

    static var parameterSummary: some ParameterSummary {
        Summary("記一筆支出 \(\.$amount) 元") {
            \.$category
            \.$account
            \.$item
            \.$dateText
            \.$timeText
        }
    }

    /// 用「今年 + MM/DD + HH:mm」組出日期；缺的部分用現在補
    private func resolvedDate() -> Date {
        let cal = Calendar.current
        let now = Date()
        let d = dateText.trimmingCharacters(in: .whitespaces)
        let t = timeText.trimmingCharacters(in: .whitespaces)
        if d.isEmpty && t.isEmpty { return now }

        var comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: now)

        if !d.isEmpty {
            let parts = d.split(separator: "/")
            if parts.count == 2, let m = Int(parts[0]), let day = Int(parts[1]) {
                comps.month = m
                comps.day = day
            }
        }
        if !t.isEmpty {
            let parts = t.split(separator: ":")
            if parts.count == 2, let h = Int(parts[0]), let min = Int(parts[1]) {
                comps.hour = h
                comps.minute = min
            }
        }
        comps.second = 0
        return cal.date(from: comps) ?? now
    }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let context = DataController.shared.mainContext

        let accounts = try context.fetch(FetchDescriptor<Account>(sortBy: [SortDescriptor(\.name)]))
        guard !accounts.isEmpty else {
            return .result(dialog: "找不到任何帳戶，請先在 App 內新增帳戶。")
        }

        // 支付帳戶：有選用選的 → 沒選用 VISA → 都沒有用第一個
        let payAccount: Account
        if let name = account?.name, let found = accounts.first(where: { $0.name == name }) {
            payAccount = found
        } else if let visa = accounts.first(where: { $0.name == "VISA" }) {
            payAccount = visa
        } else {
            payAccount = accounts.first!
        }

        // 分類：有選就配對支出分類，否則未分類（nil）
        var matchedCategory: Category? = nil
        if let name = category?.name {
            matchedCategory = try context.fetch(FetchDescriptor<Category>())
                .first { $0.isExpense && $0.name == name }
        }

        let tx = Transaction(
            type: .expense,
            amount: amount,
            date: resolvedDate(),
            note: item,                 // 商店/品項 → note，可留空
            tags: [],
            isRecurring: false,
            category: matchedCategory,
            fromAccount: payAccount,
            toAccount: nil
        )
        context.insert(tx)
        tx.applyBalanceEffect()
        try context.save()
        await Reminders.recordedToday()

        let categoryName = matchedCategory?.name ?? "未分類"
        return .result(dialog: "已從「\(payAccount.name)」記一筆 \(categoryName) 支出 \(Int(amount)) 元。")
    }
}

// MARK: - 對外公開的捷徑

struct LinGoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: AddExpenseIntent(),
            phrases: [
                "用 \(.applicationName) 記帳",
                "在 \(.applicationName) 記一筆支出"
            ],
            shortTitle: "記一筆支出",
            systemImageName: "plus.circle"
        )
    }
}
