import Foundation
import SwiftData
import CryptoKit
import CommonCrypto
import Security

// MARK: - 備份檔格式

enum BackupFormat {
    static let encryptedExt = "lingo"
    /// `cmoney` 是改名前（CMoney）的加密備份，內容格式相同，一定要能繼續匯入。
    static let readableEncryptedExts = [encryptedExt, "cmoney"]

    static func isEncrypted(_ url: URL) -> Bool {
        readableEncryptedExts.contains(url.pathExtension.lowercased())
    }
}

// MARK: - 加密

enum BackupCrypto {
    enum CryptoError: LocalizedError {
        case badPassword, corruptFile, kdfFailed
        var errorDescription: String? {
            switch self {
            case .badPassword: return "密碼錯誤，或備份檔已被竄改，無法解密。"
            case .corruptFile: return "備份檔格式錯誤或已損毀。"
            case .kdfFailed:   return "金鑰產生失敗。"
            }
        }
    }

    private static let saltLength = 16
    private static let keyLength  = 32
    private static let iterations = 200_000

    private static func deriveKey(password: String, salt: Data) throws -> SymmetricKey {
        var derived = Data(count: keyLength)
        let status = derived.withUnsafeMutableBytes { out in
            salt.withUnsafeBytes { saltPtr in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    password, password.utf8.count,
                    saltPtr.bindMemory(to: UInt8.self).baseAddress, salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(iterations),
                    out.bindMemory(to: UInt8.self).baseAddress, keyLength
                )
            }
        }
        guard status == kCCSuccess else { throw CryptoError.kdfFailed }
        return SymmetricKey(data: derived)
    }

    /// 明文 → 加密檔案資料：[salt(16)][nonce+密文+標籤]
    static func encrypt(_ plaintext: Data, password: String) throws -> Data {
        var salt = Data(count: saltLength)
        let ok = salt.withUnsafeMutableBytes {
            SecRandomCopyBytes(kSecRandomDefault, saltLength, $0.baseAddress!)
        }
        guard ok == errSecSuccess else { throw CryptoError.kdfFailed }

        let key = try deriveKey(password: password, salt: salt)
        let sealed = try AES.GCM.seal(plaintext, using: key)
        guard let combined = sealed.combined else { throw CryptoError.corruptFile }
        return salt + combined
    }

    /// 加密檔案資料 → 明文
    static func decrypt(_ fileData: Data, password: String) throws -> Data {
        guard fileData.count > saltLength else { throw CryptoError.corruptFile }
        let salt = fileData.prefix(saltLength)
        let box  = Data(fileData.suffix(from: saltLength))
        let key  = try deriveKey(password: password, salt: salt)
        do {
            let sealed = try AES.GCM.SealedBox(combined: box)
            return try AES.GCM.open(sealed, using: key)
        } catch {
            throw CryptoError.badPassword
        }
    }
}

// MARK: - 備份密碼（Keychain）

enum BackupKeychain {
    private static let service = "LinGoBackup"
    private static let account = "io.github.howweichi.lingo.backupPassword"

    static func save(_ password: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(base as CFDictionary)

        var add = base
        add[kSecValueData as String] = Data(password.utf8)
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func load() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func clear() {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    static var hasPassword: Bool { load() != nil }
}

// MARK: - 備份資料夾位置

enum BackupFolderBookmark {

    private static let key = "backupFolderBookmark"

    /// 是否已指定自訂備份資料夾
    static var hasFolder: Bool {
        UserDefaults.standard.data(forKey: key) != nil
    }

    /// 儲存使用者從檔案選擇器選到的資料夾
    static func save(_ url: URL) throws {
        let didAccess = url.startAccessingSecurityScopedResource()
        defer { if didAccess { url.stopAccessingSecurityScopedResource() } }

        let data = try url.bookmarkData(
            options: .minimalBookmark,
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
        UserDefaults.standard.set(data, forKey: key)
    }

    /// 解析回資料夾 URL。使用前請呼叫 startAccessingSecurityScopedResource()
    static func resolve() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [],
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else { return nil }

        if stale { try? save(url) }   // bookmark 失效就用現有 url 重建
        return url
    }

    /// 清除，回到本機 Documents
    static func clear() {
        UserDefaults.standard.removeObject(forKey: key)
    }

    /// 顯示用：資料夾名稱（最後一段）
    static var displayName: String? {
        resolve()?.lastPathComponent.removingPercentEncoding
    }
}

// MARK: - 自動匯出間隔

enum ExportInterval: String, CaseIterable, Identifiable {
    case daily   = "每天"
    case weekly  = "每週"
    case monthly = "每月"

    var id: String { rawValue }

    var component: Calendar.Component {
        switch self {
        case .daily:   return .day
        case .weekly:  return .weekOfYear
        case .monthly: return .month
        }
    }
}

// MARK: - CSV 匯出服務

enum CSVExportService {

    enum ExportError: LocalizedError {
        case noBackupPassword
        var errorDescription: String? {
            switch self {
            case .noBackupPassword:
                return "尚未設定備份密碼。請先到設定 →「數據與備份」設定備份密碼，才能建立加密備份。"
            }
        }
    }

    enum Keys {
        static let enabled  = "autoExportEnabled"
        static let interval = "autoExportInterval"
        static let last     = "autoExportLastTime"
        static let keep     = "autoExportKeepCount"
    }

    static let folderName = "LinGo 備份"           // 本機退路用的資料夾名
    private static let customSubfolderName = "LinGo"   // 自訂位置底下自動建立/搬移的子資料夾名
    private static let autoPrefix    = "LinGo_Auto_"
    private static let manualPrefix  = "LinGo_Backup_"
    private static let plainExt       = "csv"

    // MARK: 備份資料夾位置（使用者指定優先，否則本機 Documents）

    /// 本機 Documents 的「LinGo 備份」（未指定自訂資料夾時的退路）
    private static var localFolderURL: URL {
        FileManager.default
            .urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(folderName, isDirectory: true)
    }

    /// 目前實際使用的資料夾：自訂位置底下的「LinGo」子資料夾，否則本機
    static var activeFolderURL: URL {
        if let parent = BackupFolderBookmark.resolve() {
            return parent.appendingPathComponent(customSubfolderName, isDirectory: true)
        }
        return localFolderURL
    }

    /// 是否正使用使用者指定的資料夾（例如 iCloud 雲碟）
    static var isUsingCustomFolder: Bool {
        BackupFolderBookmark.hasFolder
    }

    /// 在父資料夾底下取得（並建立）「LinGo」子資料夾。呼叫端須已持有 parent 的 security scope。
    private static func customSubfolder(in parent: URL) throws -> URL {
        let sub = parent.appendingPathComponent(customSubfolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        return sub
    }

    /// 確保資料夾存在。自訂位置會在其底下建立「LinGo」子資料夾；否則建立本機資料夾。
    @discardableResult
    static func ensureFolder() throws -> URL {
        if let parent = BackupFolderBookmark.resolve() {
            let didAccess = parent.startAccessingSecurityScopedResource()
            defer { if didAccess { parent.stopAccessingSecurityScopedResource() } }
            return try customSubfolder(in: parent)
        }
        try FileManager.default.createDirectory(at: localFolderURL, withIntermediateDirectories: true)
        return localFolderURL
    }

    // MARK: 搬移備份（更改位置時把整包搬過去，而非留下舊的開新的）

    /// 搬到使用者新選的父資料夾底下的 LinGo，並更新記憶的位置。
    @discardableResult
    static func moveBackups(toNewParent newParent: URL) throws -> URL {
        let sourceFolder = activeFolderURL                 // 搬移前的來源（本機或舊 parent/LinGo）
        let oldParent    = BackupFolderBookmark.resolve()  // 舊自訂父（nil = 本機）

        let newAccess = newParent.startAccessingSecurityScopedResource()
        defer { if newAccess { newParent.stopAccessingSecurityScopedResource() } }
        let destFolder = try customSubfolder(in: newParent)

        // 來源與目的相同就只更新 bookmark
        if sourceFolder.standardizedFileURL == destFolder.standardizedFileURL {
            try BackupFolderBookmark.save(newParent)
            return destFolder
        }

        if let oldParent {
            let oldAccess = oldParent.startAccessingSecurityScopedResource()
            defer { if oldAccess { oldParent.stopAccessingSecurityScopedResource() } }
            try moveAllFiles(from: sourceFolder, to: destFolder)
        } else {
            try moveAllFiles(from: sourceFolder, to: destFolder)
        }

        try BackupFolderBookmark.save(newParent)
        return destFolder
    }

    /// 從自訂位置搬回本機 Documents，並清除記憶的位置。
    @discardableResult
    static func moveBackupsToLocal() throws -> URL {
        guard let oldParent = BackupFolderBookmark.resolve() else {
            return localFolderURL   // 本來就在本機
        }
        let sourceFolder = oldParent.appendingPathComponent(customSubfolderName, isDirectory: true)
        try FileManager.default.createDirectory(at: localFolderURL, withIntermediateDirectories: true)

        let access = oldParent.startAccessingSecurityScopedResource()
        defer { if access { oldParent.stopAccessingSecurityScopedResource() } }

        try moveAllFiles(from: sourceFolder, to: localFolderURL)

        BackupFolderBookmark.clear()
        return localFolderURL
    }

    /// 把 source 內所有檔案搬到 dest（複製→刪原檔），最後清掉搬空的 source。
    private static func moveAllFiles(from source: URL, to dest: URL) throws {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: source, includingPropertiesForKeys: nil
        ) else { return }

        for file in files {
            let target = dest.appendingPathComponent(file.lastPathComponent)
            guard !FileManager.default.fileExists(atPath: target.path) else { continue }
            let data = try coordinatedRead(file)
            try coordinatedWrite(data, to: target)
            try? FileManager.default.removeItem(at: file)
        }
        try? FileManager.default.removeItem(at: source)   // 清掉已搬空的舊資料夾
    }

    // MARK: 加密匯出（自動 / 手動存進資料夾都走這個）

    @MainActor
    static func export(in context: ModelContext, auto: Bool, now: Date = Date()) throws -> URL {
        let csv = makeCSV(from: try fetchAll(context))
        let prefix = (auto ? autoPrefix : manualPrefix) + stamp(now)

        // 有備份密碼 → AES 加密（.lingo）；沒有 → 未加密 CSV（含 BOM，Excel 開啟不亂碼）
        if let password = BackupKeychain.load(), !password.isEmpty {
            let encrypted = try BackupCrypto.encrypt(Data(csv.utf8), password: password)
            return try writeEncrypted(encrypted, fileName: prefix + "." + BackupFormat.encryptedExt)
        } else {
            var data = Data([0xEF, 0xBB, 0xBF])
            data.append(Data(csv.utf8))
            return try writeEncrypted(data, fileName: prefix + "." + plainExt)
        }
    }

    /// 寫入備份檔：自訂位置寫進「父資料夾/LinGo」(security scope + 檔案協調)；否則寫本機
    private static func writeEncrypted(_ data: Data, fileName: String) throws -> URL {
        if let parent = BackupFolderBookmark.resolve() {
            let didAccess = parent.startAccessingSecurityScopedResource()
            defer { if didAccess { parent.stopAccessingSecurityScopedResource() } }

            let folder = try customSubfolder(in: parent)
            let fileURL = folder.appendingPathComponent(fileName)
            try coordinatedWrite(data, to: fileURL)
            return fileURL
        } else {
            let folder = try ensureFolder()
            let fileURL = folder.appendingPathComponent(fileName)
            try data.write(to: fileURL, options: .atomic)
            return fileURL
        }
    }

    /// 協調寫入，iCloud 位置確保正確同步上傳
    private static func coordinatedWrite(_ data: Data, to url: URL) throws {
        var coordinatorError: NSError?
        var writeError: Error?
        NSFileCoordinator().coordinate(writingItemAt: url, options: .forReplacing, error: &coordinatorError) { newURL in
            do { try data.write(to: newURL, options: .atomic) }
            catch { writeError = error }
        }
        if let coordinatorError { throw coordinatorError }
        if let writeError { throw writeError }
    }

    /// 協調讀取，iCloud 位置確保先下載再讀
    private static func coordinatedRead(_ url: URL) throws -> Data {
        var coordinatorError: NSError?
        var readError: Error?
        var result = Data()
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinatorError) { newURL in
            do { result = try Data(contentsOf: newURL) }
            catch { readError = error }
        }
        if let coordinatorError { throw coordinatorError }
        if let readError { throw readError }
        return result
    }

    // MARK: 純 CSV（手動分享用，不加密，寫到暫存目錄）

    @MainActor
    static func makePlainCSVForSharing(in context: ModelContext, now: Date = Date()) throws -> URL {
        let csv = makeCSV(from: try fetchAll(context))

        // 加上 UTF-8 BOM，Excel 開啟中文才不會亂碼
        var data = Data([0xEF, 0xBB, 0xBF])
        data.append(Data(csv.utf8))

        let fileName = manualPrefix + stamp(now) + "." + plainExt
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
        try data.write(to: url, options: .atomic)
        return url
    }

    // MARK: 自動匯出（App 啟動 / 回到前景時呼叫）

    @MainActor
    static func runAutoExportIfNeeded(in context: ModelContext, now: Date = Date()) {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: Keys.enabled) else { return }

        let interval = ExportInterval(rawValue: defaults.string(forKey: Keys.interval) ?? "") ?? .weekly
        let last = defaults.double(forKey: Keys.last)

        if last > 0,
           let next = Calendar.current.date(
                byAdding: interval.component,
                value: 1,
                to: Date(timeIntervalSince1970: last)
           ),
           now < next {
            return
        }

        do {
            _ = try export(in: context, auto: true, now: now)
            defaults.set(now.timeIntervalSince1970, forKey: Keys.last)
            pruneOldAutoExports()
        } catch {
            print("自動匯出失敗: \(error.localizedDescription)")
        }
    }

    // MARK: 清理舊檔（只清自動匯出的檔案；自訂資料夾與本機都處理）

    private static func pruneOldAutoExports() {
        let keep = UserDefaults.standard.integer(forKey: Keys.keep)
        guard keep > 0 else { return }

        func prune(in folder: URL) {
            guard let files = try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: nil
            ) else { return }

            let autoFiles = files
                .filter { $0.lastPathComponent.hasPrefix(autoPrefix) }
                .sorted { $0.lastPathComponent > $1.lastPathComponent }

            for old in autoFiles.dropFirst(keep) {
                try? FileManager.default.removeItem(at: old)
            }
        }

        if let parent = BackupFolderBookmark.resolve() {
            let didAccess = parent.startAccessingSecurityScopedResource()
            defer { if didAccess { parent.stopAccessingSecurityScopedResource() } }
            if let folder = try? customSubfolder(in: parent) {
                prune(in: folder)
            }
        } else {
            prune(in: localFolderURL)
        }
    }

    // MARK: 共用

    @MainActor
    private static func fetchAll(_ context: ModelContext) throws -> [Transaction] {
        try context.fetch(
            FetchDescriptor<Transaction>(sortBy: [SortDescriptor(\.date, order: .reverse)])
        )
    }

    private static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd_HHmmss"
        return f.string(from: date)
    }

    // MARK: CSV 內容

    private static func makeCSV(from transactions: [Transaction]) -> String {
        var csv = "日期,交易類型,金額,消費商店/備註,關聯分類,支付/收支帳戶,轉入帳戶,標籤\n"

        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm"
        formatter.locale = Locale(identifier: "zh_TW")

        for tx in transactions {
            let row = [
                formatter.string(from: tx.date),
                tx.type.rawValue,
                String(tx.amount),
                tx.note,
                tx.category?.name ?? "未分類",
                tx.fromAccount?.name ?? "未知帳戶",
                tx.toAccount?.name ?? "",
                tx.tags.joined(separator: "、")
            ]
            .map(csvEscape)
            .joined(separator: ",")

            csv += row + "\n"
        }
        return csv
    }

    private static func csvEscape(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\"", with: "\"\"")
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\r", with: " ")

        if escaped.contains(",") || escaped.contains("\"") {
            return "\"\(escaped)\""
        }
        return escaped
    }
}
