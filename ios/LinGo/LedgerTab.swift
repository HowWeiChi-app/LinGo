import SwiftUI
import SwiftData

// MARK: - 主視圖：帳本歷史與篩選

struct LedgerTab: View {
    @Environment(\.modelContext) private var modelContext
    @State private var editingTransaction: Transaction?

    @Query(sort: \Transaction.date, order: .reverse)
    private var allTransactions: [Transaction]

    @Query(sort: \Category.order)
    private var categories: [Category]

    // MARK: 狀態控制

    @State private var searchText = ""
    @State private var selectedType: TransactionType? = nil       // nil = 全部
    @State private var selectedCategory: Category? = nil          // nil = 全部

    // MARK: 篩選選單選項

    private var typeOptions: [(TransactionType?, String)] {
        [(nil, "全部 \(allTransactions.count)")] + TransactionType.allCases.map { ($0, $0.rawValue) }
    }

    /// 分類選單依「類型」連動：支出→支出分類、收入→收入分類、轉帳→只有全部、全部→所有分類
    private var categoryOptions: [(label: String, value: Category?)] {
        let all: [(label: String, value: Category?)] = [(label: "全部", value: nil)]

        switch selectedType {
        case .expense:
            return all + categories.filter { $0.isExpense }
                .map { (label: $0.name, value: Optional($0)) }
        case .income:
            return all + categories.filter { !$0.isExpense }
                .map { (label: $0.name, value: Optional($0)) }
        case .transfer:
            return all                                   // 轉帳無分類
        case nil:
            return all + categories
                .map { (label: $0.name, value: Optional($0)) }
        }
    }

    // MARK: 篩選後的交易資料

    var filteredTransactions: [Transaction] {
        allTransactions.filter { transaction in
            let matchSearch =
                searchText.isEmpty ||
                transaction.note.localizedCaseInsensitiveContains(searchText)

            let matchType     = selectedType.map     { transaction.type == $0 }     ?? true
            let matchCategory = selectedCategory.map { transaction.category == $0 } ?? true

            return matchSearch && matchType && matchCategory
        }
    }

    /// 依日期分組，新的在前（交易本來就照時間排好）
    private var dayGroups: [(day: Date, items: [Transaction])] {
        var groups: [(day: Date, items: [Transaction])] = []
        for tx in filteredTransactions {
            let day = Calendar.current.startOfDay(for: tx.date)
            if groups.last?.day == day { groups[groups.count - 1].items.append(tx) } else { groups.append((day, [tx])) }
        }
        return groups
    }

    // MARK: Body

    var body: some View {
        let groups = dayGroups
        NavigationStack {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 18) {
                    SearchRow(text: $searchText, prompt: "搜尋備註、商店或標籤", inList: false)
                    OutlinedSegmentedPicker(selection: $selectedType, options: typeOptions)
                    if groups.isEmpty {
                        if allTransactions.isEmpty {
                            EmptyState("尚無交易", icon: "tray", message: "請至「記帳」新增第一筆。").padding(.vertical, 40)
                        } else {
                            EmptyState("沒有符合篩選條件的交易", icon: "magnifyingglass").padding(.vertical, 40)
                        }
                    }
                    ForEach(groups, id: \.day) { group in
                        SectionBox(header: dayLabel(group.day), horizontalPadding: 0) {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(group.items.enumerated()), id: \.element.persistentModelID) { i, tx in
                                    if i > 0 { Divider().padding(.horizontal, 16) }
                                    SwipeToDeleteRow(edgeInset: 16, onTap: { editingTransaction = tx }, onDelete: { delete(tx) }) {
                                        row(tx)
                                    }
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
            .scrollsToTopOnReselect(.ledger)
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("帳本")
            .themedBackground(title: "帳本", tabRoot: true)
            // 轉帳沒有分類，不放選單；有在篩選時圖示換成實心
            .ownBarItems([], menu: selectedType == .transfer ? nil
                         : ("分類", selectedCategory == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"), back: false) {
                AppChoices(selection: $selectedCategory, options: categoryOptions)
            }
            // 切換類型時，重設分類為「全部」（避免殘留不屬於該類型的分類）
            .onChange(of: selectedType) { _, _ in
                selectedCategory = nil
            }
            .onChange(of: categories) { _, newCategories in
                if let category = selectedCategory, !newCategories.contains(category) {
                    selectedCategory = nil
                }
            }
            .sheet(item: $editingTransaction) { tx in
                EditTransactionView(transaction: tx)
            }
        }
    }

    private func row(_ tx: Transaction) -> some View {
        TransactionRow(transaction: tx, detail: detail(tx), opens: true)
    }

    private func detail(_ tx: Transaction) -> String {
        guard !tx.isDeleted, tx.modelContext != nil else { return "" }
        return "\(tx.fromAccount?.name ?? "未知帳戶")・" + tx.date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: .zh))
    }

    private func dayLabel(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "今天" }
        if cal.isDateInYesterday(d) { return "昨天" }
        let style = Date.FormatStyle().month().day().locale(.zh)
        return d.formatted(cal.isDate(d, equalTo: .now, toGranularity: .year) ? style : style.year())
    }

    // MARK: 刪除交易

    private func delete(_ tx: Transaction) {
        tx.revertBalanceEffect()      // 先還原餘額
        modelContext.delete(tx)
        try? modelContext.save()
    }
}
