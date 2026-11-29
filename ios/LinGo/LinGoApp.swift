import SwiftUI
import SwiftData

@main
struct LinGoApp: App {

    init() {
        // 導覽列 / 分段選擇器 / 分頁列的字體與顏色（依使用者選擇）
        AppFontStyle.current.applyUIKitAppearance()

        // 冷啟動時，若手札體 / 宋體還沒就緒就向系統啟用，完成後自動重新套用
        AppFontStyle.prepareOnLaunch()
    }

    var body: some Scene {
        WindowGroup {
            AppRootView()
        }
        .modelContainer(DataController.shared)
    }
}

private struct AppRootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var security = SecurityManager.shared

    @State private var modelContainer: ModelContainer?
    @State private var storeError: String?
    @State private var previousPhase: ScenePhase = .active

    var body: some View {
        Group {
            // 主內容（資料就緒後顯示 MainTabs）
            if let modelContainer {
                MainTabs()
                    .modelContainer(modelContainer)
                    .modifier(UpdateReminders())   // 新版與簽名到期提醒（鎖定畫面蓋在它上面）
            } else {
                VStack(spacing: 16) {
                    if let storeError {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.largeTitle)
                            .foregroundStyle(.orange)
                        Text("無法開啟帳本資料")
                            .font(.headline)
                        Text(storeError)
                            .font(.footnote)
                            .multilineTextAlignment(.center)
                            .foregroundStyle(.secondary)
                        Button("重新嘗試", action: loadStore)
                            .buttonStyle(.borderedProminent)
                    } else {
                        ProgressView("正在開啟帳本…")
                    }
                }
                .padding(24)
            }
        }
        .appFontEnvironment()   // 全域字體（含「粗體文字」輔助功能設定）
        .task(loadStore)

        // 冷啟動：若已啟用鎖且未解鎖，立刻遮住並驗證
        .onAppear {
            AppearanceMode.apply()
            Reminders.sync()
            if security.isBiometricLockEnabled && !security.isUnlocked {
                LockOverlayManager.shared.show()
                security.authenticateUser()
            }
        }

        // 前景/背景切換
        .onChange(of: scenePhase) { _, newPhase in
            defer { previousPhase = newPhase }

            switch newPhase {
            case .active:
                // 字體若還沒就緒（例如剛下載完），回到前景再確認一次
                AppFontStyle.prepareOnLaunch()
                Reminders.sync()

                if security.isBiometricLockEnabled && !security.isUnlocked {
                    LockOverlayManager.shared.show()
                    // 只在「真正從背景返回」時自動跳驗證，
                    // 避免 Face ID 取消後（inactive→active）無限重跳
                    if previousPhase == .background {
                        security.authenticateUser()
                    }
                } else {
                    LockOverlayManager.shared.hide()
                }

            case .background:
                Reminders.sync()
                if security.isBiometricLockEnabled {
                    security.lock()
                    LockOverlayManager.shared.show()   // 背景也遮住 → App 切換器不外洩
                }

            default:
                break
            }
        }

        // 解鎖成功 → 移除遮罩
        .onChange(of: security.isUnlocked) { _, unlocked in
            if unlocked {
                LockOverlayManager.shared.hide()
            } else if security.isBiometricLockEnabled {
                LockOverlayManager.shared.show()
            }
        }
    }

    @MainActor
    private func loadStore() {
        guard modelContainer == nil else { return }
        do {
            modelContainer = try ModelContainer(
                for: Account.self, Category.self, Budget.self, Transaction.self
            )
            storeError = nil
        } catch {
            storeError = error.localizedDescription
        }
    }
}

struct MainTabs: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    private enum Tabs: Hashable {
        case summary, ledger, add, analytics, settings
    }

    @State private var selectedTab: Tabs = .summary

    // 分頁列只放圖示、不放文字（比照捲字 JuanGo）；名稱仍會由 VoiceOver 唸出
    private func tabIcon(_ title: String, _ symbol: String) -> some View {
        Image(systemName: symbol).accessibilityLabel(title)
    }

    // MARK: - 預設分類種子

    private static let expenseCategorySeed: [(name: String, icon: String, hex: String)] = [
        ("早餐", "sunrise.fill",            "#8A9A5B"),
        ("午餐", "fork.knife",             "#4A5A2E"),
        ("晚餐", "sunset.fill",            "#D97E62"),
        ("宵夜", "moon.stars.fill",       "#7498A0"),
        ("飲品", "mug",                    "#B08968"),
        ("酒類", "wineglass.fill",         "#EBD9B4"),
        ("交通", "train.side.rear.car",  "#5E4A4A"),
        ("文具", "pencil.and.ruler",      "#A896C0"),
        ("娛樂", "gamecontroller.fill",   "#566B34"),
        ("訂閱", "purchased",            "#B86B2E"),
        ("其他", "ellipsis.circle.fill",    "#BE3E26")
    ]

    private static let incomeCategorySeed: [(name: String, icon: String, hex: String)] = [
        ("餐費",   "dollarsign.square",   "#2B4860"),
        ("零用錢", "banknote.fill",        "#A14E2E"),
        ("獎金",   "creditcard.rewards", "#4E2235"),
        ("其他",   "ellipsis.circle.fill",   "#9A978E"),
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.appBackground
                .ignoresSafeArea()

            // 切換分頁時舊畫面淡出、新畫面淡入
            TabView(selection: Binding(get: { selectedTab }, set: { new in
                if new != selectedTab { TabCrossfade.run() }
                selectedTab = new
            })) {

                // 各分頁內容維持原本的 appCard tint；外層的 tint 只用在分頁列選取色
                Tab(value: Tabs.summary) {
                    SummaryTab().tint(Color.appCard)
                } label: { tabIcon("摘要", "house.fill") }

                Tab(value: Tabs.ledger) {
                    LedgerTab().tint(Color.appCard)
                } label: { tabIcon("帳本", "book.closed.fill") }

                Tab(value: Tabs.add) {
                    RecordTab().tint(Color.appCard)
                } label: { tabIcon("記帳", "plus.circle.fill") }

                Tab(value: Tabs.analytics) {
                    AnalyticsTab().tint(Color.appCard)
                } label: { tabIcon("分析", "chart.bar.fill") }

                Tab(value: Tabs.settings) {
                    SettingsTab().tint(Color.appCard)
                } label: { tabIcon("設定", "gearshape.fill") }
            }
            .tint(Color.appTextStriking)
            .tabBarMinimizeBehavior(.never)   // 分頁列固定顯示完整大小
            .onAppear {
                Self.preloadDefaultData(in: modelContext)
                RecurringService.processDueTransactions(in: modelContext)
                try? CSVExportService.ensureFolder()                       // 讓「檔案」App 看得到資料夾
                CSVExportService.runAutoExportIfNeeded(in: modelContext)   // 自動匯出
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    RecurringService.processDueTransactions(in: modelContext)
                    CSVExportService.runAutoExportIfNeeded(in: modelContext)
                }
            }
        }
    }

    // MARK: - 預載預設資料

    static func preloadDefaultData(in modelContext: ModelContext) {
        // 帳戶：僅在完全沒有帳戶時建立
        if let existingAccounts = try? modelContext.fetch(FetchDescriptor<Account>()),
           existingAccounts.isEmpty {
            modelContext.insert(Account(name: "現金",     type: .cash,       balance: 2000))
            modelContext.insert(Account(name: "VISA",   type: .debitCard,  balance: 1000))
        }

        // 分類：補齊缺少的預設分類（不受帳戶影響，既有資料庫也會補）
        seedMissingCategories(in: modelContext)

        try? modelContext.save()
    }

    /// 逐一檢查預設分類，缺哪個就補哪個（以「名稱 + 收支別」判斷是否已存在）
    private static func seedMissingCategories(in modelContext: ModelContext) {
        let existing = (try? modelContext.fetch(FetchDescriptor<Category>())) ?? []

        func exists(_ name: String, isExpense: Bool) -> Bool {
            existing.contains { $0.name == name && $0.isExpense == isExpense }
        }
        func nextOrder(isExpense: Bool) -> Int {
            (existing.filter { $0.isExpense == isExpense }.map(\.order).max() ?? -1) + 1
        }

        var expenseOrder = nextOrder(isExpense: true)
        for c in expenseCategorySeed where !exists(c.name, isExpense: true) {
            let cat = Category(name: c.name, iconName: c.icon, hexColor: c.hex, isExpense: true)
            cat.order = expenseOrder
            expenseOrder += 1
            modelContext.insert(cat)
        }

        var incomeOrder = nextOrder(isExpense: false)
        for c in incomeCategorySeed where !exists(c.name, isExpense: false) {
            let cat = Category(name: c.name, iconName: c.icon, hexColor: c.hex, isExpense: false)
            cat.order = incomeOrder
            incomeOrder += 1
            modelContext.insert(cat)
        }
    }
}
