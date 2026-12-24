import SwiftUI
import StoreKit
import RevenueCat

// MARK: - 方案
//
// 現在能用的功能全部免費，這裡沒有鎖任何東西。
// 購買的寫法同捲字（RevenueCat）；`ProStore.apiKey` 還是空的，所以商店還沒開通，購買和恢復購買只會提示。

/// GOs PRO 是零記、捲字共用的訂閱；零記 Pro 是只有零記的買斷。
enum ProPlan: CaseIterable, Identifiable {
    case lingo, gos
    var id: Self { self }

    var name: String { self == .gos ? "GOs PRO" : "零記 Pro" }
    var blurb: String { self == .gos ? "零記、捲字與 GOs PRO 合作服務" : "只有零記，一次付清" }

    /// 商店的商品 ID。每個 App 要有自己的商品（跨 App 共用的 Suites 要 iOS 27），所以和捲字賣的 `gos.pro_monthly` 不同；
    /// 開頭一定要是 `gos.pro_`，捲字和伺服器靠它認出 GOs PRO。
    func productID(_ period: ProPeriod) -> String {
        self == .gos ? "gos.pro_\(period.rawValue).lingo" : "lingo.pro_lifetime"
    }

    /// 商店開通前顯示的預定價格
    func plannedPrice(_ period: ProPeriod) -> String {
        self == .lingo ? "NT$60" : period == .monthly ? "NT$80" : "NT$800"
    }

    static var productIDs: [String] { ProPeriod.allCases.map { ProPlan.gos.productID($0) } + [ProPlan.lingo.productID(.monthly)] }
}

enum ProPeriod: String, CaseIterable, Identifiable {
    case monthly, yearly
    var id: String { rawValue }
    var unit: String { self == .yearly ? "年" : "月" }
}

// MARK: - 購買

/// What the user owns, same rules as 捲字. Purchases go through RevenueCat, in 捲字's project so both apps see the same
/// customer. Signed out, they stay under an anonymous ID tied to this phone's Apple Account; signed in, the App User ID is
/// the Supabase user id, and the app asks before moving anonymous purchases into the account.
@MainActor @Observable
final class ProStore {
    static let shared = ProStore()

    /// RevenueCat 裡零記自己的 App Store 公開金鑰（appl_ 開頭；不能用捲字的，它綁捲字的 bundle id，也絕不能放 sk_ 開頭的）。
    /// 空的 = 商店還沒開通。開通前要做的事在 docs/路線圖.md。
    static let apiKey = ""
    static var isOpen: Bool { !apiKey.isEmpty }

    /// what the store says is active on this phone; the server's webhook lands a few seconds later
    private var bought: ProPlan?
    /// 帳號（在捲字買的也算）和這支手機的商店紀錄合起來。捲字 Pro 只解鎖捲字，不算在內
    var plan: ProPlan? { Cloud.shared.isGosPro ? .gos : bought }
    var isPro: Bool { plan != nil }

    /// 設定頁和 Pro 頁顯示的方案名稱
    var planName: String {
        if let plan { return plan.name }
        guard Cloud.shared.signedIn else { return "免費版" }
        if Cloud.shared.subscription == nil { return Cloud.shared.subscriptionFailed ? "無法確認方案" : "確認方案中…" }
        return "免費版"
    }

    /// 這支手機的商店紀錄裡有零記 Pro 買斷（有 GOs PRO 時也會列出來）
    private(set) var hasLifetime = false
    /// 訂閱是在零記買的，才能從這裡管理（RevenueCat 的紀錄兩個 App 共用，在捲字買的也會出現）
    private(set) var managesHere = false
    private(set) var localExpires: Date?

    struct NotOpen: LocalizedError {
        var errorDescription: String? { "商店尚未開通，App 上架後即可購買。" }
    }
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private init() { Task { await syncStore() } }

    // MARK: RevenueCat

    /// the account RevenueCat is logged in as (the Supabase user id); nil while it is anonymous or not set up
    private var storeUser: String?
    private var syncing: Task<Void, Never>?
    private var updates: Task<Void, Never>?
    /// signed in, and this phone has purchases made signed out: ask before moving them into the account
    var mergeOffer = false
    /// signed in, said no (or not yet) to merging: Pro settings keeps a button for it
    private(set) var canMerge = false
    /// store products by ID, for the localized prices
    private(set) var products: [String: StoreProduct] = [:]

    /// Keeps RevenueCat on the app's account. Queued, so a sign-out and a sign-in can't cross.
    func syncStore() async {
        let previous = syncing
        let task = Task { await previous?.value; await applySession() }
        syncing = task
        await task.value
    }

    private var sessionUser: String? {
        Cloud.shared.session.flatMap { UUID(uuidString: $0.userID) == nil ? nil : $0.userID.lowercased() }
    }

    private func applySession() async {
        guard Self.isOpen else { return }
        if !Purchases.isConfigured {
            // without an App User ID the SDK keeps the one it had last time, anonymous or not
            Purchases.configure(withAPIKey: Self.apiKey)
            updates = Task { for await info in Purchases.shared.customerInfoStream { apply(info) } }
        }
        do {
            if let user = sessionUser {
                if !Purchases.shared.isAnonymous {
                    if Purchases.shared.appUserID != user { apply(try await Purchases.shared.logIn(user).customerInfo) }
                    signedInStore(user)
                } else if hasPurchases(try await Purchases.shared.customerInfo()) {
                    storeUser = nil
                    if !canMerge {
                        canMerge = true
                        mergeOffer = UserDefaults.standard.string(forKey: "pro.keepLocal") != user
                    }
                } else {
                    apply(try await Purchases.shared.logIn(user).customerInfo)
                    signedInStore(user)
                }
                await claim(user)
            } else {
                storeUser = nil
                canMerge = false
                mergeOffer = false
                if !Purchases.shared.isAnonymous { apply(try await Purchases.shared.logOut()) }
                else { apply(try await Purchases.shared.customerInfo()) }
            }
        } catch {
            print("RevenueCat: \(error.localizedDescription)")
        }
    }

    private func signedInStore(_ user: String) {
        storeUser = user
        canMerge = false
        mergeOffer = false
    }

    private func ownsLifetime(_ info: CustomerInfo) -> Bool {
        info.nonSubscriptions.contains { $0.productIdentifier == ProPlan.lingo.productID(.monthly) }
    }

    private func hasPurchases(_ info: CustomerInfo) -> Bool { !info.activeSubscriptions.isEmpty || ownsLifetime(info) }

    private func apply(_ info: CustomerInfo) {
        let gos = info.activeSubscriptions.filter { $0.hasPrefix("gos.pro_") }
        hasLifetime = ownsLifetime(info)
        managesHere = gos.contains { $0.hasSuffix(".lingo") }
        bought = !gos.isEmpty ? .gos : hasLifetime ? .lingo : nil
        localExpires = gos.compactMap { info.expirationDate(forProductIdentifier: $0) }.max()
    }

    /// Moves what this phone bought signed out into the account. The server learns of it through juango_store_claim.
    func merge() async throws {
        mergeOffer = false
        guard let user = sessionUser, Purchases.isConfigured, Purchases.shared.isAnonymous else { return }
        let anonymous = Purchases.shared.appUserID
        var claims = UserDefaults.standard.stringArray(forKey: "pro.claim.\(user)") ?? []
        if !claims.contains(anonymous) { claims.append(anonymous) }
        UserDefaults.standard.set(claims, forKey: "pro.claim.\(user)")
        do {
            apply(try await Purchases.shared.logIn(user).customerInfo)
            // an account RevenueCat already knew isn't aliased by logIn: send the receipt so the purchases move over
            apply(try await Purchases.shared.syncPurchases())
        } catch { throw Failure(message: "合併未完成：\(error.localizedDescription)") }
        UserDefaults.standard.removeObject(forKey: "pro.keepLocal")
        signedInStore(user)
        await claim(user)
        await Cloud.shared.loadSubscription()
    }

    func keepLocal() {
        mergeOffer = false
        if let user = sessionUser { UserDefaults.standard.set(user, forKey: "pro.keepLocal") }
    }

    /// asked again on later launches too: the webhook can arrive after the merge
    private func claim(_ user: String) async {
        for anonymous in UserDefaults.standard.stringArray(forKey: "pro.claim.\(user)") ?? [] {
            _ = try? await Cloud.shared.rpc("juango_store_claim", ["p_anon": anonymous])
        }
    }

    private func ready() async throws {
        await syncStore()
        guard Purchases.isConfigured else { throw NotOpen() }
    }

    func loadProducts() async {
        await syncStore()
        guard Purchases.isConfigured else { return }
        for p in await Purchases.shared.products(ProPlan.productIDs) { products[p.productIdentifier] = p }
    }

    /// the store's localized price; "—" until the store answers, the planned price while it isn't open
    func price(_ plan: ProPlan, _ period: ProPeriod) -> String {
        products[plan.productID(period)]?.localizedPriceString ?? (Self.isOpen ? "—" : plan.plannedPrice(period))
    }

    private func owns(_ id: String, _ info: CustomerInfo) -> Bool {
        id == ProPlan.lingo.productID(.monthly) ? ownsLifetime(info) : info.activeSubscriptions.contains(id)
    }

    /// 這支 Apple 帳號本身是否已有這個商品。登出或換帳號後，RevenueCat 那邊會是空的
    private func appleAccountOwns(_ id: String) async -> Bool {
        for await result in StoreKit.Transaction.currentEntitlements {
            if case .verified(let t) = result, t.productID == id { return true }
        }
        return false
    }

    /// false when the user cancelled
    private func buy(_ id: String) async throws -> Bool {
        // 已經有效的不再開購買畫面（否則 Apple 會跳出「你已訂閱過此內容」，取消後變成錯誤）
        if let info = try? await Purchases.shared.customerInfo(), owns(id, info) {
            throw Failure(message: "您已擁有此方案。如需更換或取消訂閱，請至 iPhone「設定 > Apple 帳號 > 訂閱項目」。")
        }
        guard let product = await Purchases.shared.products([id]).first else { throw NotOpen() }
        do {
            let result = try await Purchases.shared.purchase(product: product)
            if result.userCancelled { return false }
            apply(result.customerInfo)
            return true
        } catch ErrorCode.purchaseCancelledError {
            return false
        } catch ErrorCode.storeProblemError {
            // 在「你已訂閱過此內容」畫面按取消時，Apple 也回這個錯誤：已經有效就當作取消，否則才是真的失敗
            if await appleAccountOwns(id) { return false }
            if let info = try? await Purchases.shared.customerInfo() {
                apply(info)
                if owns(id, info) { return false }
            }
            throw Failure(message: "App Store 暫時無法完成此次購買，請稍後再試。")
        } catch ErrorCode.paymentPendingError {
            throw Failure(message: "付款處理中，完成後將自動開通。")
        } catch {
            throw Failure(message: "購買未完成：\(error.localizedDescription)")
        }
    }

    /// The webhook usually takes seconds up to a minute: asks the server a few times until `done`.
    private func waitServer(_ done: () -> Bool) async -> Bool {
        for _ in 0..<6 {
            await Cloud.shared.loadSubscription()
            if done() { return true }
            try? await Task.sleep(for: .seconds(3))
        }
        return false
    }

    /// nil when they cancelled.
    func purchase(_ plan: ProPlan, _ period: ProPeriod) async throws -> String? {
        try await ready()
        // 兩個 App 的訂閱是分開的，App Store 不會擋重複訂閱：先問帳號有沒有，問不到就不賣
        if Cloud.shared.signedIn {
            await Cloud.shared.loadSubscription()
            guard Cloud.shared.signedIn else { throw Failure(message: "登入已過期，請重新登入後再購買。") }
            if Cloud.shared.isGosPro { throw Failure(message: "此帳號已有 GOs PRO，無須重複購買。") }
            guard let account = Cloud.shared.subscription, !Cloud.shared.subscriptionFailed else { throw Failure(message: "無法確認此帳號的方案，為避免重複付款，請稍後再試。") }
            if plan == .gos, account.plan == "juango", account.renewing == true {
                throw Failure(message: "您已訂閱捲字 Pro。請至捲字升級到 GOs PRO，以免重複付款；升級後零記也能使用。")
            }
        }
        guard try await buy(plan.productID(period)) else { return nil }
        if storeUser == nil { return "購買完成。購買紀錄儲存於此裝置的 Apple 帳號；如需於其他裝置使用，登入後可合併至帳號。" }
        Task { await Cloud.shared.loadSubscription() }
        return "已開通 \(plan.name)。"
    }

    func restore() async throws -> String {
        try await ready()
        do { apply(try await Purchases.shared.restorePurchases()) }
        catch { throw Failure(message: "恢復購買未完成：\(error.localizedDescription)") }
        if plan != nil { return "已恢復購買。" }
        if storeUser == nil { return "查無可恢復的購買項目。若以 Email 購買，請先登入。" }
        return await waitServer { plan != nil } ? "已恢復購買。" : "查無可恢復的購買項目。"
    }

    static let termsURL = URL(string: "https://howweichi.me/terms/")!
    static let privacyURL = URL(string: "https://howweichi.me/privacy/")!
}

// MARK: - 方案頁

struct ProPaywall: View {
    @Environment(\.dismiss) private var dismiss
    @State private var plan = ProPlan.gos
    @State private var period = ProPeriod.yearly
    @State private var busy = false
    @State private var message: String?
    /// what a finished purchase or restore has to say
    @State private var done: String?
    @State private var signingIn = false
    /// 大標題捲走了：導覽列浮出小標題
    @State private var scrolled = false
    private var pro: ProStore { .shared }
    private var held: ProPlan? { pro.plan }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    header
                    if held == .gos {
                        owned
                    } else {
                        OutlinedSegmentedPicker(selection: $period, options: [(.monthly, "月繳"), (.yearly, "年繳")])
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(ProPlan.allCases) { card($0) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    upcoming
                    if !Cloud.shared.signedIn { signInNote }
                    if held != .gos { buyBox }
                    Button("恢復購買") { run { try await pro.restore() } }
                        .buttonStyle(.press).foregroundStyle(Color.themeAccent)
                        .font(.app(.subheadline, .semibold)).disabled(busy)
                    legal
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 20)
                .padding(.top, 4)
            }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 90 } action: { _, v in
                withAnimation(.easeInOut(duration: 0.2)) { scrolled = v }
            }
            .themedBackground()
            // 導覽列上要有標題，系統才會畫跟設定頁一樣的頂部模糊
            .navigationTitle("零記 Pro")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("零記 Pro").font(.app(.headline, .semibold)).opacity(scrolled ? 1 : 0)
                        .accessibilityHidden(!scrolled)
                }
            }
            .ownLeadingButton(icon: "xmark", label: "關閉") { dismiss() }
            .appAlert("無法完成", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("好") {}
            } message: { Text(message ?? "") }
            .appAlert(done ?? "", isPresented: Binding(get: { done != nil }, set: { if !$0 { done = nil } })) {
                Button("好") {}
            }
            .sheet(isPresented: $signingIn) { NavigationStack { CloudAccountView() } }
            .task { await Cloud.shared.loadSubscription() }
            .task { await pro.loadProducts() }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            LIcon("sparkles").font(.app(size: 40, .bold)).foregroundStyle(Color.themeAccent)
            Text(held == .gos ? "零記 Pro" : held == .lingo ? "升級到 GOs PRO" : "解鎖零記 Pro").font(.app(.title, .bold))
            Text("現有功能永久免費，零記 Pro 是之後推出的進階功能。")
                .font(.app(.subheadline)).foregroundStyle(.textSecondary).multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    private var owned: some View {
        VStack(spacing: 6) {
            Text("您已擁有 GOs PRO").font(.app(.headline))
            Text("可使用零記 Pro、捲字 Pro 與 GOs PRO 合作服務的完整功能。")
                .font(.app(.subheadline)).foregroundStyle(.textSecondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity).padding(18)
        .outlinedHardShadow()
    }

    private func card(_ p: ProPlan) -> some View {
        let selected = plan == p
        let current = held == p
        return Button { if !current { plan = p } } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(p.name).font(.app(.headline))
                    Spacer(minLength: 4)
                    if p == .gos {
                        Text("推薦").font(.app(.caption2, .bold)).foregroundStyle(Color.onAccent)
                            .padding(.horizontal, 7).padding(.vertical, 3).background(Capsule().fill(Color.themeAccent))
                    }
                }
                Text(p.blurb).font(.app(.caption)).foregroundStyle(.textSecondary)
                    .multilineTextAlignment(.leading).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Text(pro.price(p, period)).font(.app(size: 26, .bold)).lineLimit(1).minimumScaleFactor(0.6)
                Text(p == .lingo ? "買斷" : "每\(period.unit)").font(.app(.caption)).foregroundStyle(.textSecondary)
                if current { Text("目前方案").font(.app(.caption, .bold)).foregroundStyle(Color.themeAccent) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(14)
            .outlinedHardShadow(border: selected ? Color.themeAccent : nil, lineWidth: selected ? 2.5 : 1.5)
            .opacity(current ? 0.6 : 1)
        }
        .buttonStyle(.pressCard)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var upcoming: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("即將推出").font(.app(.footnote, .semibold)).foregroundStyle(.textSecondary)
            HStack(alignment: .center, spacing: 12) {
                LIcon("arrow.triangle.2.circlepath").font(.app(.body, .semibold)).foregroundStyle(Color.themeAccent).frame(width: 24)
                VStack(alignment: .leading, spacing: 2) {
                    Text("雲端同步").font(.app(.subheadline, .semibold)).lineLimit(1)
                    Text("兩台裝置共用同一本帳").font(.app(.caption)).foregroundStyle(.textSecondary)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(18)
        .outlinedHardShadow()
    }

    private var signInNote: some View {
        VStack(spacing: 8) {
            Text("未登入亦可購買").font(.app(.subheadline, .semibold))
            Text("紀錄儲存於此裝置的 Apple 帳號，登入後可合併至帳號。已在捲字訂閱 GOs PRO 者請先登入，以免重複付款。")
                .font(.app(.caption)).foregroundStyle(.textSecondary).multilineTextAlignment(.center)
            Button("登入 Email") { signingIn = true }
                .buttonStyle(CompactPillButtonStyle())
        }
        .frame(maxWidth: .infinity).padding(16)
        .outlinedHardShadow()
    }

    private func run(_ f: @escaping () async throws -> String?) {
        busy = true
        Task {
            do { done = try await f() } catch { message = error.localizedDescription }
            busy = false
        }
    }

    private var buyBox: some View {
        VStack(spacing: 8) {
            Button(plan == .gos ? "訂閱 GOs PRO" : "購買零記 Pro") { run { try await pro.purchase(plan, period) } }
                .buttonStyle(PillButtonStyle(fill: .themeAccent, foreground: .onAccent, glass: true))
                .disabled(busy)
            Text(plan == .lingo ? "\(pro.price(plan, period))，一次付清。"
                 : Cloud.shared.subscription?.plan == "juango"
                 ? "您已有捲字 Pro，GOs PRO 已包含捲字 Pro。訂閱中請改至捲字升級，剩餘費用由 App Store 按比例退還。"
                 : "\(pro.price(plan, period)) / \(period.unit)，自動續訂。")
                .font(.app(.footnote)).foregroundStyle(.textSecondary).multilineTextAlignment(.center)
        }
    }

    private var legal: some View {
        VStack(spacing: 8) {
            Text("GOs PRO 會自動續訂：目前期間結束前 24 小時內自動扣款續訂，可隨時在 iPhone 的「設定 › Apple 帳號 › 訂閱項目」取消。零記 Pro 為買斷，不會自動扣款。")
            HStack(spacing: 16) {
                Link("服務條款", destination: ProStore.termsURL)
                Link("隱私權政策", destination: ProStore.privacyURL)
            }
            .buttonStyle(.press).foregroundStyle(Color.themeAccent)
            .font(.app(.footnote, .semibold))
        }
        .font(.app(.caption)).foregroundStyle(.textSecondary).multilineTextAlignment(.center)
    }
}

// MARK: - 設定 › 零記 Pro

struct ProSettingsView: View {
    @State private var paywall = false
    @State private var managing = false
    private var pro: ProStore { .shared }
    private var cloud: Cloud { .shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SectionBox {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(pro.planName).font(.app(.title2, .bold))
                        Text(status).font(.app(.subheadline)).foregroundStyle(.textSecondary)
                    }
                    .padding(.vertical, 8)
                }
                if !items.isEmpty {
                    SectionBox(header: "購買項目", footer: "包含同一帳號在捲字的購買項目。捲字 Pro 僅適用於捲字。") {
                        VStack(spacing: 0) {
                            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                                if i > 0 { Divider() }
                                LabeledContent(item.name, value: item.note).sectionRow()
                            }
                        }
                    }
                }
                SectionBox(footer: cloud.signedIn ? "現有功能永久免費。" : "已有 GOs PRO 者，登入後即可使用。") {
                    VStack(spacing: 0) {
                        SettingsButton(pro.plan == .lingo ? "升級到 GOs PRO" : "查看 Pro 方案") { paywall = true }
                        if !cloud.signedIn {
                            Divider()
                            SettingsTextLink("登入帳號") { CloudAccountView() }
                        }
                        if pro.managesHere {
                            Divider()
                            SettingsButton("管理訂閱") { managing = true }
                        }
                        if pro.canMerge {
                            Divider()
                            SettingsButton("將此裝置的購買合併至帳號") { pro.mergeOffer = true }
                        }
                    }
                }
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28).hingeCentered()
        }
        .themedBackground(title: "零記 Pro")
        .navigationTitle("零記 Pro")
        .task { await cloud.loadSubscription() }
        .sheet(isPresented: $paywall) { ProPaywall() }
        .manageSubscriptionsSheet(isPresented: $managing)
        .proMergePrompt()
    }

    private var status: String { pro.plan?.blurb ?? "現有功能永久免費" }

    /// 帳號在兩個 App 買過、現在有效的項目
    private var items: [(name: String, note: String)] {
        var out: [(String, String)] = []
        let sub = cloud.subscription
        if let name = sub?.planName {
            let date = sub?.expires.map { "\($0.formatted(.dateTime.year().month().day().locale(.zh))) \(sub?.renewing == true ? "續訂" : "到期")" }
            out.append((name, date ?? "使用中"))
        }
        if pro.plan == .gos, !cloud.isGosPro {   // 伺服器的紀錄還沒到
            out.append((ProPlan.gos.name, pro.localExpires.map { "\($0.formatted(.dateTime.year().month().day().locale(.zh)))" } ?? "使用中"))
        }
        if pro.hasLifetime { out.append((ProPlan.lingo.name, "買斷")) }
        if sub?.supporter == true { out.append(("火星贊助者", "已贊助")) }
        return out
    }
}

// MARK: - Merging signed-out purchases

private struct ProMergePrompt: ViewModifier {
    @State private var failed: String?

    func body(content: Content) -> some View {
        content
            .appAlert("將購買合併至帳號？", isPresented: Binding(get: { ProStore.shared.mergeOffer }, set: { ProStore.shared.mergeOffer = $0 })) {
                Button("合併") { Task { do { try await ProStore.shared.merge() } catch { failed = error.localizedDescription } } }
                Button("暫不", role: .cancel) { ProStore.shared.keepLocal() }
            } message: {
                Text("此裝置有登入前的購買紀錄。合併至 \(Cloud.shared.session?.email ?? "這個帳號") 後，更換手機仍可使用。")
            }
            .appAlert("無法完成", isPresented: Binding(get: { failed != nil }, set: { if !$0 { failed = nil } })) {
                Button("好") {}
            } message: { Text(failed ?? "") }
    }
}

extension View {
    /// asks whether to move purchases made signed out into the account that just signed in
    func proMergePrompt() -> some View { modifier(ProMergePrompt()) }
}
