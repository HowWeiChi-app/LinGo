import SwiftUI
import SwiftData
import UniformTypeIdentifiers

// MARK: - 分享項目（給 .sheet(item:) 用）

struct ShareItem: Identifiable {
    let id = UUID()
    let url: URL
}

struct SettingsView: View {
    /// 打開設定後直接進「自動備份」（新手導覽最後一步）
    var openBackup = false
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var modelContext
    @Query private var budgets: [Budget]

    @StateObject private var securityManager = SecurityManager.shared
    private var cloud: Cloud { .shared }

    // MARK: - 每日提醒

    @AppStorage(Reminders.Keys.on) private var reminderOn = false
    @AppStorage(Reminders.Keys.minutes) private var reminderMinutes = Reminders.defaultMinutes
    @Environment(\.scenePhase) private var scenePhase

    // MARK: - 清除資料

    @State private var showWipeConfirm = false
    @State private var showReplayConfirm = false
    @State private var showAutoBackup = false
    @State private var backupOpened = false
    /// 在這個視窗裡改過外觀（見 `AppSettings.sheetScheme`）
    @State private var schemeChanged = false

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

    /// 每日提醒列的狀態文字
    private var reminderSummary: String {
        guard reminderOn else { return "每日提醒已關閉" }
        return NotificationAccess.shared.denied ? "通知未開啟" : "每天 \(Reminders.timeText(reminderMinutes))"
    }

    /// 自動備份列的狀態文字
    private var autoBackupSummary: String {
        guard autoExportEnabled else { return "自動備份已關閉" }
        let keep = autoExportKeep == 0 ? "不限份數" : "保留 \(autoExportKeep) 份"
        return "\(autoExportIntervalRaw)・\(keep)"
    }

    // MARK: - View

    var body: some View {
        @Bindable var settings = settings
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    SectionBox(header: "帳號", verticalPadding: 6) {
                        VStack(spacing: 0) {
                            SettingsRow("person.crop.circle.fill", "帳號", cloud.session.map { "已登入 \($0.email)" } ?? "登入後可查看 Pro 狀態") { CloudAccountView() }
                            Divider().padding(.leading, 42)
                            SettingsRow("sparkles", "零記 Pro", ProStore.shared.planName) { ProSettingsView() }
                        }
                    }
                    SectionBox(header: "帳本", verticalPadding: 6) {
                        VStack(spacing: 0) {
                            SettingsRow("chart.pie.fill", "每月預算", "$\(Int(budgets.first?.totalAmount ?? 10000).formatted())",
                                        action: { showBudgetSettingSheet = true })
                            Divider().padding(.leading, 42)
                            SettingsRow("bell.fill", "每日提醒", reminderSummary) { ReminderSettings() }
                        }
                    }
                    SectionBox(header: "外觀", footer: appearanceFooter, verticalPadding: 6) {
                        VStack(spacing: 0) {
                            AppMenuPicker(title: "外觀", selection: $settings.appearance,
                                          options: [("跟隨系統", 0), ("淺色", 1), ("深色", 2)])
                                .sectionRow()
                            Divider()
                            AppMenuPicker(title: "字體", selection: $settings.fontStyle,
                                          options: AppFont.options.enumerated().map { ($0.element.name, $0.offset) })
                                .sectionRow()
                            Divider()
                            ThemeGrid(selection: $settings.themeID).padding(.vertical, 10)
                        }
                    }
                    SectionBox {
                        Toggle("震動回饋", isOn: $settings.haptics).sectionRow()
                    }
                    SectionBox(header: "安全") {
                        Toggle("Face ID 安全鎖", isOn: lockBinding).sectionRow()
                    }
                    SectionBox(header: "備份", footer: hasBackupPassword
                               ? "備份會加密，分享的 CSV 不加密。忘記密碼就無法還原。"
                               : "沒有備份密碼時，備份和分享的 CSV 都不加密。", verticalPadding: 6) {
                        VStack(spacing: 0) {
                            SettingsRow("clock.arrow.circlepath", "自動備份", autoBackupSummary) { AutoBackupSettings() }
                            Divider().padding(.leading, 42)
                            SettingsRow("key.fill", "備份密碼", hasBackupPassword ? "已設定" : "未設定", action: {
                                authorizeAction(reason: "驗證身分以管理備份密碼") { showPasswordMenu = true }
                            })
                            Divider().padding(.leading, 42)
                            SettingsRow("externaldrive.fill", "儲存位置", backupFolderName ?? "本機（預設）", action: {
                                authorizeAction(reason: "驗證身分以變更備份儲存位置") { showFolderPicker = true }
                            })
                            Divider()
                            if backupFolderName != nil {
                                SettingsButton("改回存本機") {
                                    authorizeAction(reason: "驗證身分以將備份改存本機") {
                                        do {
                                            _ = try CSVExportService.moveBackupsToLocal()
                                            backupFolderName = nil
                                        } catch {
                                            alertMessage = "搬回本機失敗：\(error.localizedDescription)"
                                        }
                                    }
                                }
                                Divider()
                            }
                            SettingsButton("匯出並分享 CSV") {
                                authorizeAction(reason: "驗證身分以匯出資料") { exportNow() }
                            }
                            Divider()
                            SettingsButton("從備份匯入資料") {
                                authorizeAction(reason: "驗證身分以匯入備份資料") { showImporter = true }
                            }
                        }
                    }
                    SectionBox(header: "說明") {
                        VStack(spacing: 0) {
                            SettingsButton("重看新手導覽") { dismiss(); Tour.shared.start(after: 0.7) }
                            Divider()
                            SettingsButton("重做初始設定") { showReplayConfirm = true }
                            Divider()
                            LabeledContent("主要貨幣", value: "新台幣 (TWD)").sectionRow()
                            Divider()
                            LabeledContent("版本", value: appVersion).sectionRow()
                            Divider()
                            SettingsTextLink("關於與授權") { AboutView() }
                        }
                    }
                    SectionBox(header: "重設與清除") {
                        SettingsButton("清除所有資料", destructive: true) {
                            authorizeAction(reason: "驗證身分以清除所有資料") { showWipeConfirm = true }
                        }
                    }
                }
                .padding(.horizontal, 18)
                .padding(.top, 8)
                .padding(.bottom, 28)
                .hingeCentered()
            }
            .navigationTitle("設定")
            .themedBackground(title: "設定")
            .ownBarItems([OwnBarButton(title: "完成", icon: "checkmark") { dismiss() }], back: false)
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
            .navigationDestination(isPresented: $showAutoBackup) { AutoBackupSettings() }
            .task {   // 等設定頁滑上來再進去，使用者才看得出這一頁在設定裡
                guard openBackup, !backupOpened else { return }   // 從那一頁返回時會再跑一次，不能又推進去
                try? await Task.sleep(for: .milliseconds(500))
                if !Task.isCancelled { backupOpened = true; showAutoBackup = true }
            }
            .appAlert("重做初始設定？", isPresented: $showReplayConfirm) {
                Button("開始") { settings.welcomed = true; settings.onboarded = false; dismiss() }
                Button("取消", role: .cancel) {}
            } message: { Text("將重新設定每月預算、提醒與外觀。帳本資料將保留。") }
            .appAlert("清除所有資料？", isPresented: $showWipeConfirm) {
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
            .appAlert(importConfirmTitle, isPresented: $showImportConfirm) {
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
            .appAlert("提示", isPresented: Binding(
                get: { alertMessage != nil },
                set: { if !$0 { alertMessage = nil } }
            )) {
                Button("好") {}
            } message: {
                Text(alertMessage ?? "")
            }
            .appAlert("備份密碼", isPresented: $showPasswordMenu) {
                Button(hasBackupPassword ? "更新備份密碼" : "設定備份密碼") {
                    // 等 Alert 收起後再開輸入框，才不會被吞掉
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                        backupPasswordInput = ""
                        showSetPassword = true
                    }
                }
                if hasBackupPassword {
                    Button("關閉備份密碼", role: .destructive) {
                        BackupKeychain.clear()
                        hasBackupPassword = false
                    }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text(hasBackupPassword
                     ? "目前已設定備份密碼。更新後，用舊密碼加密的備份仍需輸入舊密碼才能還原。關閉後，之後的備份將不加密。"
                     : "尚未設定備份密碼。目前自動備份與手動備份皆為未加密 CSV；設定密碼後會改為 AES 加密。")
            }
            .appAlert(hasBackupPassword ? "更新備份密碼" : "設定備份密碼", isPresented: $showSetPassword) {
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
            .appAlert("輸入備份密碼", isPresented: $showImportPassword) {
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
            .appAlert("輸入備份密碼", isPresented: $showAuthPassword) {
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
        .preferredColorScheme(schemeChanged ? settings.sheetScheme : settings.colorScheme)
        .onChange(of: settings.appearance) { schemeChanged = true }
    }

    // MARK: - 外觀與安全鎖

    private var appVersion: String {
        let info = Bundle.main.infoDictionary
        return "\(info?["CFBundleShortVersionString"] as? String ?? "")(\(info?["CFBundleVersion"] as? String ?? ""))"
    }

    private var appearanceFooter: String? {
        if let d = AppFont.shared.downloading { return "正在下載\(d)…" }
        if let f = AppFont.shared.failed { return "\(f)下載失敗，請連接網路後重新選擇。" }
        return nil
    }

    /// 開啟和關閉都要先驗證本人
    private var lockBinding: Binding<Bool> {
        Binding {
            securityManager.isBiometricLockEnabled
        } set: { on in
            securityManager.authenticate(reason: on ? "驗證以啟用安全鎖" : "驗證以關閉安全鎖") { success in
                guard success else { return }
                securityManager.isBiometricLockEnabled = on
                securityManager.isUnlocked = true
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
