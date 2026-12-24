import Foundation
import Security
import UIKit

// MARK: - 帳號（和捲字 JuanGo 共用）
//
// 只做 Email 驗證碼登入和讀取方案，帳本不會上傳。
// 帳號和捲字是同一個，但兩個 App 各自登入：refresh token 只能用一次，共用同一份會互相登出。
// 方案只用 my_subscription() 讀；my_account() 會順便建立捲字的對戰資料，零記不能呼叫。

/// 捲字的 Supabase 專案。publishable key 本來就是放在 App 裡的公開金鑰，
/// 能讀寫什麼由伺服器端的權限規則限制。
nonisolated enum CloudConfig {
    static let url = URL(string: "https://zqvxfundqjegjveifqus.supabase.co")!
    static let key = "sb_publishable_gUOXTGlBLJQPrfEE1edEag_NAo5mI68"
}

@Observable final class Cloud {
    static let shared = Cloud()

    struct Session: Codable {
        var accessToken: String
        var refreshToken: String
        var expiresAt: Date
        var userID: String
        var email: String
    }

    struct Failure: LocalizedError {
        let message: String
        /// 伺服器有回應時的 HTTP 狀態碼；沒收到回應是 nil
        var status: Int? = nil
        var errorDescription: String? { message }
    }

    /// 伺服器 `my_subscription()` 的回應
    struct Subscription: Decodable {
        var plan: String?
        var expires_at: String?
        var renewing: Bool?
        /// 在捲字贊助過（火星贊助者）
        var supporter: Bool?

        /// 只有 GOs PRO 包含零記；捲字 Pro 只解鎖捲字
        var isGosPro: Bool { plan == "gos" && (expires ?? .distantFuture) > .now }

        /// 帳號的方案，不管是在哪個 App 買的
        var planName: String? {
            guard (expires ?? .distantFuture) > .now else { return nil }
            return switch plan { case "gos": "GOs PRO"; case "juango": "捲字 Pro"; default: nil }
        }

        var expires: Date? {
            guard let expires_at else { return nil }
            let f = ISO8601DateFormatter()
            f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return f.date(from: expires_at) ?? ISO8601DateFormatter().date(from: expires_at)
        }
    }

    private(set) var session: Session?
    /// 還沒讀到時是 nil
    private(set) var subscription: Subscription?
    /// 最近一次讀方案失敗
    private(set) var subscriptionFailed = false

    var signedIn: Bool { session != nil }
    var isGosPro: Bool { subscription?.isGosPro == true }

    /// 帳號頁顯示的方案
    var planName: String {
        guard let subscription else { return subscriptionFailed ? "無法確認方案" : "確認方案中…" }
        return subscription.planName ?? "免費版"
    }

    /// 開 App 時該有登入資料卻沒讀到（`recoverSession`）
    @ObservationIgnored private var unread = false
    private static let signedInKey = "cloudSignedIn"
    @ObservationIgnored private var refreshing: Task<String, Error>?

    #if DEBUG
    /// `-demoAccount YES`（只有 Debug 版）：看起來像登入了示範帳號，不會連伺服器。
    /// `LINGO_DEMOPLAN=gos|juango` 指定帳號的方案，其他是免費版。
    private static let demoAccount = UserDefaults.standard.bool(forKey: "demoAccount")
    #endif

    private init() {
        #if DEBUG
        if Self.demoAccount {
            session = Session(accessToken: "demo", refreshToken: "demo", expiresAt: .distantFuture,
                              userID: "demo", email: "demo@howweichi.me")
            let plan = ProcessInfo.processInfo.environment["LINGO_DEMOPLAN"].flatMap { ["gos", "juango"].contains($0) ? $0 : nil }
            subscription = Subscription(plan: plan, expires_at: plan == nil ? nil : "2099-12-31T00:00:00Z", renewing: plan != nil, supporter: plan != nil)
            return
        }
        #endif
        let (saved, status) = CloudKeychain.lookup()
        session = saved.flatMap { try? JSONDecoder().decode(Session.self, from: $0) }
        // 登入過（自己登出會清掉）卻讀不到，或鑰匙圈回報別的錯誤：先不當成沒登入，recoverSession 再讀
        unread = session == nil && (status != errSecItemNotFound || UserDefaults.standard.bool(forKey: Self.signedInKey))
    }

    /// 開 App 時沒讀到登入資料：再讀幾次。更新剛換上去的那一刻，鑰匙圈可能暫時讀不到。
    func recoverSession() async {
        for wait in [0, 500, 1000, 2000, 4000] {
            if wait > 0 { try? await Task.sleep(for: .milliseconds(wait)) }
            guard unread, session == nil else { return }   // 這段時間自己登入或登出了
            if let d = CloudKeychain.lookup().data, let s = try? JSONDecoder().decode(Session.self, from: d) {
                store(s)
                return
            }
        }
        unread = false
    }

    // MARK: 登入

    /// The App Store reviewers' account, shared with 捲字: no mail is sent, and the six digits they type are the password
    /// set for it in Supabase (never stored in the app). An ordinary account.
    static let reviewEmail = "appreview@howweichi.me"

    /// 寄 6 位數驗證碼；沒註冊過的 Email 會建立新帳號
    func sendCode(to email: String) async throws {
        let address = Self.normalized(email)
        if address == Self.reviewEmail { return }
        do {
            _ = try await send(endpoint("auth/v1/otp"), json: ["email": address, "create_user": true], auth: false)
        } catch let f as Failure where (f.status ?? 0) >= 500 {
            // 伺服器寄不出信，原文是英文（Error sending confirmation email）
            throw Failure(message: "驗證碼暫時無法寄出，請過幾分鐘再試", status: f.status)
        }
    }

    func verify(email: String, code: String) async throws {
        let address = Self.normalized(email), digits = code.filter(\.isNumber)
        let review = address == Self.reviewEmail
        let body = review ? ["email": address, "password": digits] : ["type": "email", "email": address, "token": digits]
        var url = endpoint(review ? "auth/v1/token" : "auth/v1/verify")
        if review { url.append(queryItems: [URLQueryItem(name: "grant_type", value: "password")]) }
        let data: Data
        do {
            data = try await send(url, json: body, auth: false)
        } catch let f as Failure where [400, 401, 403].contains(f.status) {
            throw Failure(message: "驗證碼錯誤或已過期，請重新寄送", status: f.status)
        }
        guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = o["access_token"] as? String,
              let refresh = o["refresh_token"] as? String,
              let claims = Self.claims(access),
              let userID = claims["sub"] as? String
        else { throw Failure(message: "登入失敗，請再試一次") }

        subscription = nil
        store(Session(accessToken: access,
                      refreshToken: refresh,
                      expiresAt: .now.addingTimeInterval((o["expires_in"] as? Double ?? 3600) - 60),
                      userID: userID,
                      email: claims["email"] as? String ?? Self.normalized(email)))
        await loadSubscription()
    }

    /// 只結束這台裝置上零記的登入，捲字那邊維持登入
    func signOut() {
        if let token = session?.accessToken {
            var parts = URLComponents(url: endpoint("auth/v1/logout"), resolvingAgainstBaseURL: false)!
            parts.queryItems = [URLQueryItem(name: "scope", value: "local")]
            var request = URLRequest(url: parts.url!)
            request.httpMethod = "POST"
            request.setValue(CloudConfig.key, forHTTPHeaderField: "apikey")
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            Task { _ = try? await URLSession.shared.data(for: request) }
        }
        store(nil)
    }

    // MARK: 方案

    func loadSubscription() async {
        guard let userID = session?.userID else { return }
        #if DEBUG
        if Self.demoAccount { return }
        #endif
        subscriptionFailed = false
        do {
            let data = try await rpc("my_subscription")
            let result = try JSONDecoder().decode(Subscription.self, from: data)
            if session?.userID == userID { subscription = result }
        } catch {
            if session?.userID == userID { subscriptionFailed = true }
        }
    }

    /// 呼叫伺服器函式
    func rpc(_ name: String, _ args: [String: Any] = [:]) async throws -> Data {
        try await send(endpoint("rest/v1/rpc/\(name)"), json: args)
    }

    // MARK: 登入狀態

    private func store(_ new: Session?) {
        unread = false
        let switched = new?.userID != session?.userID
        session = new
        UserDefaults.standard.set(new != nil, forKey: Self.signedInKey)
        if switched { Task { await ProStore.shared.syncStore() } }   // 購買紀錄跟著帳號走
        if let new, let data = try? JSONEncoder().encode(new) {
            CloudKeychain.write(data)
        } else {
            CloudKeychain.delete()
            subscription = nil
            subscriptionFailed = false
        }
    }

    private func accessToken() async throws -> String {
        guard let current = session else { throw Failure(message: "請先登入") }
        if current.expiresAt > .now { return current.accessToken }
        // refresh token 只能用一次，同時到的請求共用同一次更新
        if let refreshing { return try await refreshing.value }
        let task = Task { try await refresh(current) }
        refreshing = task
        defer { refreshing = nil }
        return try await task.value
    }

    private func refresh(_ old: Session) async throws -> String {
        // 伺服器一收到就換掉 token，所以離開畫面也要把回應收完
        let background = UIApplication.shared.beginBackgroundTask(withName: "LinGo.refresh", expirationHandler: nil)
        defer { if background != .invalid { UIApplication.shared.endBackgroundTask(background) } }

        var parts = URLComponents(url: endpoint("auth/v1/token"), resolvingAgainstBaseURL: false)!
        parts.queryItems = [URLQueryItem(name: "grant_type", value: "refresh_token")]
        let url = parts.url!
        let body = ["refresh_token": old.refreshToken]
        do {
            let data: Data
            do { data = try await send(url, json: body, auth: false) }
            catch let f as Failure where f.status == nil {
                // 沒收到回應：伺服器幾秒內還接受舊 token，馬上再問一次
                data = try await send(url, json: body, auth: false)
            }
            guard let o = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let access = o["access_token"] as? String,
                  let refresh = o["refresh_token"] as? String
            else { throw Failure(message: "登入資料更新失敗") }
            var updated = old
            updated.accessToken = access
            updated.refreshToken = refresh
            updated.expiresAt = .now.addingTimeInterval((o["expires_in"] as? Double ?? 3600) - 60)
            if session?.refreshToken == old.refreshToken { store(updated) }
            return access
        } catch let f as Failure where f.status == 400 || f.status == 401 {
            // 只有伺服器明確拒絕才登出；網路不通時保留登入
            if session?.refreshToken == old.refreshToken { store(nil) }
            throw Failure(message: "登入已過期，請重新登入")
        }
    }

    // MARK: HTTP

    private func endpoint(_ path: String) -> URL { CloudConfig.url.appendingPathComponent(path) }

    private func send(_ url: URL, json: [String: Any], auth: Bool = true) async throws -> Data {
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue(CloudConfig.key, forHTTPHeaderField: "apikey")
        request.setValue("Bearer \(auth ? try await accessToken() : CloudConfig.key)",
                         forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: json)

        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request) }
        catch { throw Failure(message: "連不上伺服器，請檢查網路") }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            if status == 429 { throw Failure(message: "太頻繁了，請稍後再試", status: status) }
            let o = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let message = (o?["msg"] ?? o?["message"] ?? o?["error_description"] ?? o?["error"]) as? String
            throw Failure(message: "\(message ?? "伺服器錯誤")（\(status)）", status: status)
        }
        return data
    }

    private static func normalized(_ email: String) -> String {
        email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// 讀 access token 裡的使用者 ID 和 Email
    private static func claims(_ jwt: String) -> [String: Any]? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var payload = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while payload.count % 4 != 0 { payload += "=" }
        guard let data = Data(base64Encoded: payload) else { return nil }
        return try? JSONSerialization.jsonObject(with: data) as? [String: Any]
    }
}

/// 登入狀態存在 Keychain，不會跟著備份搬到別台裝置
nonisolated private enum CloudKeychain {
    private static var query: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "LinGo.cloud",
         kSecAttrAccount as String: "session"]
    }

    static func lookup() -> (data: Data?, status: OSStatus) {
        var q = query
        q[kSecReturnData as String] = true
        q[kSecMatchLimit as String] = kSecMatchLimitOne
        var item: CFTypeRef?
        let status = SecItemCopyMatching(q as CFDictionary, &item)
        return (item as? Data, status)
    }

    static func write(_ data: Data) {
        // 直接更新，寫到一半被關掉也不會整筆不見
        let change = [kSecValueData as String: data]
        if SecItemUpdate(query as CFDictionary, change as CFDictionary) == errSecSuccess { return }
        delete()
        var q = query
        q[kSecValueData as String] = data
        q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(q as CFDictionary, nil)
    }

    static func delete() { SecItemDelete(query as CFDictionary) }
}
