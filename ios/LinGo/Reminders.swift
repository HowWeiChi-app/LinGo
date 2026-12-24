import SwiftUI
import UserNotifications

// MARK: - 每日記帳提醒（做法比照捲字 JuanGo）

/// 一次排未來兩週、每天一則，而不是一則重複通知：今天記過帳就能略過今天。
/// App 打開、退到背景和記帳後都會重排，兩週會一直往後滾。
enum Reminders {
    enum Keys {
        static let on = "reminderOn"
        static let minutes = "reminderMinutes"
        static let lastRecorded = "reminderLastRecorded"
    }

    static let defaultMinutes = 21 * 60
    private static let identifiers = (0..<14).map { "reminder\($0)" }
    /// 只讓最新一次重排生效（例如排到一半就把開關關掉）
    private static var generation = 0

    static func timeText(_ minutes: Int) -> String {
        String(format: "%d:%02d", minutes / 60, minutes % 60)
    }

    /// 存的是當天第幾分鐘，選時間的元件要的是 Date
    static func time(_ minutes: Binding<Int>) -> Binding<Date> {
        Binding(
            get: { Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60, second: 0, of: .now) ?? .now },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                minutes.wrappedValue = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }

    static func sync() {
        Task { await schedule() }
    }

    /// 使用者記了一筆帳：今天不用再提醒
    static func recordedToday() async {
        UserDefaults.standard.set(Date(), forKey: Keys.lastRecorded)
        await schedule()
    }

    private static func schedule() async {
        generation += 1
        let current = generation
        let defaults = UserDefaults.standard
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
        guard defaults.bool(forKey: Keys.on) else { return }

        // 第一次開啟時系統會詢問權限
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
        await NotificationAccess.shared.refresh()
        guard granted else { return }

        let minutes = defaults.object(forKey: Keys.minutes) as? Int ?? defaultMinutes
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: .now)
        let recorded = (defaults.object(forKey: Keys.lastRecorded) as? Date)
            .map(calendar.isDateInToday) ?? false

        for offset in identifiers.indices {
            guard current == generation,
                  let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let fire = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day)
            else { return }
            if offset == 0, recorded || fire <= .now { continue }

            let content = UNMutableNotificationContent()
            content.title = "記帳時間"
            content.body = "花一分鐘把今天的收支記下來。"
            content.sound = .default

            let when = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            try? await center.add(UNNotificationRequest(
                identifier: identifiers[offset],
                content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: when, repeats: false)
            ))
        }
    }
}

/// 系統是否擋掉通知，讓設定頁說明。
@Observable final class NotificationAccess {
    static let shared = NotificationAccess()
    private(set) var denied = false

    func refresh() async {
        denied = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .denied
    }
}

// MARK: - 設定 › 每日提醒

struct ReminderSettings: View {
    @Environment(\.openURL) private var openURL

    @AppStorage(Reminders.Keys.on) private var isOn = false
    @AppStorage(Reminders.Keys.minutes) private var minutes = Reminders.defaultMinutes

    var body: some View {
        let blocked = isOn && NotificationAccess.shared.denied

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SectionBox(footer: blocked ? "通知未開啟，收不到提醒。" : "今天記過帳就不提醒。") {
                    VStack(spacing: 0) {
                        Toggle("每日提醒", isOn: $isOn).sectionRow()
                        if isOn {
                            Divider()
                            AppDateRow(title: "提醒時間", date: Reminders.time($minutes), time: true).sectionRow()
                        }
                        if blocked {
                            Divider()
                            SettingsButton("開啟系統設定") {
                                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 18).padding(.top, 8).padding(.bottom, 28).hingeCentered()
        }
        .themedBackground(title: "每日提醒")
        .navigationTitle("每日提醒")
        .onChange(of: isOn) { _, _ in Reminders.sync() }
        .onChange(of: minutes) { _, _ in Reminders.sync() }
    }
}
