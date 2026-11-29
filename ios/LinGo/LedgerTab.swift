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

    private var typeOptions: [(label: String, value: TransactionType?)] {
        [(label: "全部", value: nil)] +
        TransactionType.allCases.map { (label: $0.rawValue, value: Optional($0)) }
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

    // MARK: Body

    var body: some View {
        NavigationStack {
            List {

                // MARK: 篩選（左類型、右分類）
                Section {
                    HStack {
                        // 左：類型
                        HStack(spacing: 6) {
                            Text("類型")
                                .appFont(.subheadline)
                                .foregroundStyle(Color.appTextBody)
                            AppMenuPicker(
                                title: "類型",
                                options: typeOptions,
                                selection: $selectedType,
                                showsTitle: false
                            )
                        }

                        Spacer()

                        // 右：分類
                        HStack(spacing: 6) {
                            Text("分類")
                                .appFont(.subheadline)
                                .foregroundStyle(Color.appTextBody)
                            AppMenuPicker(
                                title: "分類",
                                options: categoryOptions,
                                selection: $selectedCategory,
                                showsTitle: false
                            )
                        }
                    }
                    .listRowBackground(Color.appCard)
                } header: {
                    Text("篩選")
                }

                // MARK: 交易歷史
                if filteredTransactions.isEmpty {

                    Section("交易歷史") {
                        Text("沒有符合篩選條件的交易")
                            .foregroundStyle(Color.appTextBody.opacity(0.7))
                            .frame(maxWidth: .infinity, alignment: .center)
                            .listRowBackground(Color.appCard)
                    }

                } else {

                    Section("交易歷史") {
                        ForEach(filteredTransactions) { transaction in
                            transactionRow(transaction)
                                .contentShape(Rectangle())
                                .onTapGesture { editingTransaction = transaction }
                                .listRowBackground(Color.appCard)
                        }
                        .onDelete(perform: deleteTransactions)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(Color.appBackground.ignoresSafeArea())
            .navigationTitle("歷史")
            .searchable(
                text: $searchText,
                prompt: "搜尋備註、商店或標籤"
            )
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
        .tint(Color.appTextStriking)
    }

    // MARK: 交易列表單列

    private func transactionRow(
        _ transaction: Transaction
    ) -> some View {

        let isTransfer = transaction.type == .transfer

        return HStack {

            ZStack {
                Circle()
                    .fill(
                        (isTransfer
                         ? Color.appTextStriking
                         : Color(hex: transaction.category?.hexColor ?? "#999999"))
                        .opacity(0.2)
                    )
                    .frame(width: 40, height: 40)

                Image(systemName: isTransfer
                      ? "arrow.left.arrow.right"
                      : (transaction.category?.iconName ?? "questionmark.circle"))
                .foregroundStyle(isTransfer
                      ? Color.appTextStriking
                      : Color(hex: transaction.category?.hexColor ?? "#8E8E93"))
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(transactionTitle(transaction))
                    .appFont(.headline)
                    .foregroundStyle(Color.appTextTitle)

                HStack(spacing: 8) {
                    Text(transaction.fromAccount?.name ?? "未知帳戶")
                        .appFont(.caption2)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.appTextBody.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
                }
                .foregroundStyle(Color.appTextBody.opacity(0.7))
            }

            Spacer()

            VStack(alignment: .trailing, spacing: 4) {
                // 注意：要用 size:weight:design: 版本，.appFont(.system(...)) 會退回系統字體
                Text(amountText(transaction))
                    .appFont(size: 16, weight: .bold, design: .rounded)
                    .foregroundStyle(amountColor(transaction))

                Text(transaction.date.formatted(.dateTime.month().day()))
                    .appFont(.caption2)
                    .foregroundStyle(Color.appTextBody.opacity(0.7))
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: 顯示輔助

    private func transactionTitle(_ t: Transaction) -> String {
        if t.type == .transfer {
            return t.note.isEmpty ? "轉帳" : t.note
        }
        return t.note.isEmpty ? (t.category?.name ?? "未分類") : t.note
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

    // MARK: 刪除交易

    private func deleteTransactions(offsets: IndexSet) {
        let targets = offsets.map { filteredTransactions[$0] }
        for tx in targets {
            tx.revertBalanceEffect()      // 先還原餘額
            modelContext.delete(tx)
        }
        try? modelContext.save()
    }
}
