import SwiftUI
import SwiftData

@main
struct LinGoApp: App {
    @State private var settings = AppSettings.shared

    init() {
        AppFont.shared.applyAppearance()   // before the first screen, so its navigation titles pick it up
    }

    var body: some Scene {
        WindowGroup {
            ZStack {
                AppRootView()
                FontLoadingMask()
            }
            .dynamicTypeSize(...AppFont.largestSize)   // 字再大會擠壞固定高度的按鈕
            .environment(settings)
            .tint(settings.theme.accent)
            .fontDesign(settings.fontDesign)
            .font(.app(.body))
            .task { AppFont.shared.prepare(); AppFont.shared.applyAppearance() }
            .onChange(of: settings.fontStyle) { AppFont.shared.styleChanged() }
            .onReceive(NotificationCenter.default.publisher(for: UIContentSizeCategory.didChangeNotification)) { _ in AppFont.shared.styleChanged() }
            .onChange(of: settings.themeID) { AppFont.shared.applyAppearance() }
            .preferredColorScheme(settings.colorScheme)
            .environment(\.locale, .zh)
        }
        .modelContainer(DataController.shared)
    }
}

private struct AppRootView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var security = SecurityManager.shared

    @State private var modelContainer: ModelContainer?
    @State private var storeError: String?
    @State private var previousPhase: ScenePhase = .active

    var body: some View {
        ZStack {
            settings.theme.background.ignoresSafeArea()
            PaperGrainView().ignoresSafeArea()
            // 主內容（資料就緒後顯示 MainTabs）
            if let modelContainer {
                if settings.onboarded {
                    MainTabs()
                        .modelContainer(modelContainer)
                        .modifier(UpdateReminders())   // 新版與簽名到期提醒（鎖定畫面蓋在它上面）
                        .accessibilityHidden(Tour.shared.index != nil)
                        .transition(.opacity)
                } else {
                    WelcomeGate()
                        .modelContainer(modelContainer)
                        .readableColumn().hingeCentered().transition(.opacity)
                }
            } else if let storeError {
                VStack(spacing: 18) {
                    EmptyState("無法開啟帳本資料", icon: "exclamationmark.triangle.fill", message: storeError)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("重新嘗試", action: loadStore)
                        .buttonStyle(PillButtonStyle(fill: .themeAccent, foreground: .onAccent, glass: true))
                }
                .padding(.horizontal, 18)
                .readableColumn()
            } else {
                ProgressView { Text("正在開啟帳本…").font(.app(.subheadline)).foregroundStyle(.textSecondary) }
            }
        }
        .animation(.easeInOut(duration: 0.4), value: settings.onboarded)
        .overlay { TourOverlay() }   // 新手導覽
        .task(loadStore)

        // 冷啟動：若已啟用鎖且未解鎖，立刻遮住並驗證
        .onAppear {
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
                Task {
                    await Cloud.shared.recoverSession()   // 平常什麼都不做
                    await Cloud.shared.loadSubscription()
                    await ProStore.shared.syncStore()
                }
                AppFont.shared.prepare()   // 上次沒網路、字體沒下載成功的話再試一次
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
            let container = try ModelContainer(
                for: Account.self, Category.self, Budget.self, Transaction.self
            )
            settings.skipWelcome(hasData: (try? container.mainContext.fetchCount(FetchDescriptor<Account>())) ?? 1 > 0)
            modelContainer = container
            storeError = nil
        } catch {
            storeError = error.localizedDescription
        }
    }
}

enum AppTab: Hashable { case summary, ledger, add, analytics, settings }

struct MainTabs: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.scenePhase) private var scenePhase

    @State private var tab: AppTab = .summary

    /// 從頁面裡的按鈕換分頁：舊畫面淡出成新畫面（TabCrossfade）；點分頁列則直接切換，和捲字一樣
    private func select(_ new: AppTab) {
        if new != tab { TabCrossfade.run() }
        tab = new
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
        TabView(selection: $tab) {
            // 系統分頁列，只換圖示（TabBar.swift）；順序要和 TabIcons.order 一致
            Tab(value: AppTab.summary) { SummaryTab { select(.add) } } label: { TabIcons.image("house").accessibilityLabel("摘要") }
            Tab(value: AppTab.ledger) { LedgerTab() } label: { TabIcons.image("text.book.closed").accessibilityLabel("帳本") }
            Tab(value: AppTab.add) { RecordTab() } label: { TabIcons.image("plus.app").accessibilityLabel("記帳") }
            Tab(value: AppTab.analytics) { AnalyticsTab() } label: { TabIcons.image("chart.bar").accessibilityLabel("分析") }
            Tab(value: AppTab.settings) { SettingsTab() } label: { TabIcons.image("gearshape").accessibilityLabel("設定") }
        }
        // 頁面直接切換，不淡入淡出。只關「換分頁」這一下：不指定 value 會把五個分頁裡所有的動畫都關掉
        .transaction(value: tab) { $0.animation = nil }
        .background(TabBarStyler())
        .tint(Color.themeAccent)
        .onChange(of: Tour.shared.step?.tab) { _, t in if let t { tab = t } }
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
