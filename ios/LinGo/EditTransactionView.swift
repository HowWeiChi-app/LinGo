import SwiftUI
import SwiftData

struct EditTransactionView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    @Query(sort: \Category.order) private var categories: [Category]
    @Query(sort: \Account.name) private var accounts: [Account]

    let transaction: Transaction

    @State private var type: TransactionType
    @State private var amountString: String
    @State private var note: String
    @State private var tagsString: String
    @State private var date: Date
    @State private var category: Category?
    @State private var fromAccount: Account?
    @State private var toAccount: Account?
    @State private var isRecurring: Bool
    @State private var recurrence: RecurrenceType

    @FocusState private var amountFocused: Bool

    init(transaction: Transaction) {
        self.transaction = transaction
        _type = State(initialValue: transaction.type)
        _amountString = State(initialValue: transaction.amount.plainString)
        _note = State(initialValue: transaction.note)
        _tagsString = State(initialValue: transaction.tags.joined(separator: ", "))
        _date = State(initialValue: transaction.date)
        _category = State(initialValue: transaction.category)
        _fromAccount = State(initialValue: transaction.fromAccount)
        _toAccount = State(initialValue: transaction.toAccount)
        _isRecurring = State(initialValue: transaction.isRecurring)
        _recurrence = State(initialValue: transaction.recurrence == .none ? .monthly : transaction.recurrence)
    }

    private var canSave: Bool {
        guard Double(amountString) != nil, fromAccount != nil else { return false }
        if type == .transfer {
            return toAccount != nil && toAccount != fromAccount
        }
        return true
    }

    // MARK: 帳戶標籤（依交易類型）

    private var fromAccountLabel: String {
        switch type {
        case .transfer: return "轉出帳戶"
        case .income:   return "入帳帳戶"
        case .expense:  return "支付帳戶"
        }
    }

    // MARK: 選單選項

    private var categoryOptions: [(label: String, value: Category?)] {
        var options: [(label: String, value: Category?)] = [(label: "未分類", value: nil)]
        options += categories
            .filter { $0.isExpense == (type == .expense) }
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

    var body: some View {
        NavigationStack {
            Form {
                Section("交易類型") {
                    // 分段選擇器是 UIKit 元件，字體由 applyUIKitAppearance 設定
                    Picker("交易類型", selection: $type) {
                        ForEach(TransactionType.allCases, id: \.self) { t in
                            Text(t.rawValue).tag(t)
                        }
                    }
                    .pickerStyle(.segmented)
                }
                .listRowBackground(Color.appCard)

                Section("金額") {
                    HStack {
                        Text("$").appFont(.title).bold().foregroundStyle(Color.appTextTitle)
                        TextField("0", text: $amountString)
                            .appFont(.title2)
                            .focused($amountFocused)
#if os(iOS)
                            .keyboardType(.numberPad)
#endif
                        if amountFocused {
                            KeyboardDismissCheckmark { amountFocused = false }
                        }
                    }
                }
                .listRowBackground(Color.appCard)

                Section("主要資訊") {
                    if type != .transfer {
                        AppMenuPicker(
                            title: "分類",
                            options: categoryOptions,
                            selection: $category
                        )
                    }

                    AppMenuPicker(
                        title: fromAccountLabel,
                        options: accountOptions,
                        selection: $fromAccount
                    )

                    if type == .transfer {
                        AppMenuPicker(
                            title: "轉入帳戶",
                            options: accountOptions,
                            selection: $toAccount
                        )
                    }
                }
                .listRowBackground(Color.appCard)

                Section("詳細資訊") {
                    DatePicker("交易時間", selection: $date)
                        .appFont(.body)
                    TextField("商店名稱", text: $note)
                    TextField("備註", text: $tagsString)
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
            .navigationTitle("編輯交易")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .background(Color.appBackground.ignoresSafeArea())
            .onChange(of: type) { _, newType in
                if newType == .transfer { category = nil }
                else if category?.isExpense != (newType == .expense) { category = nil }
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(Color.appTextStriking)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("儲存") { save() }
                        .foregroundStyle(Color.appTextStriking)
                        .disabled(!canSave)
                }
            }
        }
        .tint(Color.appTextStriking)   // 蓋掉從 TabView 繼承的 appCard tint
    }

    private func save() {
        guard let amount = Double(amountString), let from = fromAccount else { return }

        // 1. 還原舊交易對餘額的影響
        transaction.revertBalanceEffect()

        // 2. 寫入新值
        transaction.type = type
        transaction.amount = amount
        transaction.date = date
        transaction.note = note
        transaction.tags = tagsString
            .components(separatedBy: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        transaction.category = (type == .transfer) ? nil : category
        transaction.fromAccount = from
        transaction.toAccount = (type == .transfer) ? toAccount : nil

        // 3. 重複設定
        if isRecurring {
            let changed = transaction.recurrence != recurrence
            transaction.isRecurring = true
            transaction.recurrence = recurrence
            if changed || transaction.nextDueDate == nil {
                transaction.nextDueDate = recurrence.nextDate(after: max(date, Date()))
            }
        } else {
            transaction.isRecurring = false
            transaction.recurrence = .none
            transaction.nextDueDate = nil
        }

        // 4. 套用新交易對餘額的影響
        transaction.applyBalanceEffect()

        try? modelContext.save()
        dismiss()
    }
}
