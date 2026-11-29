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
        Form {
            Group {
                if let session = cloud.session {
                    signedInSections(session)
                } else {
                    signInSections
                }
            }
            .listRowBackground(Color.appCard)
        }
        .themedForm()
        .navigationTitle("帳號")
        .task { await cloud.loadSubscription() }
        .alert("登出？", isPresented: $confirmSignOut) {
            Button("登出", role: .destructive) { cloud.signOut() }
            Button("取消", role: .cancel) {}
        } message: {
            Text("這台裝置上的帳本不受影響。")
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil },
                                                   set: { if !$0 { message = nil } })) {
            Button("好") { message = nil }
        }
    }

    // MARK: - 已登入

    @ViewBuilder
    private func signedInSections(_ session: Cloud.Session) -> some View {
        Section {
            SettingsInfoRow(title: "Email", value: session.email)
            SettingsInfoRow(title: "方案", value: cloud.planName)
            if cloud.subscriptionFailed {
                Button("重新確認方案") {
                    Task { await cloud.loadSubscription() }
                }
                .foregroundStyle(Color.appTextStriking)
            }
        } footer: {
            Text("帳本只存在這台裝置，不會上傳。")
                .appFont(.footnote)
        }

        Section {
            Button("登出", role: .destructive) { confirmSignOut = true }
        } footer: {
            Text("這是和捲字共用的帳號。要刪除帳號請到捲字，捲字的資料也會一起刪除。")
                .appFont(.footnote)
        }
    }

    // MARK: - 登入

    @ViewBuilder
    private var signInSections: some View {
        Section {
            TextField("Email", text: $email)
                .keyboardType(.emailAddress)
                .textContentType(.emailAddress)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .foregroundStyle(Color.appTextBody)
                .disabled(sentTo != nil)

            if sentTo == nil {
                Button(sending ? "寄送中…" : "寄驗證碼") {
                    Task { await sendCode() }
                }
                .foregroundStyle(Color.appTextStriking)
                .disabled(sending || !email.contains("@") || !email.contains("."))
            }
        } header: {
            Text("登入")
        } footer: {
            Text("和捲字是同一個帳號，用來確認 Pro。帳本不會上傳。")
                .appFont(.footnote)
        }

        if let sentTo {
            Section {
                CodeBoxes(code: $code)
                    .onChange(of: code) { _, value in
                        if value.count == 6 { Task { await verify() } }
                    }
                Group {
                    Button(verifying ? "登入中…" : "登入") {
                        Task { await verify() }
                    }
                    .disabled(verifying || code.count != 6)

                    Button("重新寄驗證碼") {
                        Task { await sendCode() }
                    }
                    .disabled(sending)

                    Button("換一個 Email") {
                        self.sentTo = nil
                        code = ""
                    }
                }
                .foregroundStyle(Color.appTextStriking)
            } header: {
                Text("輸入驗證碼")
            } footer: {
                Text("已寄到 \(sentTo)。沒收到請查看垃圾郵件。")
                    .appFont(.footnote)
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
        } catch {
            code = ""
            message = error.localizedDescription
        }
    }
}

/// 驗證碼的六個格子；打字（和系統建議的郵件驗證碼）由一個透明輸入框接收。
private struct CodeBoxes: View {
    @Binding var code: String
    @FocusState private var focused: Bool

    var body: some View {
        ZStack {
            TextField("", text: $code)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .focused($focused)
                .foregroundStyle(.clear)     // 打的字只顯示在格子裡
                .tint(.clear)
                .opacity(0.02)
                .accessibilityLabel("6 位數驗證碼")
                .onChange(of: code) { _, value in
                    let digits = String(value.filter(\.isNumber).prefix(6))
                    if digits != value { code = digits }
                }

            HStack(spacing: 8) {
                ForEach(0..<6, id: \.self) { index in
                    let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
                    Text(character(at: index))
                        .appFont(size: 24, weight: .bold)
                        .monospacedDigit()
                        .foregroundStyle(Color.appTextTitle)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(shape.fill(Color.appTextBody.opacity(0.1)))
                        .overlay(shape.strokeBorder(
                            focused && index == min(code.count, 5) ? Color.appTextStriking : .clear,
                            lineWidth: 2))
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

    private func character(at index: Int) -> String {
        guard index < code.count else { return "" }
        return String(code[code.index(code.startIndex, offsetBy: index)])
    }
}
