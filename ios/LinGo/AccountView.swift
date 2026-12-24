import SwiftUI

// MARK: - 設定 › 帳號（排法比照捲字 JuanGo）

struct CloudAccountView: View {
    @State private var email = ""
    @State private var sending = false
    @State private var sentTo: String?
    @State private var code = ""
    @State private var verifying = false
    @State private var message: String?
    @State private var confirmSignOut = false

    private var cloud: Cloud { .shared }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if let session = cloud.session {
                    signedInSections(session)
                } else {
                    signInSections
                }
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28).hingeCentered()
        }
        .themedBackground(title: "帳號")
        .navigationTitle("帳號")
        .task { await cloud.loadSubscription() }
        .proMergePrompt()
        .appAlert("登出？", isPresented: $confirmSignOut) {
            Button("登出", role: .destructive) { cloud.signOut() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("此裝置上的帳本不受影響。")
        }
        .appAlert(message ?? "", isPresented: Binding(get: { message != nil },
                                                   set: { if !$0 { message = nil } })) {
            Button("好") { message = nil }
        }
    }

    // MARK: - 已登入

    @ViewBuilder
    private func signedInSections(_ session: Cloud.Session) -> some View {
        SectionBox(footer: "帳本只存在此裝置，不會上傳。") {
            VStack(spacing: 0) {
                LabeledContent("Email", value: session.email).sectionRow()
                Divider()
                LabeledContent("方案", value: cloud.planName).sectionRow()
                if cloud.subscriptionFailed {
                    Divider()
                    SettingsButton("重新確認方案") { Task { await cloud.loadSubscription() } }
                }
            }
        }
        SectionBox(footer: "此帳號與捲字共用。登出只影響零記，捲字會維持登入。") {
            SettingsButton("登出", destructive: true) { confirmSignOut = true }
        }
    }

    // MARK: - 登入

    @ViewBuilder
    private var signInSections: some View {
        SectionBox(header: "登入", footer: "與捲字使用同一個帳號，登入後可使用已購買的 GOs PRO。帳本不會上傳。") {
            VStack(spacing: 0) {
                TextField("Email", text: $email)
                    .keyboardType(.emailAddress).textContentType(.emailAddress)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                    .disabled(sentTo != nil)
                    .sectionRow()
                if sentTo == nil {
                    Divider()
                    SettingsButton(sending ? "寄送中…" : "寄驗證碼") { Task { await sendCode() } }
                        .disabled(sending || !email.contains("@") || !email.contains("."))
                }
            }
        }
        if let sentTo {
            SectionBox(header: "輸入驗證碼", footer: "已寄至 \(sentTo)。若未收到，請查看垃圾郵件，或確認信箱容量是否已滿。") {
                VStack(spacing: 0) {
                    CodeBoxes(code: $code)
                        .onChange(of: code) { _, value in if value.count == 6 { Task { await verify() } } }
                        .padding(.vertical, 8)
                    Divider()
                    SettingsButton(verifying ? "登入中…" : "登入") { Task { await verify() } }
                        .disabled(verifying || code.count != 6)
                    Divider()
                    SettingsButton("重新寄送驗證碼") { Task { await sendCode() } }
                        .disabled(sending)
                    Divider()
                    SettingsButton("使用其他 Email") {
                        self.sentTo = nil
                        code = ""
                    }
                }
            }
        }
    }

    private func sendCode() async {
        sending = true
        defer { sending = false }
        do {
            try await cloud.sendCode(to: email)
            sentTo = email.trimmingCharacters(in: .whitespacesAndNewlines)
            code = ""
        } catch {
            message = error.localizedDescription
        }
    }

    private func verify() async {
        guard let sentTo, code.count == 6, !verifying else { return }
        verifying = true
        defer { verifying = false }
        do {
            try await cloud.verify(email: sentTo, code: code)
            self.sentTo = nil
            code = ""
            email = ""
            message = "已登入 \(cloud.session?.email ?? "")"
        } catch {
            code = ""
            message = error.localizedDescription
        }
    }
}

/// Six boxes for the emailed sign-in code; one hidden field takes the typing (and the code iOS suggests from Mail).
struct CodeBoxes: View {
    @Binding var code: String
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            TextField("", text: $code)
                .keyboardType(.numberPad).textContentType(.oneTimeCode)
                .focused($focused).opacity(0.02).accessibilityLabel("6 位數驗證碼")
                .onChange(of: code) { _, c in
                    let d = String(c.filter(\.isNumber).prefix(6))
                    if d != c { code = d }
                }
            HStack(spacing: 8) {
                ForEach(0..<6, id: \.self) { i in
                    let ch = i < code.count ? String(code[code.index(code.startIndex, offsetBy: i)]) : ""
                    Text(ch).font(.app(size: 24, .bold)).monospacedDigit()
                        .frame(maxWidth: .infinity).frame(height: 48)
                        .background(RoundedRectangle(cornerRadius: Radius.md, style: .continuous).fill(Color.secondary.opacity(0.12)))
                        .overlay(RoundedRectangle(cornerRadius: Radius.md, style: .continuous)
                            .strokeBorder(focused && i == min(code.count, 5) ? Color.themeAccent : .clear, lineWidth: 2))
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
        .onAppear { focused = true }
        .padding(.vertical, 4)
    }
}
