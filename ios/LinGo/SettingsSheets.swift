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
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SectionBox {
                        VStack(spacing: 0) {
                            TextField("帳戶或信用卡名稱 (如: VISA)", text: $name)
                                .focused($focusedField, equals: .name)
                                .submitLabel(.done)
                                .onSubmit { focusedField = nil }
                                .sectionRow()
                            Divider()
                            AppMenuPicker(title: "帳戶資產類別", selection: $type, options: typeOptions).sectionRow()
                            Divider()
                            AmountField(prompt: "初始餘額 / 目前已刷卡金額", text: $balance, focus: $focusedField, field: .balance).sectionRow()
                        }
                    }
                }
                .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28).hingeCentered()
            }
            .scrollDismissesKeyboard(.immediately)
            .themedBackground()
            .navigationTitle("新增帳戶")
            .navigationBarTitleDisplayMode(.inline)
            .ownLeadingButton(icon: "xmark", label: "取消") { dismiss() }
            .ownBarItems(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : [OwnBarButton(title: "儲存", icon: "checkmark") {
                onSave(name, type, Double(balance) ?? 0)
                dismiss()
            }], back: false)
        }
        .presentationDetents([.medium]).calmSheet()
    }
}


// MARK: - 預算設定 Sheet（獨立 @FocusState）

struct BudgetSheet: View {
    @Environment(\.dismiss) private var dismiss

    @Query private var transactions: [Transaction]

    @State private var amount: String

    /// 由 SettingsTab 傳入，負責實際寫入 SwiftData
    let onSave: (Double) -> Void

    private enum Field { case amount }
    @FocusState private var focusedField: Field?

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
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SectionBox(header: "每月可用的最高消費總額度") {
                        HStack(spacing: 8) {
                            Text("$").foregroundStyle(.textSecondary)
                            AmountField(prompt: "預算金額", text: $amount, focus: $focusedField, field: .amount)
                        }
                        .font(.app(.title, .bold))
                        .sectionRow()
                    }
                    if let suggested = suggestedBudget {
                        SectionBox(footer: "依過去 \(recordedDays) 天、共消費 $\(Int(totalExpense).formatted()) 推算。"
                                   + (recordedDays < 30 ? "採樣天數過少可能影響建議。" : "")) {
                            SettingsButton("套用建議預算 $\(suggested.formatted())") {
                                amount = String(suggested)
                                focusedField = nil
                            }
                        }
                    } else {
                        Text("尚無足夠的消費紀錄可供建議。").font(.app(.footnote)).foregroundStyle(.textSecondary).padding(.horizontal, 16)
                    }
                }
                .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28).hingeCentered()
            }
            .scrollDismissesKeyboard(.immediately)
            .themedBackground()
            .navigationTitle("每月預算")
            .navigationBarTitleDisplayMode(.inline)
            .ownLeadingButton(icon: "xmark", label: "取消") { dismiss() }
            .ownBarItems([OwnBarButton(title: "更新", icon: "checkmark") {
                onSave(Double(amount) ?? 10000)
                dismiss()
            }], back: false)
        }
        .presentationDetents([.medium]).calmSheet()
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
    private enum Field { case balance }
    @FocusState private var focusedField: Field?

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
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SectionBox(footer: "信用卡請填「目前已刷金額」。這裡直接修改餘額，不會新增交易紀錄。") {
                        VStack(spacing: 0) {
                            TextField("帳戶名稱", text: $name).sectionRow()
                            Divider()
                            AppMenuPicker(title: "帳戶資產類別", selection: $type, options: typeOptions).sectionRow()
                            Divider()
                            AmountField(prompt: "目前餘額", text: $balance, decimal: true, focus: $focusedField, field: .balance).sectionRow()
                        }
                    }
                }
                .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28).hingeCentered()
            }
            .scrollDismissesKeyboard(.immediately)
            .themedBackground()
            .navigationTitle("編輯帳戶")
            .navigationBarTitleDisplayMode(.inline)
            .ownLeadingButton(icon: "xmark", label: "取消") { dismiss() }
            .ownBarItems(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? [] : [OwnBarButton(title: "儲存", icon: "checkmark") {
                account.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
                account.type = type
                account.balance = Double(balance) ?? account.balance
                try? modelContext.save()
                dismiss()
            }], back: false)
        }
        .presentationDetents([.medium]).calmSheet()
    }
}
