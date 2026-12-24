import SwiftUI
import SwiftData

// MARK: - 主視圖：帳本歷史與篩選

enum TransactionSort: String, CaseIterable { case newest = "最新在前", oldest = "最舊在前", amount = "金額由高到低" }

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

    @AppStorage("ledgerSort") private var sort = TransactionSort.newest
    @State private var selecting = false
    @State private var selection = Set<PersistentIdentifier>()
    @State private var confirmBulkDelete = false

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
        // 打的每個詞都要出現，順序不拘；店名和備註都找
        let parts = searchText.split(separator: " ").map(String.init)
        return allTransactions.filter { transaction in
            let matchSearch = parts.allSatisfy { p in
                transaction.note.localizedCaseInsensitiveContains(p)
                    || transaction.tags.contains { $0.localizedCaseInsensitiveContains(p) }
            }

            let matchType     = selectedType.map     { transaction.type == $0 }     ?? true
            let matchCategory = selectedCategory.map { transaction.category == $0 } ?? true

            return matchSearch && matchType && matchCategory
        }
    }

    /// 選取的、而且現在看得到的：換了篩選之後，看不到的不會被一起刪掉
    private var picked: [Transaction] { selection.isEmpty ? [] : filteredTransactions.filter { selection.contains($0.persistentModelID) } }

    /// 依日期分組（交易本來就照時間排好，新的在前）
    private var dayGroups: [(day: Date, items: [Transaction])] {
        var groups: [(day: Date, items: [Transaction])] = []
        for tx in sort == .oldest ? filteredTransactions.reversed() : filteredTransactions {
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
                    SearchRow(text: $searchText, prompt: "搜尋商店或備註", inList: false).tourSpot("ledger")
                    OutlinedSegmentedPicker(selection: $selectedType, options: typeOptions)
                    if groups.isEmpty {
                        if allTransactions.isEmpty {
                            EmptyState("尚無交易", icon: "tray", message: "請至「記帳」新增第一筆。").padding(.vertical, 40)
                        } else if searchText.isEmpty {
                            EmptyState("沒有符合篩選條件的交易", icon: "magnifyingglass").padding(.vertical, 40)
                        }
                    }
                    if sort == .amount {   // 照金額排就不分日期
                        if !groups.isEmpty { section(nil, filteredTransactions.sorted { $0.amount > $1.amount }) }
                    } else {
                        ForEach(groups, id: \.day) { section(dayLabel($0.day), $0.items) }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .hingeCentered()
            }
            .overlay {
                if !searchText.isEmpty, groups.isEmpty, !allTransactions.isEmpty {
                    EmptyState("查無「\(searchText)」", icon: "magnifyingglass")
                }
            }
            .systemSwipeContainer()
            .scrollsToTopOnReselect(.ledger)
            .scrollDismissesKeyboard(.immediately)
            .navigationTitle("帳本")
            .themedBackground(title: "帳本", tabRoot: true)
            // 有在篩選分類時圖示換成實心
            .ownBarItems(allTransactions.isEmpty ? [] : [OwnBarButton(title: selecting ? "完成" : "選取", icon: selecting ? "checkmark" : "checklist") {
                selecting.toggle(); selection = []
            }], menu: ("排序與篩選", selectedCategory == nil ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill"),
                         menuFirst: true, back: false) {
                AppMenuHeader("排序")
                AppChoices(selection: $sort, options: TransactionSort.allCases.map { ($0.rawValue, $0) })
                if selectedType != .transfer {   // 轉帳沒有分類
                    AppMenuHeader("分類")
                    AppChoices(selection: $selectedCategory, options: categoryOptions)
                }
            }
            // above the tab bar: a bottom toolbar here is drawn underneath it
            .safeAreaInset(edge: .bottom) {
                if selecting && !picked.isEmpty {
                    HStack {
                        Spacer()
                        Button("刪除 \(picked.count) 筆", pulso: "trash", role: .destructive) { confirmBulkDelete = true }
                            .buttonStyle(PillButtonStyle(foreground: .red)).fixedSize()
                    }
                    .font(.app(.body))
                    .controlSize(.large)
                    .padding(.horizontal, 20)
                    .padding(.bottom, 8)
                }
            }
            .appAlert("刪除 \(picked.count) 筆交易？", isPresented: $confirmBulkDelete) {
                Button("刪除", role: .destructive) { modelContext.remove(picked); selecting = false; selection = [] }
                Button("取消", role: .cancel) {}
            } message: { Text("帳戶餘額會一併還原，且無法復原刪除的交易。") }
            // 全部刪光時，右上角的「完成」會跟著消失
            .onChange(of: allTransactions.isEmpty) { _, empty in if empty { selecting = false; selection = [] } }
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

    private func section(_ header: String?, _ items: [Transaction]) -> some View {
        SectionBox(header: header, horizontalPadding: 0) {
            LazyVStack(spacing: 0) {
                ForEach(Array(items.enumerated()), id: \.element.persistentModelID) { i, tx in
                    if i > 0 { Divider().padding(.horizontal, 16) }
                    TransactionItem(transaction: tx, detail: detail, selected: selecting ? selection.contains(tx.persistentModelID) : nil,
                                    pick: { toggle(tx) }) { editingTransaction = tx }
                }
            }
        }
    }

    private func toggle(_ tx: Transaction) {
        if selection.contains(tx.persistentModelID) { selection.remove(tx.persistentModelID) } else { selection.insert(tx.persistentModelID) }
    }

    private func detail(_ tx: Transaction) -> String {
        "\(tx.fromAccount?.name ?? "未知帳戶")・" + tx.date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: .zh))
    }

    private func dayLabel(_ d: Date) -> String {
        let cal = Calendar.current
        if cal.isDateInToday(d) { return "今天" }
        if cal.isDateInYesterday(d) { return "昨天" }
        let style = Date.FormatStyle().month().day().locale(.zh)
        return d.formatted(cal.isDate(d, equalTo: .now, toGranularity: .year) ? style : style.year())
    }

}
