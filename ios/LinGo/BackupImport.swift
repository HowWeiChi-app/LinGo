import Foundation
import SwiftData

// MARK: - 匯入資料結構

struct CSVImportRow {
    let date: Date
    let type: TransactionType
    let amount: Double
    let note: String
    let categoryName: String
    let fromName: String
    let toName: String
    let tags: [String]
}

struct CSVImportPreview {
    let rows: [CSVImportRow]        // 已排除重複與無效列
    let duplicates: Int             // 與現有交易重複而略過
    let invalid: Int                // 格式錯誤而略過
}

struct CSVImportResult {
    let imported: Int
    let createdAccounts: [String]
    let createdCategories: [String]
}

enum CSVImportError: LocalizedError {
    case cannotRead
    case badHeader
    case needPassword

    var errorDescription: String? {
        switch self {
        case .cannotRead:   return "無法讀取這個檔案，請確認它是本 App 匯出的備份。"
        case .badHeader:    return "找不到必要欄位（日期、交易類型、金額），這可能不是本 App 匯出的備份。"
        case .needPassword: return "這是加密備份，需要輸入備份密碼才能匯入。"
        }
    }
}

// MARK: - 匯入服務

enum CSVImportService {

    private static let unknownAccount = "未知帳戶"
    private static let uncategorized  = "未分類"

    // MARK: 讀取檔案內容（加密檔先解密，純 CSV 直接讀）

    private static func csvText(from url: URL, password: String?) throws -> String {
        guard let data = try? Data(contentsOf: url) else { throw CSVImportError.cannotRead }

        let raw: Data
        if BackupFormat.isEncrypted(url) {
            guard let password, !password.isEmpty else { throw CSVImportError.needPassword }
            raw = try BackupCrypto.decrypt(data, password: password)   // 密碼錯 → BackupCrypto.CryptoError.badPassword
        } else {
            raw = data
        }

        guard var text = String(data: raw, encoding: .utf8) else { throw CSVImportError.cannotRead }
        if text.hasPrefix("\u{FEFF}") { text.removeFirst() }   // 去掉 BOM
        return text
    }

    // MARK: 第一步：解析並預覽

    @MainActor
    static func preview(from url: URL, in context: ModelContext, password: String? = nil) throws -> CSVImportPreview {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let text = try csvText(from: url, password: password)

        let table = parseCSV(text)
        guard let header = table.first else { throw CSVImportError.cannotRead }

        func col(_ name: String) -> Int? { header.firstIndex(of: name) }

        guard let dateCol   = col("日期"),
              let typeCol   = col("交易類型"),
              let amountCol = col("金額")
        else { throw CSVImportError.badHeader }

        let noteCol     = col("消費商店/備註")
        let categoryCol = col("關聯分類")
        let fromCol     = col("支付/收支帳戶")
        let toCol       = col("轉入帳戶")      // 舊版備份沒有這欄
        let tagsCol     = col("標籤")          // 舊版備份沒有這欄

        func value(_ row: [String], _ index: Int?) -> String {
            guard let index, index < row.count else { return "" }
            return row[index].trimmingCharacters(in: .whitespacesAndNewlines)
        }

        // 現有交易的 key 計數，用來判斷重複
        var existing: [String: Int] = [:]
        let current = try context.fetch(FetchDescriptor<Transaction>())
        for tx in current {
            let k = dedupeKey(
                date: tx.date,
                type: tx.type.rawValue,
                amount: tx.amount,
                note: tx.note,
                from: tx.fromAccount?.name ?? "",
                to: tx.toAccount?.name ?? ""
            )
            existing[k, default: 0] += 1
        }

        var rows: [CSVImportRow] = []
        var duplicates = 0
        var invalid = 0

        for raw in table.dropFirst() {
            guard let date = parseDate(value(raw, dateCol)),
                  let type = TransactionType(rawValue: value(raw, typeCol)),
                  let amount = Double(value(raw, amountCol))
            else {
                invalid += 1
                continue
            }

            var from = value(raw, fromCol)
            if from == unknownAccount { from = "" }
            let to = value(raw, toCol)
            let note = value(raw, noteCol)

            let key = dedupeKey(date: date, type: type.rawValue, amount: amount, note: note, from: from, to: to)
            if let n = existing[key], n > 0 {
                existing[key] = n - 1
                duplicates += 1
                continue
            }

            let tags = value(raw, tagsCol)
                .components(separatedBy: "、")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            rows.append(CSVImportRow(
                date: date,
                type: type,
                amount: amount,
                note: note,
                categoryName: value(raw, categoryCol),
                fromName: from,
                toName: to,
                tags: tags
            ))
        }

        return CSVImportPreview(rows: rows, duplicates: duplicates, invalid: invalid)
    }

    // MARK: 第二步：寫入資料庫

    @MainActor
    static func apply(
        _ preview: CSVImportPreview,
        adjustBalances: Bool,
        in context: ModelContext
    ) throws -> CSVImportResult {

        // 帳戶：以名稱比對
        var accountsByName: [String: Account] = [:]
        for account in try context.fetch(FetchDescriptor<Account>()) where accountsByName[account.name] == nil {
            accountsByName[account.name] = account
        }

        // 分類：以「收支別 + 名稱」比對
        var categoriesByKey: [String: Category] = [:]
        let allCategories = try context.fetch(FetchDescriptor<Category>())
        for category in allCategories {
            let k = categoryKey(isExpense: category.isExpense, name: category.name)
            if categoriesByKey[k] == nil { categoriesByKey[k] = category }
        }
        var nextOrder: [Bool: Int] = [
            true:  (allCategories.filter { $0.isExpense }.map(\.order).max() ?? -1) + 1,
            false: (allCategories.filter { !$0.isExpense }.map(\.order).max() ?? -1) + 1
        ]

        var createdAccounts: [String] = []
        var createdCategories: [String] = []

        func account(named name: String) -> Account? {
            guard !name.isEmpty else { return nil }
            if let found = accountsByName[name] { return found }
            let created = Account(name: name, type: .cash, balance: 0)
            context.insert(created)
            accountsByName[name] = created
            createdAccounts.append(name)
            return created
        }

        func category(named name: String, isExpense: Bool) -> Category? {
            guard !name.isEmpty, name != uncategorized else { return nil }
            let k = categoryKey(isExpense: isExpense, name: name)
            if let found = categoriesByKey[k] { return found }
            let created = Category(
                name: name,
                iconName: "questionmark.circle",
                hexColor: "#8E8E93",
                isExpense: isExpense
            )
            created.order = nextOrder[isExpense] ?? 0
            nextOrder[isExpense] = (nextOrder[isExpense] ?? 0) + 1
            context.insert(created)
            categoriesByKey[k] = created
            createdCategories.append(name)
            return created
        }

        for row in preview.rows {
            let tx = Transaction(
                type: row.type,
                amount: row.amount,
                date: row.date,
                note: row.note,
                tags: row.tags,
                isRecurring: false,      // CSV 不含重複設定，避免匯入後被自動產生重複交易
                category: row.type == .transfer
                    ? nil
                    : category(named: row.categoryName, isExpense: row.type == .expense),
                fromAccount: account(named: row.fromName),
                toAccount: row.type == .transfer ? account(named: row.toName) : nil
            )
            context.insert(tx)
            if adjustBalances { tx.applyBalanceEffect() }
        }

        try context.save()

        return CSVImportResult(
            imported: preview.rows.count,
            createdAccounts: createdAccounts,
            createdCategories: createdCategories
        )
    }

    // MARK: 輔助

    private static func categoryKey(isExpense: Bool, name: String) -> String {
        "\(isExpense ? "E" : "I")|\(name)"
    }

    /// 日期取到「分鐘」，因為 CSV 只存到分鐘
    private static func dedupeKey(
        date: Date, type: String, amount: Double,
        note: String, from: String, to: String
    ) -> String {
        let minute = Int64(date.timeIntervalSince1970 / 60)
        return "\(minute)|\(type)|\(amount)|\(note)|\(from)|\(to)"
    }

    private static func parseDate(_ string: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        for format in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd"] {
            formatter.dateFormat = format
            if let date = formatter.date(from: string) { return date }
        }
        return nil
    }

    /// 簡易 CSV 解析：支援雙引號欄位、欄位內逗號 / 換行、"" 轉義、\r\n
    private static func parseCSV(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false

        let chars = Array(text)
        var i = 0

        func endRow() {
            row.append(field)
            field = ""
            if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }   // 略過空白行
            row = []
        }

        while i < chars.count {
            let c = chars[i]

            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(c)
                }
            } else {
                switch c {
                case "\"":
                    inQuotes = true
                case ",":
                    row.append(field)
                    field = ""
                case "\n", "\r", "\r\n":     // Swift 會把 \r\n 視為單一 Character
                    endRow()
                default:
                    field.append(c)
                }
            }
            i += 1
        }

        if !field.isEmpty || !row.isEmpty { endRow() }
        return rows
    }
}
