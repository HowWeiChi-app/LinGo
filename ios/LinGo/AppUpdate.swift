import SwiftUI
import UIKit

// MARK: - 側載版的 App 內更新（比照捲字）

/// GitHub 上的 `release/latest.json`（由 `tools/發版.sh` 重寫）記著最新版本，`build` 比較大就是有更新。
/// App 不能覆蓋自己，安裝交給 SideInstaller（`sideinstaller://install`），打不開時改開它的網頁。
/// 重裝一次最新版也就是刷新免費 Apple 帳號 7 天到期的簽名。
/// 這裡只讀版本資訊，不會送出任何帳本資料。
enum AppUpdate {
    static let manifest = URL(string: "https://raw.githubusercontent.com/HowWeiChi-app/LinGo/main/release/latest.json")!

    /// 欄位名稱不能改：已經裝在手機上的版本靠它讀更新資訊。
    struct Latest: Decodable {
        let version: String
        let build: Int
        let notes: String
        let ipa: URL
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
    }

    static var currentBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    }

    /// 讀不到、格式不對或下載網址不是 https 時回傳 nil
    static func latest() async -> Latest? {
        var request = URLRequest(url: manifest, timeoutInterval: 10)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let latest = try? JSONDecoder().decode(Latest.self, from: data),
              latest.ipa.scheme == "https"
        else { return nil }
        return latest
    }

    /// 簽名到期時間（讀 embedded.mobileprovision）；模擬器或沒有描述檔的版本是 nil
    static let signatureExpiry: Date? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url),
              let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                  from: data[start.lowerBound..<end.upperBound], format: nil) as? [String: Any]
        else { return nil }
        return plist["ExpirationDate"] as? Date
    }()

    static var daysLeft: Int? {
        signatureExpiry.map { Calendar.current.dateComponents([.day], from: .now, to: $0).day ?? 0 }
    }

    /// 把 IPA 交給 SideInstaller，沒裝的話改開它的網頁（網頁會顯示安裝檔從哪裡下載）
    static func install(_ ipa: URL) {
        let query = ipa.absoluteString.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        let links = ["sideinstaller://install?url=\(query)", "https://sideinstaller.net/open.html?url=\(query)"]
            .compactMap(URL.init(string:))
        Task {
            for link in links where await UIApplication.shared.open(link) { return }
        }
    }

    /// 重裝最新版（順便刷新簽名）；讀不到版本資訊時重裝目前這一版
    static func installLatest() async {
        let version = currentVersion
        let fallback = URL(string: "https://github.com/HowWeiChi-app/LinGo/releases/download/v\(version)/LinGo-\(version).ipa")!
        install(await latest()?.ipa ?? fallback)
    }
}

// MARK: - 啟動提醒

/// 打開 App 時：有新版就詢問是否更新，否則簽名剩 2 天以內時提醒刷新。
struct UpdateReminders: ViewModifier {
    @State private var update: AppUpdate.Latest?
    @State private var expiring = false
    /// 每次啟動只檢查一次
    @State private var checked = false

    func body(content: Content) -> some View {
        content
            .task {
                guard !checked else { return }
                checked = true
                if let latest = await AppUpdate.latest(), latest.build > AppUpdate.currentBuild {
                    update = latest
                    return
                }
                if let days = AppUpdate.daysLeft, days <= 2 { expiring = true }
            }
            .alert("有新版本",
                   isPresented: Binding(get: { update != nil }, set: { if !$0 { update = nil } }),
                   presenting: update) { latest in
                Button("更新") { AppUpdate.install(latest.ipa) }
                Button("稍後", role: .cancel) {}
            } message: { latest in
                Text("零記 \(latest.version)（\(latest.build)）\n\n"
                     + (latest.notes.isEmpty ? "" : latest.notes + "\n\n")
                     + "會交給 SideInstaller 安裝。用同一個 Apple 帳號覆蓋安裝，記帳紀錄會留著；建議先匯出備份。")
            }
            .alert("簽名快到期了", isPresented: $expiring) {
                Button("刷新簽名") { Task { await AppUpdate.installLatest() } }
                Button("稍後", role: .cancel) {}
            } message: {
                Text(expiryText + "。到期後 App 會打不開，刷新簽名就是用同一個 Apple 帳號重新安裝一次。")
            }
    }

    private var expiryText: String {
        guard let days = AppUpdate.daysLeft else { return "" }
        return days <= 0 ? "簽名今天到期" : "簽名還剩 \(days) 天"
    }
}

// MARK: - 設定頁區塊

/// 簽名到期日，以及更新／刷新簽名按鈕
struct UpdateSection: View {
    @State private var latest: AppUpdate.Latest?

    var body: some View {
        Section {
            if let expiry = AppUpdate.signatureExpiry {
                HStack {
                    Text("簽名到期")
                        .foregroundStyle(Color.appTextBody)
                    Spacer()
                    Text("\(expiry.formatted(date: .abbreviated, time: .omitted))（還剩 \(max(AppUpdate.daysLeft ?? 0, 0)) 天）")
                        .foregroundStyle(Color.appTextBody.opacity(0.7))
                }
            }

            Button {
                Task { await AppUpdate.installLatest() }
            } label: {
                Label(buttonTitle, systemImage: "arrow.down.app")
                    .foregroundStyle(Color.appTextStrikingF)
            }
        } header: {
            Text("更新")
        } footer: {
            Text("會交給 SideInstaller 重新安裝最新版，順便刷新簽名。")
                .appFont(.footnote)
        }
        .listRowBackground(Color.appCard)
        .task { latest = await AppUpdate.latest() }
    }

    private var buttonTitle: String {
        if let latest, latest.build > AppUpdate.currentBuild {
            return "更新到 \(latest.version)（\(latest.build)）"
        }
        return "刷新簽名"
    }
}
