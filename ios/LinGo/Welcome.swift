import SwiftUI
import SwiftData

/// What comes before onboarding on the first launch: the opening animation, then an optional sign-in.
struct WelcomeGate: View {
    @Environment(AppSettings.self) private var settings
    private enum Step { case intro, login }
    @State private var step = Step.intro

    var body: some View {
        ZStack {
            if settings.welcomed {
                OnboardingView().transition(.opacity)
            } else if step == .intro {
                IntroView {
                    if Cloud.shared.signedIn { settings.welcomed = true } else { step = .login }
                }.transition(.opacity)
            } else {
                WelcomeLogin().transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.4), value: step)
        .animation(.easeInOut(duration: 0.4), value: settings.welcomed)
    }
}

/// The two characters of 零記 roll up into place. Tapping skips it.
private struct IntroView: View {
    var done: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var finished = false
    private var font: AppFont { .shared }

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 4) {
                ForEach(Array("零記".enumerated()), id: \.offset) { i, c in
                    Text(String(c)).font(.app(size: 72, .bold))
                        .rotation3DEffect(.degrees(shown || reduceMotion ? 0 : -90), axis: (1, 0, 0), anchor: .bottom)
                        .offset(y: shown || reduceMotion ? 0 : 36)
                        .opacity(shown ? 1 : 0)
                        .animation(.spring(duration: 0.7, bounce: 0.35).delay(Double(i) * 0.18), value: shown)
                }
            }
            Capsule().fill(Color.themeAccent).frame(width: shown ? 120 : 0, height: 5)
                .animation(.easeOut(duration: 0.5).delay(0.55), value: shown)
            Text("LinGo").font(.app(.headline)).foregroundStyle(.textSecondary)
                .opacity(shown ? 1 : 0)
                .animation(.easeOut(duration: 0.4).delay(0.8), value: shown)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { finish() }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("零記")
        // wait for the app font so the characters don't change shape halfway
        .task(id: font.ready) {
            if !font.ready { try? await Task.sleep(for: .seconds(4)) }
            if Task.isCancelled { return }
            shown = true
            // a tap as each character lands, then a softer one under the line
            let haptics = AppSettings.shared.haptics
            for (wait, weight) in [(0.3, 0.7), (0.18, 0.9), (0.4, 0.5)] {
                try? await Task.sleep(for: .seconds(wait))
                if Task.isCancelled || finished { return }
                if haptics { UIImpactFeedbackGenerator(style: .medium).impactOccurred(intensity: weight) }
            }
            try? await Task.sleep(for: .seconds(1.32))
            if !Task.isCancelled { finish() }
        }
    }

    private func finish() {
        if finished { return }
        finished = true
        done()
    }
}

/// Sign in with an emailed code, or skip.
private struct WelcomeLogin: View {
    @Environment(AppSettings.self) private var settings
    @State private var email = ""
    @State private var sentTo: String?
    @State private var code = ""
    @State private var busy = false
    @State private var message: String?
    private var cloud: Cloud { .shared }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("登入").font(.app(size: 34, .bold))
                        Text(sentTo.map { "驗證碼已寄至 \($0)。若未收到，請查看垃圾郵件，或確認信箱容量是否已滿。" } ?? "和捲字是同一個帳號，登入後可查看 Pro 狀態。帳本不會上傳。之後亦可於設定中登入。")
                            .font(.app(.subheadline)).foregroundStyle(.textSecondary)
                    }
                    if sentTo == nil {
                        TextField("Email", text: $email)
                            .keyboardType(.emailAddress).textContentType(.emailAddress)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(.horizontal, 16).frame(minHeight: 54)
                            .outlinedHardShadow()
                    } else {
                        CodeBoxes(code: $code).onChange(of: code) { _, c in if c.count == 6 { Task { await verify() } } }
                        Button("使用其他 Email") { sentTo = nil; code = "" }.buttonStyle(.press).foregroundStyle(Color.themeAccent).font(.app(.subheadline, .semibold))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24).padding(.top, 36)
            }
            .scrollDismissesKeyboard(.interactively)
            VStack(spacing: 10) {
                Button(title) { Task { if sentTo == nil { await send() } else { await verify() } } }
                    .buttonStyle(PillButtonStyle(fill: .themeAccent, foreground: .onAccent, glass: true))
                    .disabled(busy || (sentTo == nil ? !email.contains("@") || !email.contains(".") : code.count != 6))
                Button("暫不登入") { settings.welcomed = true }
                    .buttonStyle(PillButtonStyle())
                    .disabled(busy)
            }
            .padding(.horizontal, 20).padding(.bottom, 14)
        }
        .appAlert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("好") { message = nil }
        }
    }

    private var title: String {
        if sentTo == nil { return busy ? "寄送中…" : "寄驗證碼" }
        return busy ? "登入中…" : "登入"
    }

    private func send() async {
        busy = true; defer { busy = false }
        do { try await cloud.sendCode(to: email); sentTo = email.trimmingCharacters(in: .whitespaces); code = "" }
        catch { message = error.localizedDescription }
    }

    private func verify() async {
        guard let sentTo, code.count == 6, !busy else { return }
        busy = true; defer { busy = false }
        do { try await cloud.verify(email: sentTo, code: code) }
        catch { code = ""; message = error.localizedDescription; return }
        settings.welcomed = true
    }
}

/// 初始設定：每月預算和提醒、外觀。版面同捲字，沒有語言和程度測驗那幾頁。
struct OnboardingView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(\.modelContext) private var modelContext
    @AppStorage(Reminders.Keys.on) private var reminderOn = false
    @AppStorage(Reminders.Keys.minutes) private var reminderMinutes = Reminders.defaultMinutes
    @State private var page = 0
    @State private var budget = 10_000

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if page == 0 { budgetPage } else { themePage }
            }
            .frame(maxHeight: .infinity)
            .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity),
                                    removal: .move(edge: .leading).combined(with: .opacity)))
            bottomBar.padding(.horizontal, 20)
            PageDots(count: 2, index: page).padding(.horizontal, 20).padding(.vertical, 14)
        }
        .animation(.spring(duration: 0.45), value: page)
        // 重做初始設定時，從現在的預算開始調
        .onAppear { if let saved = try? modelContext.fetch(FetchDescriptor<Budget>()).first { budget = Int(saved.totalAmount) } }
    }

    /// A page title on the left, like the heading of a worksheet, with one line on what the choice does.
    private func header(_ title: String, _ note: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.app(size: 34, .bold))
            Text(note).font(.app(.subheadline)).foregroundStyle(.textSecondary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 24).padding(.top, 36)
    }

    /// One number to set with − and +, what it adds up to, and three quick presets underneath.
    private var budgetPage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header("每月預算", "每個月最多想花多少？之後可隨時在設定調整。")
                VStack(spacing: 14) {
                    HStack(spacing: 20) {
                        stepButton("minus", "減少 500 元", -500)
                        VStack(spacing: 0) {
                            Text("$\(budget.formatted())").font(.app(size: 44, .bold)).monospacedDigit()
                                .lineLimit(1).minimumScaleFactor(0.5)
                                .contentTransition(.numericText(value: Double(budget)))
                            Text("每月").font(.app(.subheadline)).foregroundStyle(.textSecondary)
                        }
                        .frame(minWidth: 120)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("每月預算 \(budget) 元")
                        .accessibilityAdjustableAction { d in change(d == .increment ? 500 : -500) }
                        stepButton("plus", "增加 500 元", 500)
                    }
                    Text("平均每天約 $\((budget / 30).formatted())").font(.app(.subheadline, .semibold)).foregroundStyle(Color.themeAccent)
                    HStack(spacing: 8) {
                        ForEach([3_000, 5_000, 10_000], id: \.self) { n in
                            let on = budget == n
                            Button("$\(n.formatted())") { withAnimation(.snappy) { budget = n } }
                                .buttonStyle(PillButtonStyle(fill: on ? .themeAccent : nil, foreground: on ? .onAccent : nil, height: 44))
                                .accessibilityAddTraits(on ? .isSelected : [])
                        }
                    }
                }
                .frame(maxWidth: .infinity)
                .padding(16).padding(.vertical, 6)
                .outlinedHardShadow()
                .padding(.horizontal, 20)
                VStack(spacing: 14) {
                    Toggle(isOn: $reminderOn) { switchLabel("bell.fill", "每日記帳提醒") }
                    if reminderOn {
                        AppDateRow(title: "提醒時間", date: Reminders.time($reminderMinutes), time: true)
                    }
                }
                .card(padding: 16, radius: Radius.section)
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .clippedVertically()
    }

    private func switchLabel(_ icon: String, _ title: String) -> some View {
        HStack(spacing: 12) {
            LIcon(icon).foregroundStyle(Color.themeAccent).frame(width: 26)
            Text(title)
        }
        .font(.app(.headline))
        .accessibilityElement(children: .combine)
    }

    /// 按住可以連續加減
    private func stepButton(_ icon: String, _ label: String, _ by: Int) -> some View {
        SearchCircleButton(icon: icon, label: label) { withAnimation(.snappy) { change(by) } }
            .buttonRepeatBehavior(.enabled)
            .disabled(by < 0 ? budget <= 500 : budget >= 1_000_000)
    }

    private func change(_ by: Int) { budget = min(1_000_000, max(500, budget + by)) }

    /// A live sample of the app on top, then light or dark, the font as marked rows, and the colour as dots.
    private var themePage: some View {
        @Bindable var settings = settings
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header("外觀", "之後可在設定更改。")
                ThemePreview().padding(.horizontal, 20)
                OutlinedSegmentedPicker(selection: $settings.appearance, options: [(0, "跟隨系統"), (1, "淺色"), (2, "深色")])
                    .padding(.horizontal, 20)
                Text("字體").font(.app(.headline)).padding(.horizontal, 24).padding(.top, 4)
                VStack(spacing: 0) {
                    ForEach(Array(AppFont.options.enumerated()), id: \.offset) { i, o in
                        let on = settings.fontStyle == i
                        Button { settings.fontStyle = i } label: {
                            HStack(spacing: 14) {
                                MarkBox(on: on)
                                Text(o.name).font(.app(.headline))
                                Spacer(minLength: 0)
                            }
                            .padding(.horizontal, 16).frame(minHeight: 52).contentShape(Rectangle())
                        }
                        .buttonStyle(.press)
                        .accessibilityAddTraits(on ? .isSelected : [])
                        if i < AppFont.options.count - 1 { Divider().padding(.leading, 54) }
                    }
                }
                .outlinedHardShadow()
                .padding(.horizontal, 20)
                Text("主題色").font(.app(.headline)).padding(.horizontal, 24).padding(.top, 4)
                ThemeGrid(selection: $settings.themeID).padding(.horizontal, 20).padding(.bottom, 24)
            }
        }
        .scrollIndicators(.hidden)
        .clippedVertically()
    }

    // MARK: bottom bar

    private var bottomBar: some View {
        HStack(spacing: 10) {
            if page == 0 {
                Button("繼續") { page = 1 }.buttonStyle(PillButtonStyle(fill: .themeAccent, foreground: .onAccent, glass: true))
            } else {
                Button { page = 0 } label: { LIcon("chevron.left").font(.app(.headline)) }.accessibilityLabel("上一步")
                    .buttonStyle(PillButtonStyle()).frame(width: 64)
                Button("完成並開始使用") { finish() }
                    .buttonStyle(PillButtonStyle(fill: .themeAccent, foreground: .onAccent, glass: true))
            }
        }
    }

    private func finish() {
        if let saved = try? modelContext.fetch(FetchDescriptor<Budget>()).first { saved.totalAmount = Double(budget) }
        else { modelContext.insert(Budget(totalAmount: Double(budget))) }
        try? modelContext.save()
        settings.onboarded = true
        Reminders.sync()   // 開著的話，這時跳系統的通知詢問
        Tour.shared.startOnce()
    }
}

/// A small sample of the app in the chosen font and colour: one entry and this month's budget.
struct ThemePreview: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("巷口便當").font(.app(size: 28, .bold)).lineLimit(1).minimumScaleFactor(0.6)
                Text("午餐").font(.app(.caption)).foregroundStyle(.textSecondary)
                Spacer()
                Text("- $85").font(.app(.headline, .bold)).foregroundStyle(Color.themeAccent)
            }
            Text("現金・今天").font(.app(.body)).foregroundStyle(Color.themeAccent)
            HStack(spacing: 10) {
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.themeAccent.opacity(0.15))
                        Capsule().fill(Color.themeAccent).frame(width: g.size.width * 0.6)
                    }
                }
                .frame(height: 6)
                Text("本月預算 60%").font(.app(.caption).monospacedDigit()).foregroundStyle(.textSecondary)
            }
        }
        .padding(18).padding(.leading, 5)
        .background(alignment: .leading) {
            Color.clear.overlay(alignment: .leading) { Color.themeAccent.frame(width: 5) }
                .clipShape(RoundedRectangle(cornerRadius: Radius.section, style: .continuous))
        }
        .outlinedHardShadow()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("預覽")
    }
}

/// The answer-card box used for choices during onboarding: empty outline, filled and ticked when marked.
struct MarkBox: View {
    let on: Bool
    var body: some View {
        RoundedRectangle(cornerRadius: 6)
            .fill(on ? Color.themeAccent : .clear)
            .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(on ? 0 : 0.6), lineWidth: 1.5))
            .overlay { if on { LIcon("checkmark").font(.app(size: 13, .bold)).foregroundStyle(Color.onAccent) } }
            .frame(width: 24, height: 28)
            .animation(.snappy(duration: 0.2), value: on)
            .accessibilityHidden(true)
    }
}

struct PageDots: View {
    let count: Int
    let index: Int
    var body: some View {
        HStack(spacing: 6) {
            ForEach(0..<count, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2).fill(i <= index ? Color.themeAccent : Color.secondary.opacity(0.3))
                    .frame(maxWidth: .infinity).frame(height: 4)
            }
        }
        .animation(.snappy, value: index)
    }
}
