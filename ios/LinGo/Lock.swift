import Foundation
import SwiftUI
import UIKit
import Combine
import LocalAuthentication

// MARK: - 驗證與鎖定狀態

final class SecurityManager: ObservableObject {
    static let shared = SecurityManager()

    @Published var isUnlocked: Bool

    @Published var isBiometricLockEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isBiometricLockEnabled, forKey: Self.lockEnabledKey)
        }
    }

    private static let lockEnabledKey = "isBiometricLockEnabled"

    private init() {
        let enabled = UserDefaults.standard.bool(forKey: Self.lockEnabledKey)
        isBiometricLockEnabled = enabled
        isUnlocked = !enabled
    }

    var biometryType: LABiometryType {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        return context.biometryType
    }

    /// 通用驗證：結果透過 completion 回傳（主執行緒）
    func authenticate(reason: String, completion: @escaping (Bool) -> Void) {
        let context = LAContext()
        context.localizedFallbackTitle = ""

        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            print("無法使用生物辨識: \(error?.localizedDescription ?? "未知錯誤")")
            completion(false)
            return
        }

        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, authError in
            DispatchQueue.main.async {
                if !success {
                    print("驗證失敗: \(authError?.localizedDescription ?? "使用者取消")")
                }
                completion(success)
            }
        }
    }
    private var isAuthenticating = false
    /// 解鎖 App（鎖定畫面用）
        func authenticateUser() {
            authenticate(reason: "驗證身分以存取你的帳本資料") { [weak self] success in
                self?.isUnlocked = success
            }
        }

    /// 手動上鎖（進背景時呼叫）
    func lock() {
        DispatchQueue.main.async {
            self.isUnlocked = false
        }
    }
}

// MARK: - 鎖定遮罩視窗

@MainActor
final class LockOverlayManager {
    static let shared = LockOverlayManager()
    private var window: UIWindow?
    private init() {}

    /// 顯示鎖定遮罩（獨立 window，蓋在所有 sheet/alert 之上）
    func show() {
        guard window == nil else { return }
        guard let scene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState != .unattached })
        else { return }

        let controller = UIHostingController(rootView: LockScreenView())
        controller.view.backgroundColor = UIColor(AppSettings.shared.theme.background)

        let w = UIWindow(windowScene: scene)
        w.windowLevel = .alert + 1          // 高於 sheet / alert
        w.overrideUserInterfaceStyle = UIUserInterfaceStyle(AppSettings.shared.colorScheme)
        w.rootViewController = controller
        w.makeKeyAndVisible()
        window = w
    }

    func hide() {
        window?.isHidden = true
        window = nil
    }
}

// MARK: - 鎖定畫面

struct LockScreenView: View {
    @ObservedObject private var security = SecurityManager.shared

    var body: some View {
        ZStack {
            // 獨立的視窗，沒有導覽列：只鋪底色和紙紋，不套 themedBackground
            AppSettings.shared.theme.background.ignoresSafeArea()
            PaperGrainView().ignoresSafeArea()

            VStack(spacing: 18) {
                LIcon("lock.fill").font(.app(size: 56)).foregroundStyle(Color.themeAccent)
                VStack(spacing: 6) {
                    Text("已鎖定").font(.app(.title2, .bold))
                    Text("請驗證身分以繼續使用").font(.app(.subheadline)).foregroundStyle(.textSecondary)
                }
                Button("解鎖", pulso: "faceid") { security.authenticateUser() }
                    .buttonStyle(PillButtonStyle(fill: .themeAccent, foreground: .onAccent, glass: true))
                    .frame(maxWidth: 220)
            }
            .padding()
        }
        .dynamicTypeSize(...AppFont.largestSize)
        // 驗證改由 App 層（冷啟動 / 從背景返回）統一觸發，
        // 這裡不再自動驗證，只保留手動「解鎖」按鈕，避免背景顯示遮罩時亂跳。
    }
}
