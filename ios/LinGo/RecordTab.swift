import SwiftUI
import SwiftData

// MARK: - 記帳分頁（獨立頁面，非彈窗）

struct RecordTab: View {
    @Environment(\.modelContext) private var modelContext
    @State private var recurrence: RecurrenceType = .monthly

    // 分類依 order 排序（自訂順序）
    @Query(sort: \Category.order)
    private var categories: [Category]

    @Query(sort: \Account.name)
    private var accounts: [Account]

    // MARK: 基本交易資訊

    @State private var transactionType: TransactionType = .expense
    @State private var amountString = ""
    @State private var noteString = ""

    @State private var selectedCategory: Category?
    @State private var selectedFromAccount: Account?
    @State private var selectedToAccount: Account?

    @State private var transactionDate = Date()
    @State private var tagsString = ""
    @State private var isRecurring = false
    @State private var notice: String?

    // MARK: 鍵盤聚焦控制

    @FocusState private var focusedField: TransactionField?

    // MARK: 儲存條件

    private var canSave: Bool {
        guard !amountString.isEmpty, Double(amountString) != nil else { return false }

        if transactionType == .transfer {
            return selectedFromAccount != nil
                && selectedToAccount != nil
                && selectedFromAccount != selectedToAccount
        } else {
            return selectedFromAccount != nil
        }
    }

    // MARK: 預設值來源

    /// 預設帳戶：優先現金
    private var defaultAccount: Account? {
        accounts.first { $0.type == .cash } ?? accounts.first
    }

    /// 預設分類：當前類型中優先「餐費」，否則第一個
    private func defaultCategory(for type: TransactionType) -> Category? {
        let pool = categories.filter { $0.isExpense == (type == .expense) }
        return pool.first { $0.name == "餐費" } ?? pool.first
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            ScrollView {
                TransactionFields(type: $transactionType, amount: $amountString, category: $selectedCategory,
                                  fromAccount: $selectedFromAccount, toAccount: $selectedToAccount,
                                  date: $transactionDate, note: $noteString, tags: $tagsString,
                                  isRecurring: $isRecurring, recurrence: $recurrence,
                                  categories: categories, accounts: accounts, focus: $focusedField)
                    .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28).hingeCentered()
            }
            .scrollDismissesKeyboard(.immediately)
            .scrollsToTopOnReselect(.add)
            .navigationTitle("記帳")
            .themedBackground(title: "記帳", tabRoot: true)
            .ownBarItems(canSave ? [OwnBarButton(title: "儲存", icon: "checkmark", showsTitle: true) { saveTransaction() }] : [], back: false)
            .appAlert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
                Button("好") { notice = nil }
            }

            // MARK: 預設值

            .onAppear {
                dropDeletedSelections()
                if selectedFromAccount == nil { selectedFromAccount = defaultAccount }
                if selectedCategory == nil {
                    selectedCategory = defaultCategory(for: transactionType)
                }
            }
            .onChange(of: accounts) { _, _ in dropDeletedSelections() }
            .onChange(of: categories) { _, _ in dropDeletedSelections() }
            .onChange(of: transactionType) { _, newType in
                if newType == .transfer {
                    selectedCategory = nil
                } else {
                    selectedCategory = defaultCategory(for: newType)
                }
            }
        }
    }

    // MARK: 清掉已刪除的選取

    /// 帳戶或分類被刪掉（含清除所有資料）後換回預設值，避免指向不存在的資料
    private func dropDeletedSelections() {
        if let account = selectedFromAccount, !accounts.contains(account) {
            selectedFromAccount = defaultAccount
        }
        if let account = selectedToAccount, !accounts.contains(account) {
            selectedToAccount = nil
        }
        if let category = selectedCategory, !categories.contains(category) {
            selectedCategory = defaultCategory(for: transactionType)
        }
    }

    // MARK: 儲存交易

    private func saveTransaction() {

        focusedField = nil

        guard
            canSave,
            let amount = Double(amountString),
            let fromAccount = selectedFromAccount
        else { return }

        let tags = tagsString
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        // 轉帳不帶分類
        let finalCategory: Category? = (transactionType == .transfer) ? nil : selectedCategory

        let newTransaction = Transaction(
            type: transactionType,
            amount: amount,
            date: transactionDate,
            note: noteString,
            tags: tags,
            isRecurring: isRecurring,
            category: finalCategory,
            fromAccount: fromAccount,
            toAccount: selectedToAccount
        )

        newTransaction.applyBalanceEffect()
        if isRecurring {
            newTransaction.recurrence = recurrence
            newTransaction.nextDueDate = recurrence.nextDate(after: transactionDate)
        }
        modelContext.insert(newTransaction)
        try? modelContext.save()
        Task { await Reminders.recordedToday() }

        let saved = "已新增\(transactionType.rawValue) $\(Int(amount).formatted())"
        resetForm()
        recurrence = .monthly
        withAnimation { notice = saved }
    }

    private func resetForm() {
        transactionType = .expense
        amountString = ""
        noteString = ""
        tagsString = ""
        isRecurring = false
        transactionDate = Date()
        selectedCategory = defaultCategory(for: .expense)
        selectedFromAccount = defaultAccount
        selectedToAccount = nil
    }
}
