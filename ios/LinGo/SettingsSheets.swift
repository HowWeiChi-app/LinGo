import SwiftUI
import SwiftData

// MARK: - 新增帳戶 Sheet（獨立 @FocusState）

struct AddAccountSheet: View {
    @Environment(\.dismiss) private var dismiss

    @State private var name = ""
    @State private var type: AccountType = .cash
    @State private var balance = ""

    /// 由 SettingsTab 傳入，負責實際寫入 SwiftData
    let onSave: (String, AccountType, Double) -> Void

    private enum Field: Hashable {
        case name, balance
    }
    @FocusState private var focusedField: Field?

    private var typeOptions: [(label: String, value: AccountType)] {
        AccountType.allCases.map { (label: $0.rawValue, value: $0) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("帳戶或信用卡名稱 (如: VISA)", text: $name)
                        .focused($focusedField, equals: .name)
                        .submitLabel(.done)

                    AppMenuPicker(
                        title: "帳戶資產類別",
                        options: typeOptions,
                        selection: $type
                    )

                    HStack {
                        TextField("初始餘額 / 目前已刷卡金額", text: $balance)
                            .focused($focusedField, equals: .balance)
#if os(iOS)
                            .keyboardType(.numberPad)
#endif
                        if focusedField == .balance {
                            KeyboardDismissCheckmark { focusedField = nil }
                        }
                    }
                } header: {
                    Text("新增帳戶")
                }
                .listRowBackground(Color.appCard)
            }
            .navigationTitle("新增資產卡片")
            .scrollContentBackground(.hidden)
            .background(Color.appBackground.ignoresSafeArea())
            .onSubmit { focusedField = nil }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(Color.appTextStriking)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("儲存") {
                        onSave(name, type, Double(balance) ?? 0)
                        dismiss()
                    }
                    .foregroundStyle(Color.appTextStriking)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .tint(Color.appTextStriking)
    }
}


// MARK: - 預算設定 Sheet（獨立 @FocusState）

struct BudgetSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Query private var transactions: [Transaction]

    @State private var amount: String

    /// 由 SettingsTab 傳入，負責實際寫入 SwiftData
    let onSave: (Double) -> Void

    @FocusState private var isFocused: Bool

    init(initialAmount: Int, onSave: @escaping (Double) -> Void) {
        _amount = State(initialValue: String(initialAmount))
        self.onSave = onSave
    }

    // MARK: 建議預算計算

    private var expenseTransactions: [Transaction] {
        transactions.filter { $0.type == .expense }
    }

    /// 歷史消費總額
    private var totalExpense: Double {
        expenseTransactions.reduce(0) { $0 + $1.amount }
    }

    /// 歷史有記錄的天數（去重）
    private var recordedDays: Int {
        Set(expenseTransactions.map { Calendar.current.startOfDay(for: $0.date) }).count
    }

    /// 建議預算 = 總額 / 天數 * 30，四捨五入到百位，並限制在 6500–7500
    private var suggestedBudget: Int? {
        guard recordedDays > 0, totalExpense > 0 else { return nil }
        let raw = totalExpense / Double(recordedDays) * 30
        let rounded = (raw / 100).rounded() * 100          // 到百位
        let clamped = min(max(rounded, 6500), 7500)        // 夾在 6500–7500
        return Int(clamped)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack {
                        TextField("預算金額", text: $amount)
                            .focused($isFocused)
#if os(iOS)
                            .keyboardType(.numberPad)
#endif
                        if isFocused {
                            KeyboardDismissCheckmark { isFocused = false }
                        }
                    }
                } header: {
                    Text("請輸入每月可用最高消費總額度")
                } footer: {
                    if let suggested = suggestedBudget {
                        Button {
                            amount = String(suggested)
                            isFocused = false
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("建議預算：$\(suggested)（點此套用）")
                                    .appFont(.footnote)
                                    .foregroundStyle(Color.appTextStriking)
                                Text("依過去 \(recordedDays) 天、共消費 $\(Int(totalExpense)) 推算。")
                                    .appFont(.caption2)
                                    .foregroundStyle(Color.appTextBody.opacity(0.7))
                                if recordedDays < 30 {
                                    Text("採樣天數過少可能影響建議")
                                        .appFont(.caption2)
                                        .foregroundStyle(Color.appTextBody.opacity(0.7))
                                    }
                            }
                        }
                        .buttonStyle(.plain)
                    } else {
                        Text("尚無足夠的消費紀錄可供建議。")
                            .appFont(.footnote)
                            .foregroundStyle(Color.appTextBody.opacity(0.7))
                    }
                }
                .listRowBackground(Color.appCard)
            }
            .navigationTitle("配置預算上限")
            .scrollContentBackground(.hidden)
            .background(Color.appBackground.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(Color.appTextStriking)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("更新") {
                        onSave(Double(amount) ?? 10000)
                        dismiss()
                    }
                    .foregroundStyle(Color.appTextStriking)
                }
            }
        }
        .tint(Color.appTextStriking)
    }
}

// MARK: - 編輯帳戶 Sheet

struct EditAccountSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var modelContext

    let account: Account

    @State private var name: String
    @State private var type: AccountType
    @State private var balance: String
    @FocusState private var balanceFocused: Bool

    init(account: Account) {
        self.account = account
        _name = State(initialValue: account.name)
        _type = State(initialValue: account.type)
        _balance = State(initialValue: account.balance.plainString)
    }

    private var typeOptions: [(label: String, value: AccountType)] {
        AccountType.allCases.map { (label: $0.rawValue, value: $0) }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("帳戶名稱", text: $name)

                    AppMenuPicker(
                        title: "帳戶資產類別",
                        options: typeOptions,
                        selection: $type
                    )

                    HStack {
                        TextField("目前餘額", text: $balance)
                            .focused($balanceFocused)
#if os(iOS)
                            .keyboardType(.decimalPad)
#endif
                        if balanceFocused {
                            KeyboardDismissCheckmark { balanceFocused = false }
                        }
                    }
                } footer: {
                    Text("信用卡請填「目前已刷金額」。這裡直接修改餘額，不會新增交易紀錄。")
                        .appFont(.footnote)
                }
                .listRowBackground(Color.appCard)
            }
            .navigationTitle("編輯帳戶")
            .navigationBarTitleDisplayMode(.inline)
            .scrollContentBackground(.hidden)
            .background(Color.appBackground.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("取消") { dismiss() }
                        .foregroundStyle(Color.appTextStriking)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("儲存") {
                        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
                        if !trimmed.isEmpty { account.name = trimmed }
                        account.type = type
                        account.balance = Double(balance) ?? account.balance
                        try? modelContext.save()
                        dismiss()
                    }
                    .foregroundStyle(Color.appTextStriking)
                    .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .tint(Color.appTextStriking)
    }
}
