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
        controller.view.backgroundColor = UIColor(Color.appBackground)

        let w = UIWindow(windowScene: scene)
        w.windowLevel = .alert + 1          // 高於 sheet / alert
        w.overrideUserInterfaceStyle = AppearanceMode.current.style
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
            Color.appBackground.ignoresSafeArea()

            VStack(spacing: 24) {
                Image(systemName: "lock.fill")
                    .appFont(.system(size: 56))
                    .foregroundStyle(Color.appTextStriking)

                Text("已鎖定")
                    .appFont(.title2).bold()
                    .foregroundStyle(Color.appTextTitle)

                Text("請驗證身分以繼續使用")
                    .appFont(.subheadline)
                    .foregroundStyle(Color.appTextBody.opacity(0.7))

                Button {
                    security.authenticateUser()
                } label: {
                    Label("解鎖", systemImage: "faceid")
                        .appFont(.headline)
                        .padding(.horizontal, 24)
                        .padding(.vertical, 12)
                }
                .buttonStyle(.glassProminent)
                .buttonBorderShape(.capsule)
                .tint(Color.appTextStriking)
            }
            .padding()
        }
        // 驗證改由 App 層（冷啟動 / 從背景返回）統一觸發，
        // 這裡不再自動驗證，只保留手動「解鎖」按鈕，避免背景顯示遮罩時亂跳。
    }
}
