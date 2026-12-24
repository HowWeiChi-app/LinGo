import SwiftUI
import SwiftData

enum TransactionField: Hashable { case amount, note, tags }

/// 交易的欄位：類型、金額、分類與帳戶、時間、店名、備註、訂閱。記帳分頁和編輯交易共用。
struct TransactionFields: View {
    @Binding var type: TransactionType
    @Binding var amount: String
    @Binding var category: Category?
    @Binding var fromAccount: Account?
    @Binding var toAccount: Account?
    @Binding var date: Date
    @Binding var note: String
    @Binding var tags: String
    @Binding var isRecurring: Bool
    @Binding var recurrence: RecurrenceType
    let categories: [Category]
    let accounts: [Account]
    var focus: FocusState<TransactionField?>.Binding
    /// 新手導覽只介紹記帳分頁的，不是編輯視窗的
    var tour = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            OutlinedSegmentedPicker(selection: $type, options: TransactionType.allCases.map { ($0, $0.rawValue) })
            SectionBox(header: "金額", tour: tour ? "record" : nil) {
                HStack(spacing: 8) {
                    Text("$").foregroundStyle(.textSecondary)
                    AmountField(prompt: "0", text: $amount, focus: focus, field: .amount)
                }
                .font(.app(.title, .bold))
                .sectionRow()
            }
            SectionBox(header: "主要資訊") {
                VStack(spacing: 0) {
                    if type != .transfer {   // 轉帳不需要分類
                        AppMenuPicker(title: "分類", selection: $category, options: categoryOptions).sectionRow()
                        Divider()
                    }
                    AppMenuPicker(title: fromAccountLabel, selection: $fromAccount, options: accountOptions).sectionRow()
                    if type == .transfer {
                        Divider()
                        AppMenuPicker(title: "轉入帳戶", selection: $toAccount, options: accountOptions).sectionRow()
                    }
                }
            }
            SectionBox(header: "詳細資訊", tour: tour ? "recurring" : nil) {
                VStack(spacing: 0) {
                    AppDateRow(title: "交易日期", date: $date).sectionRow()
                    Divider()
                    AppDateRow(title: "交易時間", date: $date, time: true).sectionRow()
                    Divider()
                    TextField("商店名稱", text: $note).focused(focus, equals: .note).submitLabel(.done).sectionRow()
                    Divider()
                    TextField("備註", text: $tags).focused(focus, equals: .tags).submitLabel(.done).sectionRow()
                    Divider()
                    Toggle("設為訂閱", isOn: $isRecurring).sectionRow()
                    if isRecurring {
                        Divider()
                        AppMenuPicker(title: "重複週期", selection: $recurrence, options: recurrenceOptions).sectionRow()
                    }
                }
            }
        }
        .onSubmit { focus.wrappedValue = nil }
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
        [(label: "未分類", value: nil)] + categories
            .filter { $0.isExpense == (type == .expense) }
            .map { (label: $0.name, value: Optional($0)) }
    }

    private var accountOptions: [(label: String, value: Account?)] {
        [(label: "請選擇帳戶", value: nil)] + accounts.map { (label: $0.name, value: Optional($0)) }
    }

    private var recurrenceOptions: [(label: String, value: RecurrenceType)] {
        RecurrenceType.allCases
            .filter { $0 != .none }
            .map { (label: $0.rawValue, value: $0) }
    }
}
