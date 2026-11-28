import Foundation
import SwiftData

enum AccountType: String, Codable, CaseIterable {
    case cash = "現金"
    case bank = "銀行"
    case creditCard = "信用卡"
    case debitCard = "簽帳金融卡"
    case eWallet = "電子支付"
    case investment = "投資帳戶"
}

@Model
final class Account {
    @Attribute(.unique) var id: UUID
    var name: String
    var typeString: String
    var balance: Double
    var currency: String
    
    // 建立與交易紀錄的反向關聯（刪除帳戶時，關聯交易設定為 null 或連帶刪除）
    @Relationship(deleteRule: .nullify, inverse: \Transaction.fromAccount)
    var outgoingTransactions: [Transaction]?
    
    var type: AccountType {
        get { AccountType(rawValue: typeString) ?? .cash }
        set { typeString = newValue.rawValue }
    }
    
    init(id: UUID = UUID(), name: String, type: AccountType, balance: Double, currency: String = "TWD") {
        self.id = id
        self.name = name
        self.typeString = type.rawValue
        self.balance = balance
        self.currency = currency
    }
}

@Model
final class Category {
    @Attribute(.unique) var id: UUID
    var name: String
    var iconName: String
    var hexColor: String
    var isExpense: Bool
    var order: Int = 0

    
    @Relationship(deleteRule: .nullify, inverse: \Transaction.category)
    var transactions: [Transaction]?
    
    init(id: UUID = UUID(), name: String, iconName: String, hexColor: String, isExpense: Bool) {
        self.id = id
        self.name = name
        self.iconName = iconName
        self.hexColor = hexColor
        self.isExpense = isExpense
    }
}

@Model
final class Budget {
    @Attribute(.unique) var id: UUID
    var totalAmount: Double
    var periodString: String // "monthly", "weekly", "yearly"
    var startDate: Date
    var categoryID: UUID? // 若為 nil 則代表總預算，若有值則為分類預算
    
    init(id: UUID = UUID(), totalAmount: Double, period: String = "monthly", startDate: Date = Date(), categoryID: UUID? = nil) {
        self.id = id
        self.totalAmount = totalAmount
        self.periodString = period
        self.startDate = startDate
        self.categoryID = categoryID
    }
}

enum TransactionType: String, Codable, CaseIterable {
    case expense = "支出"
    case income = "收入"
    case transfer = "轉帳"
}

enum RecurrenceType: String, Codable, CaseIterable {
    case none = "不重複"
    case weekly = "每週"
    case monthly = "每月"
    case yearly = "每年"

    var component: Calendar.Component? {
        switch self {
        case .none:    return nil
        case .weekly:  return .weekOfYear
        case .monthly: return .month
        case .yearly:  return .year
        }
    }

    func nextDate(after date: Date) -> Date? {
        guard let component else { return nil }
        return Calendar.current.date(byAdding: component, value: 1, to: date)
    }
}

@Model
final class Transaction {
    var id: UUID = UUID()
    var typeString: String = TransactionType.expense.rawValue
    var amount: Double = 0
    var date: Date = Date()
    var note: String = ""
    var merchant: String = ""
    var tags: [String] = []
    var isRecurring: Bool = false
    var recurrenceString: String = RecurrenceType.none.rawValue
    var nextDueDate: Date?

    var category: Category?
    var fromAccount: Account?
    var toAccount: Account?

    var type: TransactionType {
        get { TransactionType(rawValue: typeString) ?? .expense }
        set { typeString = newValue.rawValue }
    }

    var recurrence: RecurrenceType {
        get { RecurrenceType(rawValue: recurrenceString) ?? .none }
        set { recurrenceString = newValue.rawValue }
    }

    init(id: UUID = UUID(), type: TransactionType, amount: Double, date: Date = Date(), note: String = "", merchant: String = "", tags: [String] = [], isRecurring: Bool = false, category: Category? = nil, fromAccount: Account? = nil, toAccount: Account? = nil) {
        self.id = id
        self.typeString = type.rawValue
        self.amount = amount
        self.date = date
        self.note = note
        self.merchant = merchant
        self.tags = tags
        self.isRecurring = isRecurring
        self.category = category
        self.fromAccount = fromAccount
        self.toAccount = toAccount
    }
}

// MARK: - 餘額異動（單一來源）

extension Account {
    /// delta 以「資產增減」為準；信用卡的 balance 是負債，方向相反
    func adjust(by delta: Double) {
        balance += (type == .creditCard) ? -delta : delta
    }
}

extension Transaction {
    func applyBalanceEffect() { applyBalanceEffect(sign: 1) }
    func revertBalanceEffect() { applyBalanceEffect(sign: -1) }

    private func applyBalanceEffect(sign: Double) {
        switch type {
        case .expense:
            fromAccount?.adjust(by: -amount * sign)
        case .income:
            fromAccount?.adjust(by: amount * sign)
        case .transfer:
            fromAccount?.adjust(by: -amount * sign)
            toAccount?.adjust(by: amount * sign)
        }
    }
}

// MARK: - 資料庫容器

enum DataController {
    @MainActor
    static let shared: ModelContainer = {
        let schema = Schema([
            Account.self,
            Category.self,
            Budget.self,
            Transaction.self
        ])
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: false)
        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            fatalError("ModelContainer 建立失敗：\(error)")
        }
    }()
}
