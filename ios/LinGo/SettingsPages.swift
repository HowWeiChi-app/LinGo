import SwiftUI
import SwiftData

// MARK: - 設定頁共用元件（同捲字 JuanGo 的設定頁）

/// 圖示色塊、標題、目前狀態。
struct SettingsRowLabel: View {
    let icon: String, title: String, subtitle: String

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            LIcon(icon).font(.app(.subheadline, .semibold)).foregroundStyle(Color.onAccent)
                .frame(width: 30, height: 30).background(RoundedRectangle(cornerRadius: Radius.sm, style: .continuous).fill(Color.themeAccent))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.app(.headline)).foregroundStyle(.primary)
                Text(subtitle).font(.app(.footnote, .semibold)).foregroundStyle(.textSecondary).lineLimit(1)
            }
        }
        .padding(.vertical, 10)
    }
}

/// 入口列：點了進子頁，或執行 `action`（開視窗）。
struct SettingsRow<Destination: View>: View {
    private let label: SettingsRowLabel
    private let destination: (() -> Destination)?
    private let action: () -> Void

    init(_ icon: String, _ title: String, _ subtitle: String, @ViewBuilder destination: @escaping () -> Destination) {
        label = SettingsRowLabel(icon: icon, title: title, subtitle: subtitle)
        self.destination = destination
        action = {}
    }

    var body: some View {
        Group {
            if let destination {
                NavigationLink { destination() } label: { row }
            } else {
                Button(action: action) { row }
            }
        }
        .buttonStyle(.press)
    }

    private var row: some View {
        HStack(spacing: 12) {
            label
            Spacer(minLength: 0)
            LIcon("chevron.right").font(.app(.footnote, .semibold)).foregroundStyle(.textTertiary)
        }
        .contentShape(Rectangle())
    }
}

extension SettingsRow where Destination == EmptyView {
    init(_ icon: String, _ title: String, _ subtitle: String, action: @escaping () -> Void) {
        label = SettingsRowLabel(icon: icon, title: title, subtitle: subtitle)
        destination = nil
        self.action = action
    }
}

/// 只有文字的動作列。
struct SettingsButton: View {
    let title: String
    let destructive: Bool
    let action: () -> Void

    init(_ title: String, destructive: Bool = false, action: @escaping () -> Void) {
        self.title = title
        self.destructive = destructive
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            HStack {
                Text(title).foregroundStyle(destructive ? .red : Color.themeAccent)
                Spacer()
            }
            .sectionRow()
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
    }
}

/// 只有文字的入口列。
struct SettingsTextLink<Destination: View>: View {
    let title: String
    let destination: () -> Destination

    init(_ title: String, @ViewBuilder destination: @escaping () -> Destination) {
        self.title = title
        self.destination = destination
    }

    var body: some View {
        NavigationLink { destination() } label: {
            HStack {
                Text(title).foregroundStyle(.primary)
                Spacer()
                LIcon("chevron.right").font(.app(.footnote, .semibold)).foregroundStyle(.textTertiary)
            }
            .sectionRow()
            .contentShape(Rectangle())
        }
        .buttonStyle(.press)
    }
}

// MARK: - 設定 › 帳戶

struct AccountSettings: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Account.name) private var accounts: [Account]

    @State private var editingAccount: Account?
    @State private var showAddAccountSheet = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SectionBox(footer: "點一下編輯，左滑刪除。", horizontalPadding: 0) {
                    VStack(spacing: 0) {
                        ForEach(accounts) { account in
                            SwipeToDeleteRow(edgeInset: 16, onTap: { editingAccount = account }, onDelete: { delete(account) }) {
                                // 刪除後列還會多畫一次，讀已刪除的資料會閃退
                                if !account.isDeleted, account.modelContext != nil {
                                    LabeledContent {
                                        Text("$\(Int(account.balance))").font(.app(.body, .semibold)).monospacedDigit()
                                    } label: {
                                        HStack(spacing: 14) {
                                            LIcon(getAccountIcon(account.type)).foregroundStyle(Color.themeAccent).frame(width: 24)
                                            Text(account.name).foregroundStyle(.primary)
                                        }
                                    }
                                    .sectionRow()
                                }
                            }
                            Divider().padding(.horizontal, 16)
                        }
                        Button { showAddAccountSheet = true } label: {
                            HStack {
                                Label { Text("新增帳戶/錢包") } icon: { LIcon("plus.circle.fill") }
                                    .font(.app(.headline)).foregroundStyle(Color.themeAccent)
                                Spacer()
                            }
                            .padding(.horizontal, 16).sectionRow().contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                    }
                }
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28).hingeCentered()
        }
        .systemSwipeContainer()
        .themedBackground(title: "帳戶")
        .navigationTitle("帳戶")
        .sheet(isPresented: $showAddAccountSheet) {
            AddAccountSheet { name, type, balance in
                addAccount(name: name, type: type, balance: balance)
            }
        }
        .sheet(item: $editingAccount) { account in
            EditAccountSheet(account: account)
        }
    }

    // MARK: - 新增帳戶

    private func addAccount(name: String, type: AccountType, balance: Double) {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return }

        let newAccount = Account(name: trimmedName, type: type, balance: balance)
        modelContext.insert(newAccount)

        do {
            try modelContext.save()
        } catch {
            print("新增帳戶失敗: \(error.localizedDescription)")
        }
    }

    // MARK: - 帳戶圖示

    private func getAccountIcon(_ type: AccountType) -> String {
        switch type {
        case .cash:         return "bitcoinsign.circle"
        case .bank:         return "building.columns.fill"
        case .creditCard: return "creditcard.fill"
        case .debitCard:  return "creditcard"
        case .eWallet:      return "iphone.smartcard"
        case .investment: return "chart.line.uptrend.xyaxis"
        }
    }

    // MARK: - 刪除帳戶

    private func delete(_ account: Account) {
        modelContext.delete(account)
        do {
            try modelContext.save()
        } catch {
            print("刪除帳戶失敗: \(error.localizedDescription)")
        }
    }
}

// MARK: - 設定 › 自動備份

struct AutoBackupSettings: View {
    @Environment(\.modelContext) private var modelContext

    @AppStorage(CSVExportService.Keys.enabled)  private var autoExportEnabled = false
    @AppStorage(CSVExportService.Keys.interval) private var autoExportIntervalRaw = ExportInterval.weekly.rawValue
    @AppStorage(CSVExportService.Keys.keep)     private var autoExportKeep = 5
    @AppStorage(CSVExportService.Keys.last)     private var lastAutoExport: Double = 0

    @State private var hasBackupPassword = false

    private var intervalOptions: [(label: String, value: String)] {
        ExportInterval.allCases.map { (label: $0.rawValue, value: $0.rawValue) }
    }

    private let keepOptions: [(label: String, value: Int)] = [
        (label: "3 份", value: 3),
        (label: "5 份", value: 5),
        (label: "10 份", value: 10),
        (label: "不限", value: 0)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SectionBox(footer: "到期後，下次打開 App 時備份。") {
                    VStack(spacing: 0) {
                        Toggle(hasBackupPassword ? "自動加密備份" : "自動備份", isOn: $autoExportEnabled).sectionRow()
                        if autoExportEnabled {
                            Divider()
                            AppMenuPicker(title: "備份間隔", selection: $autoExportIntervalRaw, options: intervalOptions).sectionRow()
                            Divider()
                            AppMenuPicker(title: "保留最近份數", selection: $autoExportKeep, options: keepOptions).sectionRow()
                            Divider()
                            LabeledContent("上次自動備份", value: lastAutoExport > 0
                                ? Date(timeIntervalSince1970: lastAutoExport)
                                    .formatted(Date.FormatStyle(date: .abbreviated, time: .shortened, locale: .zh))
                                : "尚未備份").sectionRow()
                        }
                    }
                }
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28).hingeCentered()
        }
        .themedBackground(title: "自動備份")
        .navigationTitle("自動備份")
        .onAppear { hasBackupPassword = BackupKeychain.hasPassword }
        .onChange(of: autoExportEnabled) { _, enabled in
            if enabled {
                // 有密碼 → 加密備份；沒密碼 → 未加密備份
                CSVExportService.runAutoExportIfNeeded(in: modelContext)
            }
        }
        .onChange(of: autoExportIntervalRaw) { _, _ in
            CSVExportService.runAutoExportIfNeeded(in: modelContext)
        }
    }
}

// MARK: - 設定 › 關於與授權

struct AboutView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SectionBox(header: "授權") {
                    Text("程式碼採 PolyForm Noncommercial 1.0.0，不可商業使用。介面圖示是 Apple SF Symbols，插圖由 HowWeiChi 設計。")
                        .font(.app(.subheadline)).foregroundStyle(.primary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 8)
                }
                SectionBox(header: "隱私", footer: "帳本存在這台裝置，備份位置由你決定；放在 iCloud 雲碟的備份，刪除 App 後仍會保留。檢查更新時只向 GitHub 讀版本資訊。登入帳號時，Email 會送到和捲字共用的帳號伺服器（Supabase）。兩者都不送出帳本資料。") {
                    Link("GitHub 原始碼", destination: URL(string: "https://github.com/HowWeiChi-app/LinGo")!)
                        .frame(maxWidth: .infinity, alignment: .leading).sectionRow()
                        .buttonStyle(.press).foregroundStyle(Color.themeAccent)
                }
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28).hingeCentered()
        }
        .themedBackground(title: "關於與授權")
        .navigationTitle("關於與授權")
    }
}
