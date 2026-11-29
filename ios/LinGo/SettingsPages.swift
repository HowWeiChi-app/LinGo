import SwiftUI
import SwiftData

// MARK: - 設定頁共用元件（排法比照捲字 JuanGo）

/// 入口列：圖示色塊、標題、目前狀態。
struct SettingsRow: View {
    private let icon: String
    private let title: String
    private let subtitle: String

    init(_ icon: String, _ title: String, _ subtitle: String) {
        self.icon = icon
        self.title = title
        self.subtitle = subtitle
    }

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .appFont(.headline)
                    .foregroundStyle(Color.appTextTitle)
                Text(subtitle)
                    .appFont(.footnote, weight: .semibold)
                    .foregroundStyle(Color.appTextBody.opacity(0.7))
            }
        } icon: {
            Image(systemName: icon)
                .appFont(.subheadline, weight: .semibold)
                .foregroundStyle(Color.appOnStriking)
                .frame(width: 30, height: 30)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.appTextStriking))
        }
        .padding(.vertical, 4)
    }
}

/// 左邊名稱、右邊內容的唯讀列。
struct SettingsInfoRow: View {
    let title: String
    let value: String

    var body: some View {
        LabeledContent {
            Text(value)
                .foregroundStyle(Color.appTextBody.opacity(0.7))
        } label: {
            Text(title)
                .foregroundStyle(Color.appTextBody)
        }
    }
}

/// 主題色格子（比照捲字 JuanGo）：紙色方塊，下緣是主色色帶。
struct ThemeGrid: View {
    @Binding var selection: String

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
            ForEach(AppTheme.all) { theme in
                Button { selection = theme.id } label: { swatch(theme) }
                    .buttonStyle(.plain)
                    .accessibilityLabel(theme.name)
                    .accessibilityAddTraits(selection == theme.id ? .isSelected : [])
            }
        }
    }

    private func swatch(_ theme: AppTheme) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11, style: .continuous)
        return VStack(alignment: .leading, spacing: 0) {
            Text("Aa")
                .appFont(.title3, weight: .bold)
                .foregroundStyle(theme.swatchAccent)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(10)
            Spacer(minLength: 0)
            HStack {
                Text(theme.name)
                Spacer()
                if selection == theme.id { Image(systemName: "checkmark") }
            }
            .appFont(.caption, weight: .bold)
            .foregroundStyle(theme.swatch)
            .padding(.horizontal, 10)
            .frame(height: 28)
            .background(theme.swatchAccent)
        }
        .frame(height: 76)
        .background(theme.swatch)
        .clipShape(shape)
        .overlay(shape.strokeBorder(selection == theme.id ? Color.appTextTitle : .clear, lineWidth: 2))
    }
}

extension View {
    /// 設定頁和子頁共用的背景
    func themedForm() -> some View {
        scrollContentBackground(.hidden)
            .background(Color.appBackground.ignoresSafeArea())
    }
}

// MARK: - 設定 › 帳戶

struct AccountSettings: View {
    @Environment(\.modelContext) private var modelContext
    @Query(sort: \Account.name) private var accounts: [Account]

    @State private var editingAccount: Account?
    @State private var showAddAccountSheet = false

    var body: some View {
        Form {
            Section {
                ForEach(accounts) { account in
                    HStack {
                        Image(systemName: getAccountIcon(account.type))
                            .foregroundStyle(Color.appTextStriking)
                            .frame(width: 24)

                        Text(account.name)
                            .foregroundStyle(Color.appTextBody)

                        Spacer()

                        Text("$\(Int(account.balance))")
                            .bold()
                            .foregroundStyle(Color.appTextBody.opacity(0.7))
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { editingAccount = account }
                }
                .onDelete(perform: deleteAccount)

                Button {
                    showAddAccountSheet = true
                } label: {
                    Label("新增帳戶/錢包", systemImage: "plus.circle")
                        .foregroundStyle(Color.appTextStriking)
                }
            } footer: {
                Text("點一下編輯，左滑刪除。")
                    .appFont(.footnote)
            }
            .listRowBackground(Color.appCard)
        }
        .themedForm()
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

    private func deleteAccount(offsets: IndexSet) {
        for index in offsets {
            modelContext.delete(accounts[index])
        }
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
        Form {
            Section {
                Toggle(isOn: $autoExportEnabled) {
                    Text(hasBackupPassword ? "自動加密備份" : "自動備份")
                        .foregroundStyle(Color.appTextBody)
                }
                .tint(Color.appTextStriking)

                if autoExportEnabled {
                    AppMenuPicker(
                        title: "備份間隔",
                        options: intervalOptions,
                        selection: $autoExportIntervalRaw
                    )

                    AppMenuPicker(
                        title: "保留最近份數",
                        options: keepOptions,
                        selection: $autoExportKeep
                    )

                    SettingsInfoRow(
                        title: "上次自動備份",
                        value: lastAutoExport > 0
                            ? Date(timeIntervalSince1970: lastAutoExport)
                                .formatted(date: .abbreviated, time: .shortened)
                            : "尚未備份"
                    )
                }
            } footer: {
                Text("到期後，下次打開 App 時備份。")
                    .appFont(.footnote)
            }
            .listRowBackground(Color.appCard)
        }
        .themedForm()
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
        Form {
            Group {
                Section("授權") {
                    Text("程式碼採 PolyForm Noncommercial 1.0.0，不可商業使用。圖示是 Apple SF Symbols。")
                        .appFont(.subheadline)
                        .foregroundStyle(Color.appTextBody)
                }
                Section {
                    Link("GitHub 原始碼", destination: URL(string: "https://github.com/HowWeiChi-app/LinGo")!)
                } header: {
                    Text("隱私")
                } footer: {
                    Text("帳本存在這台裝置，備份位置由你決定；放在 iCloud 雲碟的備份，刪除 App 後仍會保留。檢查更新時只向 GitHub 讀版本資訊。登入帳號時，Email 會送到和捲字共用的帳號伺服器（Supabase）。兩者都不送出帳本資料。")
                        .appFont(.footnote)
                }
            }
            .listRowBackground(Color.appCard)
        }
        .themedForm()
        .navigationTitle("關於與授權")
    }
}
