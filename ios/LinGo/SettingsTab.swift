import SwiftUI
import SwiftData
import UniformTypeIdentifiers

// MARK: - 分享項目（給 .sheet(item:) 用）

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct SettingsTab: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Account.name) private var accounts: [Account]
    @Query private var budgets: [Budget]

    @StateObject private var securityManager = SecurityManager.shared
    private var cloud: Cloud { .shared }

    // MARK: - 字體設定

    @AppStorage(AppFontStyle.storageKey)  private var fontStyleRaw = AppFontStyle.system.rawValue
    @AppStorage(AppFontStyle.revisionKey) private var fontRevision = 0
    @State private var isDownloadingFont = false

    // MARK: - 外觀

    @AppStorage(AppearanceMode.storageKey) private var appearanceRaw = AppearanceMode.system.rawValue
    @Bindable private var themeStore = ThemeStore.shared

    // MARK: - 每日提醒

    @AppStorage(Reminders.Keys.on) private var reminderOn = false
    @AppStorage(Reminders.Keys.minutes) private var reminderMinutes = Reminders.defaultMinutes
    @Environment(\.scenePhase) private var scenePhase

    // MARK: - 清除資料

    @State private var showWipeConfirm = false

    // MARK: - 自動匯出設定

    @AppStorage(CSVExportService.Keys.enabled)  private var autoExportEnabled = false
    @AppStorage(CSVExportService.Keys.interval) private var autoExportIntervalRaw = ExportInterval.weekly.rawValue
    @AppStorage(CSVExportService.Keys.keep)     private var autoExportKeep = 5

    // MARK: - 匯入狀態

    @State private var showImporter = false
    @State private var importPreview: CSVImportPreview?
    @State private var showImportConfirm = false

    // MARK: - 分享狀態

    @State private var shareItem: ShareItem?

    /// 成功 / 失敗訊息共用
    @State private var alertMessage: String?

    // MARK: - 備份密碼狀態

    @State private var hasBackupPassword = false
    @State private var showPasswordMenu = false
    @State private var showSetPassword = false
    @State private var backupPasswordInput = ""

    // MARK: - 匯入密碼狀態

    @State private var pendingImportURL: URL?
    @State private var showImportPassword = false
    @State private var importPasswordInput = ""
    @State private var importPasswordWrong = false

    // MARK: - 動作驗證（備份密碼）狀態
    @State private var showAuthPassword = false
    @State private var authPasswordInput = ""
    @State private var authPasswordWrong = false
    @State private var pendingAuthAction: (() -> Void)? = nil

    // MARK: - 備份儲存位置
    @State private var showFolderPicker = false
    @State private var backupFolderName: String? = nil

    // MARK: - 彈窗狀態

    @State private var showBudgetSettingSheet = false

    // MARK: - 選單選項

    private var fontOptions: [(label: String, value: String)] {
        AppFontStyle.allCases.map { (label: $0.rawValue, value: $0.rawValue) }
    }

    private var appearanceOptions: [(label: String, value: Int)] {
        AppearanceMode.allCases.map { (label: $0.name, value: $0.rawValue) }
    }

    /// 匯入可選的檔案類型（含加密備份 .lingo 與舊版 .cmoney）
    private var importContentTypes: [UTType] {
        var types: [UTType] = [.commaSeparatedText, .plainText]
        for ext in BackupFormat.readableEncryptedExts {
            types.append(UTType(filenameExtension: ext) ?? .data)
        }
        return types
    }

    /// 匯入確認對話框的標題
    private var importConfirmTitle: String {
        "匯入 \(importPreview?.rows.count ?? 0) 筆交易"
    }

    /// 匯入確認對話框的說明文字
    private var importConfirmMessage: String {
        guard let p = importPreview else { return "" }
        return "略過重複 \(p.duplicates) 筆、格式錯誤 \(p.invalid) 筆。CSV 不含帳戶餘額，請選擇是否讓這些交易影響目前餘額。"
    }

    /// 帳戶列的狀態文字
    private var accountSummary: String {
        accounts.isEmpty ? "尚未新增" : accounts.map(\.name).joined(separator: "、")
    }

    /// 每日提醒列的狀態文字
    private var reminderSummary: String {
        guard reminderOn else { return "關閉" }
        return NotificationAccess.shared.denied ? "通知未開啟" : "每天 \(Reminders.timeText(reminderMinutes))"
    }

    /// 自動備份列的狀態文字
    private var autoBackupSummary: String {
        guard autoExportEnabled else { return "關閉" }
        let keep = autoExportKeep == 0 ? "不限份數" : "保留 \(autoExportKeep) 份"
        return "\(autoExportIntervalRaw)・\(keep)"
    }

    // MARK: - View

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    /* 0. 帳號與方案 */
                    Section("帳號") {
                        NavigationLink {
                            CloudAccountView()
                        } label: {
                            SettingsRow("person.crop.circle.fill", "帳號", cloud.session?.email ?? "登入後確認 Pro")
                        }

                        NavigationLink {
                            ProSettingsView()
                        } label: {
                            SettingsRow("sparkles", "零記 Pro", cloud.planName)
                        }
                    }

                    /* 1. 帳本：帳戶、預算、提醒 */
                    Section("帳本") {
                        NavigationLink {
                            AccountSettings()
                        } label: {
                            SettingsRow("creditcard.fill", "帳戶", accountSummary)
                        }

                        Button {
                            showBudgetSettingSheet = true
                        } label: {
                            SettingsRow("chart.pie.fill", "每月預算",
                                        "$\(Int(budgets.first?.totalAmount ?? 10000).formatted())")
                        }

                        NavigationLink {
                            ReminderSettings()
                        } label: {
                            SettingsRow("bell.fill", "每日提醒", reminderSummary)
                        }
                    }

                    /* 2. 外觀：淺深色、字體、主題色 */
                    Section {
                        AppMenuPicker(
                            title: "外觀",
                            options: appearanceOptions,
                            selection: $appearanceRaw
                        )

                        AppMenuPicker(
                            title: "字體",
                            options: fontOptions,
                            selection: $fontStyleRaw
                        )

                        ThemeGrid(selection: $themeStore.themeID)
                            .padding(.vertical, 6)
                    } header: {
                        Text("外觀")
                    } footer: {
                        if isDownloadingFont {
                            Text("正在下載字體…")
                                .appFont(.footnote)
                        }
                    }

                    /* 3. 安全 */
                    Section("安全") {
                        Toggle(isOn: Binding(
                            get: { securityManager.isBiometricLockEnabled },
                            set: { newValue in
                                if newValue {
                                    // 啟用：驗證成功才真正開啟
                                    securityManager.authenticate(reason: "驗證以啟用安全鎖") { success in
                                        if success {
                                            securityManager.isBiometricLockEnabled = true
                                            securityManager.isUnlocked = true
                                        }
                                    }
                                } else {
                                    // 停用：必須先驗證本人，才准關閉
                                    securityManager.authenticate(reason: "驗證以關閉安全鎖") { success in
                                        if success {
                                            securityManager.isBiometricLockEnabled = false
                                            securityManager.isUnlocked = true
                                        }
                                    }
                                }
                            }
                        )) {
                            Text("Face ID 安全鎖")
                                .foregroundStyle(Color.appTextBody)
                        }
                        .tint(Color.appTextStriking)
                    }

                    /* 4. 備份 */
                    Section {
                        NavigationLink {
                            AutoBackupSettings()
                        } label: {
                            SettingsRow("clock.arrow.circlepath", "自動備份", autoBackupSummary)
                        }

                        Button {
                            authorizeAction(reason: "驗證身分以管理備份密碼") {
                                showPasswordMenu = true
                            }
                        } label: {
                            SettingsRow("key.fill", "備份密碼", hasBackupPassword ? "已設定" : "未設定")
                        }

                        Button {
                            authorizeAction(reason: "驗證身分以變更備份儲存位置") { showFolderPicker = true }
                        } label: {
                            SettingsRow("externaldrive.fill", "儲存位置", backupFolderName ?? "本機（預設）")
                        }

                        if backupFolderName != nil {
                            Button("改回存本機") {
                                authorizeAction(reason: "驗證身分以將備份改存本機") {
                                    do {
                                        _ = try CSVExportService.moveBackupsToLocal()
                                        backupFolderName = nil
                                    } catch {
                                        alertMessage = "搬回本機失敗：\(error.localizedDescription)"
                                    }
                                }
                            }
                        }

                        Button("匯出並分享 CSV") {
                            authorizeAction(reason: "驗證身分以匯出資料") { exportNow() }
                        }

                        Button("從備份匯入資料") {
                            authorizeAction(reason: "驗證身分以匯入備份資料") { showImporter = true }
                        }
                    } header: {
                        Text("備份")
                    } footer: {
                        Text(hasBackupPassword
                             ? "備份會加密，分享的 CSV 不加密。忘記密碼就無法還原。"
                             : "沒有備份密碼時，備份和分享的 CSV 都不加密。")
                            .appFont(.footnote)
                    }

                    /* 5. 說明 */
                    Section("說明") {
                        SettingsInfoRow(title: "主要貨幣", value: "新台幣 (TWD)")
                        SettingsInfoRow(title: "版本",
                                        value: "\(AppUpdate.currentVersion)(\(AppUpdate.currentBuild))")
                        NavigationLink {
                            AboutView()
                        } label: {
                            Text("關於與授權")
                                .foregroundStyle(Color.appTextBody)
                        }
                    }

                    /* 6. 更新與簽名 */
                    UpdateSection()

                    /* 7. 重設與清除 */
                    Section("重設與清除") {
                        Button("清除所有資料", role: .destructive) {
                            authorizeAction(reason: "驗證身分以清除所有資料") { showWipeConfirm = true }
                        }
                    }
                }
                .listRowBackground(Color.appCard)
            }
            .navigationTitle("設定")
            .themedForm()
            .onAppear {
                hasBackupPassword = BackupKeychain.hasPassword
                backupFolderName = BackupFolderBookmark.displayName
            }
            // 打開設定、或從系統設定回來時，看一下通知有沒有被關掉
            .task { await NotificationAccess.shared.refresh() }
            .task { await cloud.loadSubscription() }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active { Task { await NotificationAccess.shared.refresh() } }
            }
            .onChange(of: fontStyleRaw) { _, newValue in
                handleFontChanged(to: AppFontStyle(rawValue: newValue) ?? .system)
            }
            .onChange(of: appearanceRaw) { _, _ in AppearanceMode.apply() }
            .onChange(of: themeStore.themeID) { _, _ in
                AppFontStyle.current.applyUIKitAppearance()   // 導覽列、分段選擇器換色
            }
            .alert("清除所有資料？", isPresented: $showWipeConfirm) {
                Button("全部清除", role: .destructive) { wipeAllData() }
                Button("取消", role: .cancel) {}
            } message: {
                Text("交易、帳戶、分類和預算會刪除並回到預設值，無法復原。備份檔會保留。")
            }

            // MARK: - 匯入：選檔（預設開在 LinGo 備份資料夾）→ 確認 → 寫入

            .sheet(isPresented: $showImporter) {
                BackupDocumentPicker(
                    contentTypes: importContentTypes,
                    directoryURL: CSVExportService.activeFolderURL,
                    onPick: { result in
                        showImporter = false
                        // 等選檔面板收起後再跳出後續 Alert，避免被系統吞掉
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                            handleImportPicked(result)
                        }
                    },
                    onCancel: {
                        showImporter = false
                    }
                )
                .ignoresSafeArea()
            }

            // MARK: - 分享 CSV（SwiftUI sheet 包 UIActivityViewController）

            .sheet(item: $shareItem) { item in
                ActivityView(items: [item.url])
                    .presentationDetents([.medium, .large])
                    .ignoresSafeArea()
            }

            // MARK: - 備份資料夾選擇

            .sheet(isPresented: $showFolderPicker) {
                BackupFolderPicker { url in
                    showFolderPicker = false
                    do {
                        _ = try CSVExportService.moveBackups(toNewParent: url)   // 搬移整包並更新位置
                        backupFolderName = BackupFolderBookmark.displayName
                    } catch {
                        alertMessage = "搬移備份失敗：\(error.localizedDescription)"
                    }
                } onCancel: {
                    showFolderPicker = false
                }
                .ignoresSafeArea()
            }
            .alert(importConfirmTitle, isPresented: $showImportConfirm) {
                Button("只匯入交易，不更動帳戶餘額") {
                    runImport(adjustBalances: false)
                }
                Button("匯入並依交易調整帳戶餘額") {
                    runImport(adjustBalances: true)
                }
                Button("取消", role: .cancel) {
                    importPreview = nil
                }
            } message: {
                Text(importConfirmMessage)
            }
            .alert("提示", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("好", role: .cancel) {}
            } message: {
                Text(alertMessage ?? "")
            }
            .alert("備份密碼", isPresented: $showPasswordMenu) {
                Button(hasBackupPassword ? "更新備份密碼" : "設定備份密碼") {
                    // 等 Alert 收起後再開輸入框，才不會被吞掉
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        backupPasswordInput = ""
                        showSetPassword = true
                    }
                }
                if hasBackupPassword {
                    Button("關閉備份密碼") {
                        BackupKeychain.clear()
                        hasBackupPassword = false
                    }
                    .foregroundStyle(Color.appTextStrikingF)
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text(hasBackupPassword
                     ? "目前已設定備份密碼。更新後，用舊密碼加密的備份仍需輸入舊密碼才能還原。關閉後，之後的備份將不加密。"
                     : "尚未設定備份密碼。目前自動備份與手動備份皆為未加密 CSV；設定密碼後會改為 AES 加密。")
            }
            .alert(hasBackupPassword ? "更新備份密碼" : "設定備份密碼", isPresented: $showSetPassword) {
                SecureField("輸入備份密碼", text: $backupPasswordInput)
                Button("儲存") {
                    let pw = backupPasswordInput.trimmingCharacters(in: .whitespaces)
                    guard !pw.isEmpty else { return }
                    BackupKeychain.save(pw)
                    hasBackupPassword = true
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("加密備份與自動備份會用這組密碼。忘記密碼將無法還原加密備份。")
            }
            .alert("輸入備份密碼", isPresented: $showImportPassword) {
                SecureField("備份密碼", text: $importPasswordInput)
                Button("解密匯入") {
                    let pw = importPasswordInput
                    importPasswordInput = ""
                    guard let url = pendingImportURL, !pw.isEmpty else { return }
                    // 等 Alert 收起後再處理，後續 Alert 才不會被吞掉
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        attemptPreview(url: url, password: pw)
                    }
                }
                Button("取消", role: .cancel) {
                    pendingImportURL = nil
                }
            } message: {
                Text(importPasswordWrong
                     ? "密碼錯誤或檔案已損毀，請再試一次。"
                     : "這是加密備份，請輸入當初設定的備份密碼。")
            }
            .alert("輸入備份密碼", isPresented: $showAuthPassword) {
                SecureField("備份密碼", text: $authPasswordInput)
                Button("確認") {
                    let input = authPasswordInput.trimmingCharacters(in: .whitespaces)
                    authPasswordInput = ""
                    if let stored = BackupKeychain.load(), input == stored {
                        let action = pendingAuthAction
                        pendingAuthAction = nil
                        authPasswordWrong = false
                        // 等 Alert 完全收起後再執行（要開 sheet / 分享面板 / 下一個 Alert）
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            action?()
                        }
                    } else {
                        authPasswordWrong = true
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                            showAuthPassword = true
                        }
                    }
                }
                Button("取消", role: .cancel) { pendingAuthAction = nil }
            } message: {
                Text(authPasswordWrong ? "密碼錯誤，請再試一次。" : "請輸入備份密碼以繼續。")
            }

            // MARK: - 彈窗

            .sheet(isPresented: $showBudgetSettingSheet) {
                BudgetSheet(initialAmount: Int(budgets.first?.totalAmount ?? 10000)) { amount in
                    updateBudget(amount: amount)
                }
            }
        }
        .tint(Color.appTextStriking)   // 蓋掉從 TabView 繼承的 appCard tint
    }

    // MARK: - 字體切換

    private func handleFontChanged(to style: AppFontStyle) {
        style.applyUIKitAppearance()

        // 系統字體或已下載 → 直接生效
        guard !style.isAvailable else { return }

        // 尚未下載 → 向系統要求下載
        isDownloadingFont = true
        AppFontStyle.download(style) { success in
            isDownloadingFont = false
            if success {
                fontRevision += 1          // 通知根視圖重新套用字體
                style.applyUIKitAppearance()
            } else {
                alertMessage = "無法下載「\(style.rawValue)」，請確認網路連線後再試一次。"
            }
        }
    }

    // MARK: - 更新預算

    private func updateBudget(amount: Double) {
        if let existingBudget = budgets.first {
            existingBudget.totalAmount = amount
        } else {
            modelContext.insert(Budget(totalAmount: amount))
        }

        do {
            try modelContext.save()
        } catch {
            print("預算更新失敗: \(error.localizedDescription)")
        }
    }

    // MARK: - 清除所有資料

    private func wipeAllData() {
        do {
            // 逐筆刪除，畫面上的查詢才會即時更新
            try modelContext.fetch(FetchDescriptor<Transaction>()).forEach(modelContext.delete)
            try modelContext.fetch(FetchDescriptor<Account>()).forEach(modelContext.delete)
            try modelContext.fetch(FetchDescriptor<Category>()).forEach(modelContext.delete)
            try modelContext.fetch(FetchDescriptor<Budget>()).forEach(modelContext.delete)
            try modelContext.save()
            MainTabs.preloadDefaultData(in: modelContext)
            alertMessage = "已清除所有資料。"
        } catch {
            modelContext.rollback()
            alertMessage = "清除失敗：\(error.localizedDescription)"
        }
    }

    // MARK: - 動作驗證（依 Face ID 安全鎖狀態）

    /// 安全鎖開啟：優先 Face ID，失敗退回備份密碼。
    /// 安全鎖關閉：直接用備份密碼驗證（尚未設定密碼則放行）。
    private func authorizeAction(reason: String, action: @escaping () -> Void) {
        if securityManager.isBiometricLockEnabled {
            securityManager.authenticate(reason: reason) { success in
                if success {
                    // Face ID 面板剛收起，稍等再執行（要開 sheet / 分享面板）
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        action()
                    }
                } else {
                    promptBackupPassword(action: action)   // 退回備份密碼
                }
            }
        } else {
            promptBackupPassword(action: action)
        }
    }

    /// 用備份密碼驗證後執行；尚未設定密碼時無從驗證，直接執行。
    private func promptBackupPassword(action: @escaping () -> Void) {
        guard let stored = BackupKeychain.load(), !stored.isEmpty else {
            action()
            return
        }
        pendingAuthAction = action
        authPasswordInput = ""
        authPasswordWrong = false
        showAuthPassword = true
    }

    // MARK: - 手動匯出（加密存資料夾 + 純 CSV 分享）

    private func exportNow() {
        do {
            _ = try CSVExportService.export(in: modelContext, auto: false)               // 有密碼加密、沒密碼存純 CSV
            let shareURL = try CSVExportService.makePlainCSVForSharing(in: modelContext) // 純 CSV 分享
            shareItem = ShareItem(url: shareURL)                                         // 用 SwiftUI sheet 開分享面板
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    // MARK: - 匯入處理

    private func handleImportPicked(_ result: Result<URL, Error>) {
        switch result {
        case .success(let url):
            // 加密備份先用 Keychain 的備份密碼試，失敗再跳出手動輸入
            let isEncrypted = BackupFormat.isEncrypted(url)
            let password = isEncrypted ? BackupKeychain.load() : nil
            attemptPreview(url: url, password: password)
        case .failure(let error):
            alertMessage = error.localizedDescription
        }
    }

    private func attemptPreview(url: URL, password: String?) {
        do {
            let preview = try CSVImportService.preview(from: url, in: modelContext, password: password)
            if preview.rows.isEmpty {
                alertMessage = "沒有需要匯入的新交易。\n略過重複 \(preview.duplicates) 筆、格式錯誤 \(preview.invalid) 筆。"
            } else {
                importPreview = preview
                showImportConfirm = true
            }
            pendingImportURL = nil
        } catch CSVImportError.needPassword {
            // 加密檔但還沒密碼 → 跳出輸入框
            pendingImportURL = url
            importPasswordWrong = false
            importPasswordInput = ""
            showImportPassword = true
        } catch BackupCrypto.CryptoError.badPassword {
            // 密碼錯 → 重新跳出輸入框並提示
            pendingImportURL = url
            importPasswordWrong = true
            importPasswordInput = ""
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { showImportPassword = true }
        } catch {
            alertMessage = error.localizedDescription
        }
    }

    private func runImport(adjustBalances: Bool) {
        guard let preview = importPreview else { return }
        defer { importPreview = nil }

        do {
            let result = try CSVImportService.apply(preview, adjustBalances: adjustBalances, in: modelContext)

            var message = "已匯入 \(result.imported) 筆交易。"
            if !result.createdAccounts.isEmpty {
                message += "\n新建帳戶（類型預設為現金，餘額 0，可到「帳戶」修改）：\(result.createdAccounts.joined(separator: "、"))"
            }
            if !result.createdCategories.isEmpty {
                message += "\n新建分類：\(result.createdCategories.joined(separator: "、"))"
            }
            alertMessage = message
        } catch {
            alertMessage = "匯入失敗：\(error.localizedDescription)"
        }
    }

    // MARK: - 在「檔案」App 開啟備份資料夾

    private func openBackupFolderInFiles() {
        do {
            let folder = try CSVExportService.ensureFolder()
            let encoded = folder.path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? folder.path
            if let url = URL(string: "shareddocuments://" + encoded) {
                UIApplication.shared.open(url)
            }
        } catch {
            alertMessage = error.localizedDescription
        }
    }
}
