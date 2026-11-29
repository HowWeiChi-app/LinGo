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

    // MARK: 鍵盤聚焦控制

    private enum Field: Hashable {
        case amount, note, tags
    }
    @FocusState private var focusedField: Field?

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

    // MARK: 帳戶標籤（依交易類型）

    private var fromAccountLabel: String {
        switch transactionType {
        case .transfer: return "轉出帳戶"
        case .income:   return "入帳帳戶"
        case .expense:  return "支付帳戶"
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

    // MARK: 選單選項

    private var categoryOptions: [(label: String, value: Category?)] {
        var options: [(label: String, value: Category?)] = [(label: "未分類", value: nil)]
        options += categories
            .filter { $0.isExpense == (transactionType == .expense) }
            .map { (label: $0.name, value: Optional($0)) }
        return options
    }

    private var accountOptions: [(label: String, value: Account?)] {
        var options: [(label: String, value: Account?)] = [(label: "請選擇帳戶", value: nil)]
        options += accounts.map { (label: $0.name, value: Optional($0)) }
        return options
    }

    private var recurrenceOptions: [(label: String, value: RecurrenceType)] {
        RecurrenceType.allCases
            .filter { $0 != .none }
            .map { (label: $0.rawValue, value: $0) }
    }

    // MARK: Body

    var body: some View {
        NavigationStack {
            Form {

                // MARK: 交易類型

                Section("交易類型") {
                    // 分段選擇器是 UIKit 元件，字體由 applyUIKitAppearance 設定
                    Picker("交易類型", selection: $transactionType) {
                        ForEach(TransactionType.allCases, id: \.self) { type in
                            Text(type.rawValue).tag(type)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Color.appCard)

                // MARK: 金額

                Section("金額") {

                    HStack {
                        Text("$")
                            .appFont(.title)
                            .bold()
                            .foregroundStyle(Color.appTextTitle)

                        TextField("0", text: $amountString)
                            .appFont(.title2)
                            .focused($focusedField, equals: .amount)
#if os(iOS)
                            .keyboardType(.numberPad)
#endif

                        if focusedField == .amount {
                            KeyboardDismissCheckmark { focusedField = nil }
                        }
                    }
                }
                .listRowBackground(Color.appCard)

                // MARK: 財務對接

                Section("主要資訊") {

                    // 轉帳不需要分類
                    if transactionType != .transfer {
                        AppMenuPicker(
                            title: "分類",
                            options: categoryOptions,
                            selection: $selectedCategory
                        )
                    }

                    AppMenuPicker(
                        title: fromAccountLabel,
                        options: accountOptions,
                        selection: $selectedFromAccount
                    )

                    if transactionType == .transfer {
                        AppMenuPicker(
                            title: "轉入帳戶",
                            options: accountOptions,
                            selection: $selectedToAccount
                        )
                    }
                }
                .listRowBackground(Color.appCard)

                // MARK: 進階詳細資訊

                Section("詳細資訊") {

                    DatePicker("交易時間", selection: $transactionDate)
                        .appFont(.body)

                    TextField("商店名稱", text: $noteString)
                        .focused($focusedField, equals: .note)
                        .submitLabel(.done)

                    TextField("備註", text: $tagsString)
                        .focused($focusedField, equals: .tags)
                        .submitLabel(.done)

                    Toggle("設為訂閱", isOn: $isRecurring)

                    if isRecurring {
                        AppMenuPicker(
                            title: "重複週期",
                            options: recurrenceOptions,
                            selection: $recurrence
                        )
                    }
                }
                .listRowBackground(Color.appCard)
            }
            .navigationTitle("記帳")
            .scrollContentBackground(.hidden)
            .background(Color.appBackground.ignoresSafeArea())
            .onSubmit { focusedField = nil }

            // MARK: Toolbar

            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("儲存") { saveTransaction() }
                        .foregroundStyle(Color.appTextStriking)
                        .disabled(!canSave)
                }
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
        .tint(Color.appTextStriking)   // 蓋掉從 TabView 繼承的 appCard tint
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
            let amount = Double(amountString),
            let fromAccount = selectedFromAccount
        else { return }

        if transactionType == .transfer, selectedToAccount == nil { return }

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

        resetForm()
        recurrence = .monthly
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
