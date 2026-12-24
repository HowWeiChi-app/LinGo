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

    @FocusState private var focusedField: TransactionField?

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

    var body: some View {
        NavigationStack {
            ScrollView {
                TransactionFields(type: $type, amount: $amountString, category: $category,
                                  fromAccount: $fromAccount, toAccount: $toAccount,
                                  date: $date, note: $note, tags: $tagsString,
                                  isRecurring: $isRecurring, recurrence: $recurrence,
                                  categories: categories, accounts: accounts, focus: $focusedField)
                    .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28).hingeCentered()
            }
            .scrollDismissesKeyboard(.immediately)
            .themedBackground()
            .navigationTitle("編輯交易")
            .navigationBarTitleDisplayMode(.inline)
            .ownLeadingButton(icon: "xmark", label: "取消") { dismiss() }
            .ownBarItems(canSave ? [OwnBarButton(title: "儲存", icon: "checkmark") { save() }] : [], back: false)
            .onChange(of: type) { _, newType in
                if newType == .transfer { category = nil }
                else if category?.isExpense != (newType == .expense) { category = nil }
            }
        }
    }

    private func save() {
        guard canSave, let amount = Double(amountString), let from = fromAccount else { return }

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
