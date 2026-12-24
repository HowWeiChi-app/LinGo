import SwiftUI

// MARK: - 方案
//
// 現在能用的功能全部免費，這裡沒有鎖任何東西。
// 商店還沒開通：只顯示方案，購買和恢復購買會提示尚未開通。

/// GOs PRO 解鎖 HowWeiChi 的所有 App（包含之後推出的）；零記 Pro 是只有零記的買斷。
enum ProOffer: CaseIterable, Identifiable {
    case gos, lifetime
    var id: Self { self }

    var name: String { self == .gos ? "GOs PRO" : "零記 Pro 買斷" }
    var blurb: String {
        self == .gos ? "HowWeiChi 的 App 都能用，包含之後推出的" : "只有零記，一次付清"
    }

    func price(_ period: ProPeriod) -> String {
        switch self {
        case .gos:      period == .monthly ? "NT$80／月" : "NT$800／年"
        case .lifetime: "NT$60"
        }
    }

    /// 商店的商品 ID（GOs PRO 和捲字用同一組）
    func productID(_ period: ProPeriod) -> String {
        self == .gos ? "gos_pro_\(period.rawValue)" : "lingo_pro_lifetime"
    }
}

enum ProPeriod: String, CaseIterable, Identifiable {
    case monthly, yearly
    var id: String { rawValue }
    var name: String { self == .monthly ? "月繳" : "年繳" }
}

// MARK: - 設定 › 零記 Pro

struct ProSettingsView: View {
    @State private var showPaywall = false

    private var cloud: Cloud { .shared }

    private var status: String {
        guard cloud.isGosPro, let subscription = cloud.subscription else {
            return "現在能用的功能都免費"
        }
        guard let expires = subscription.expires else { return "HowWeiChi 的 App 都能用" }
        let date = expires.formatted(.dateTime.year().month().day().locale(.zh))
        return "\(date) \(subscription.renewing == true ? "續訂" : "到期")"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SectionBox {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(cloud.planName).font(.app(.title2, .bold))
                        Text(status).font(.app(.subheadline)).foregroundStyle(.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 8)
                }
                SectionBox(footer: cloud.signedIn ? nil : "已經有 GOs PRO 的話，登入就會顯示。") {
                    VStack(spacing: 0) {
                        SettingsButton("查看 Pro 方案") { showPaywall = true }
                        if !cloud.signedIn {
                            Divider()
                            SettingsTextLink("登入帳號") { CloudAccountView() }
                        }
                    }
                }
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28).hingeCentered()
        }
        .themedBackground(title: "零記 Pro")
        .navigationTitle("零記 Pro")
        .task { await cloud.loadSubscription() }
        .sheet(isPresented: $showPaywall) { ProPaywall() }
    }
}

// MARK: - 方案頁

struct ProPaywall: View {
    @Environment(\.dismiss) private var dismiss

    @State private var offer = ProOffer.gos
    @State private var period = ProPeriod.yearly
    @State private var showNotOpen = false
    /// 大標題捲走了：導覽列浮出小標題
    @State private var scrolled = false

    private var cloud: Cloud { .shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    header
                    if cloud.isGosPro {
                        owned
                    } else {
                        OutlinedSegmentedPicker(selection: $period, options: ProPeriod.allCases.map { ($0, $0.name) })
                        HStack(alignment: .top, spacing: 12) {
                            ForEach(ProOffer.allCases) { offerCard($0) }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    upcoming
                    if !cloud.isGosPro { buyBox }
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
            .appAlert("商店還沒開通", isPresented: $showNotOpen) {
                Button("好") {}
            } message: {
                Text("App 上架後就能購買。")
            }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            LIcon("sparkles").font(.app(size: 40, .bold)).foregroundStyle(Color.themeAccent)
            Text("零記 Pro").font(.app(.title, .bold))
            Text("現在能用的功能都免費。Pro 是之後推出的進階功能。")
                .font(.app(.subheadline)).foregroundStyle(.textSecondary).multilineTextAlignment(.center)
        }
        .padding(.top, 8)
    }

    private var owned: some View {
        VStack(spacing: 6) {
            Text("你已經有 GOs PRO").font(.app(.headline))
            Text("零記之後的 Pro 功能都能使用。").font(.app(.subheadline)).foregroundStyle(.textSecondary)
        }
        .frame(maxWidth: .infinity).padding(18)
        .outlinedHardShadow()
    }

    private func offerCard(_ item: ProOffer) -> some View {
        let selected = offer == item
        return Button { offer = item } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(item.name).font(.app(.headline))
                Text(item.blurb).font(.app(.caption)).foregroundStyle(.textSecondary)
                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 6)
                Text(item.price(period)).font(.app(size: 26, .bold)).lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(14)
            .outlinedHardShadow(border: selected ? Color.themeAccent : nil, lineWidth: selected ? 2.5 : 1.5)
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

    private var buyBox: some View {
        VStack(spacing: 14) {
            Button(offer == .gos ? "訂閱 GOs PRO" : "購買零記 Pro") { showNotOpen = true }
                .buttonStyle(PillButtonStyle(fill: .themeAccent, foreground: .onAccent, glass: true))
            Button("恢復購買") { showNotOpen = true }
                .buttonStyle(.press).foregroundStyle(Color.themeAccent)
                .font(.app(.subheadline, .semibold))
        }
    }

    private var legal: some View {
        VStack(spacing: 8) {
            Text("GOs PRO 會自動續訂，到期前可在 App Store 的訂閱管理取消。零記 Pro 買斷只付一次。")
            HStack(spacing: 16) {
                Link("服務條款", destination: URL(string: "https://howweichi-app.github.io/terms/")!)
                Link("隱私權政策", destination: URL(string: "https://howweichi-app.github.io/privacy/")!)
            }
            .buttonStyle(.press).foregroundStyle(Color.themeAccent)
            .font(.app(.footnote, .semibold))
        }
        .font(.app(.caption)).foregroundStyle(.textSecondary).multilineTextAlignment(.center)
    }
}
