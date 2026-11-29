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
        let date = expires.formatted(.dateTime.year().month().day().locale(Locale(identifier: "zh_Hant_TW")))
        return "\(date) \(subscription.renewing == true ? "續訂" : "到期")"
    }

    var body: some View {
        Form {
            Group {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(cloud.planName)
                            .appFont(.title2, weight: .bold)
                            .foregroundStyle(Color.appTextTitle)
                        Text(status)
                            .appFont(.subheadline)
                            .foregroundStyle(Color.appTextBody.opacity(0.7))
                    }
                    .padding(.vertical, 6)
                }

                Section {
                    Button("查看 Pro 方案") { showPaywall = true }
                        .foregroundStyle(Color.appTextStriking)

                    if !cloud.signedIn {
                        NavigationLink {
                            CloudAccountView()
                        } label: {
                            Text("登入帳號")
                                .foregroundStyle(Color.appTextBody)
                        }
                    }
                } footer: {
                    if !cloud.signedIn {
                        Text("已經有 GOs PRO 的話，登入就會顯示。")
                            .appFont(.footnote)
                    }
                }
            }
            .listRowBackground(Color.appCard)
        }
        .themedForm()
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

    private var cloud: Cloud { .shared }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    header
                    upcoming
                    if cloud.isGosPro {
                        owned
                    } else {
                        purchase
                    }
                    legal
                }
                .padding(20)
            }
            .background(Color.appBackground.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("關閉") { dismiss() }
                        .tint(Color.appTextStriking)
                }
            }
            .alert("商店還沒開通", isPresented: $showNotOpen) {
                Button("好") {}
            } message: {
                Text("App 上架後就能購買。")
            }
        }
    }

    private var header: some View {
        VStack(spacing: 8) {
            Image(systemName: "sparkles")
                .appFont(size: 40, weight: .bold)
                .foregroundStyle(Color.appTextStriking)
            Text("零記 Pro")
                .appFont(.title, weight: .bold)
                .foregroundStyle(Color.appTextTitle)
            Text("現在能用的功能都免費。Pro 是之後推出的進階功能。")
                .appFont(.subheadline)
                .foregroundStyle(Color.appTextBody.opacity(0.7))
                .multilineTextAlignment(.center)
        }
    }

    private var upcoming: some View {
        card {
            VStack(alignment: .leading, spacing: 12) {
                Text("即將推出")
                    .appFont(.footnote, weight: .bold)
                    .foregroundStyle(Color.appTextBody.opacity(0.7))
                SettingsRow("arrow.triangle.2.circlepath", "雲端同步", "兩台裝置共用同一本帳")
            }
        }
    }

    private var owned: some View {
        card {
            VStack(spacing: 6) {
                Text("你已經有 GOs PRO")
                    .appFont(.headline)
                    .foregroundStyle(Color.appTextTitle)
                Text("零記之後的 Pro 功能都能使用。")
                    .appFont(.subheadline)
                    .foregroundStyle(Color.appTextBody.opacity(0.7))
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var purchase: some View {
        VStack(spacing: 12) {
            Picker("GOs PRO 付款週期", selection: $period) {
                ForEach(ProPeriod.allCases) { Text($0.name).tag($0) }
            }
            .pickerStyle(.segmented)

            ForEach(ProOffer.allCases) { offerCard($0) }

            Button {
                showNotOpen = true
            } label: {
                Text(offer == .gos ? "訂閱 GOs PRO" : "購買零記 Pro")
                    .appFont(.headline)
                    .foregroundStyle(Color.appOnStriking)
                    .frame(maxWidth: .infinity)
                    .frame(height: 50)
                    .background(Capsule().fill(Color.appTextStriking))
            }
            .buttonStyle(.plain)

            Button("恢復購買") { showNotOpen = true }
                .appFont(.subheadline)
                .tint(Color.appTextStriking)
        }
    }

    private func offerCard(_ item: ProOffer) -> some View {
        let selected = offer == item
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)

        return Button {
            offer = item
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .appFont(.title3)
                    .foregroundStyle(Color.appTextStriking)
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .appFont(.headline)
                        .foregroundStyle(Color.appTextTitle)
                    Text(item.blurb)
                        .appFont(.footnote)
                        .foregroundStyle(Color.appTextBody.opacity(0.7))
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 8)
                Text(item.price(period))
                    .appFont(.subheadline, weight: .bold)
                    .foregroundStyle(Color.appTextTitle)
                    .fixedSize()
            }
            .padding(16)
            .background(shape.fill(Color.appCard))
            .overlay(shape.strokeBorder(selected ? Color.appTextStriking : Color.appCardBorder,
                                        lineWidth: selected ? 2 : 1))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var legal: some View {
        VStack(spacing: 8) {
            Text("GOs PRO 會自動續訂，到期前可在 App Store 的訂閱管理取消。零記 Pro 買斷只付一次。")
                .appFont(.caption)
                .foregroundStyle(Color.appTextBody.opacity(0.6))
                .multilineTextAlignment(.center)
            HStack(spacing: 16) {
                Link("使用條款", destination: URL(string: "https://howweichi-app.github.io/terms/")!)
                Link("隱私權政策", destination: URL(string: "https://howweichi-app.github.io/privacy/")!)
            }
            .appFont(.caption)
            .tint(Color.appTextStriking)
        }
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        return content()
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(shape.fill(Color.appCard))
            .overlay(shape.strokeBorder(Color.appCardBorder, lineWidth: 1))
    }
}
