import SwiftUI
@preconcurrency import UserNotifications

@MainActor
final class Reminders: NSObject, ObservableObject, UNUserNotificationCenterDelegate {
    static let shared = Reminders()
    private let key = "guideReminders.v1"
    @Published private(set) var shows: [Listing] = []
    @Published private(set) var busy = false
    @Published var error: String?
    @Published var destination: String?

    private override init() {
        super.init()
        if let data = UserDefaults.standard.data(forKey: key),
           let saved = try? JSONDecoder().decode([Listing].self, from: data) {
            shows = saved
            prune()
        }
    }

    func install() {
        UNUserNotificationCenter.current().delegate = self
    }

    func prune() {
        let now = Date.now
        if shows.contains(where: { $0.end <= now }) {
            shows.removeAll { $0.end <= now }
            save()
        }
    }

    private func save() {
        UserDefaults.standard.set(try? JSONEncoder().encode(shows), forKey: key)
    }

    private func cancel(_ show: Listing) {
        let ids = show.alerts(at: .distantPast).map { $0.id }
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    func toggle(_ show: Listing) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        error = nil
        prune()
        if let index = shows.firstIndex(where: { $0.reminderID == show.reminderID }) {
            cancel(shows.remove(at: index))
            save()
            return
        }
        guard shows.count < 32 else {
            error = "登録できるのは32番組までです。一覧から不要なリマインドを解除してください。"
            return
        }
        let center = UNUserNotificationCenter.current()
        do {
            guard try await center.requestAuthorization(options: [.alert, .sound]) else {
                error = "端末の設定でTviaの通知を許可してください。"
                return
            }
            // Schedule the start first, even if the permission dialog took several minutes.
            let alerts = show.alerts(at: .now)
            guard !alerts.isEmpty else {
                error = "すでに放送開始時刻を過ぎています。"
                return
            }
            for alert in alerts.reversed() {
                guard alert.date > .now else { continue }
                let content = UNMutableNotificationContent()
                content.title = alert.date == show.start ? "放送開始です" : "まもなく放送開始（5分前）"
                content.body = "\(show.title)\n\(show.station.source.name)・\(GuideTime.display(show.start))〜（日本時間）"
                content.sound = .default
                content.userInfo = ["show": show.reminderID]
                var calendar = Calendar(identifier: .gregorian)
                calendar.timeZone = GuideTime.tokyo
                let components = calendar.dateComponents(
                    [.calendar, .timeZone, .year, .month, .day, .hour, .minute, .second], from: alert.date)
                let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
                try await center.add(UNNotificationRequest(identifier: alert.id, content: content, trigger: trigger))
            }
            shows.append(show)
            shows.sort { $0.start < $1.start }
            save()
        } catch {
            cancel(show)
            self.error = "通知を予約できませんでした。もう一度お試しください。"
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse) async {
        guard response.actionIdentifier == UNNotificationDefaultActionIdentifier,
              let id = response.notification.request.content.userInfo["show"] as? String else { return }
        await MainActor.run { self.destination = id }
    }
}

struct ReminderBell: View {
    @ObservedObject private var reminders = Reminders.shared
    let show: Listing

    var body: some View {
        let enabled = reminders.shows.contains { $0.reminderID == show.reminderID }
        Button {
            Task { await reminders.toggle(show) }
        } label: {
            Image(systemName: enabled ? "bell.fill" : "bell")
                .font(.body)
                .foregroundStyle(enabled ? Color.mint : Color.secondary)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(reminders.busy)
        .accessibilityLabel("\(show.title)のリマインド")
        .accessibilityValue(enabled ? "オン" : "オフ")
        .accessibilityHint(enabled ? "通知を解除します" : "開始5分前と開始時刻に通知します")
    }
}

struct ReminderList: View {
    @ObservedObject private var reminders = Reminders.shared
    @ObservedObject var tv: Television
    let send: (RemoteAction) -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack {
            HStack {
                Label("リマインド", systemImage: "bell.fill").font(.headline)
                Spacer()
                Button("閉じる") { dismiss() }
            }.padding()
            TimelineView(.everyMinute) { context in
                let now = context.date
                let active = reminders.shows.filter { $0.end > now }
                let target = active.first { $0.reminderID == reminders.destination }
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if let target {
                            Text("通知した番組").foregroundStyle(.mint)
                            row(target, at: now)
                            Divider()
                        } else if reminders.destination != nil {
                            Text("通知した番組は終了または解除されました。")
                        }
                        if active.isEmpty { Text("リマインドはありません") }
                        ForEach(active.filter { $0.reminderID != target?.reminderID }, id: \.reminderID) { show in
                            row(show, at: now)
                            Divider()
                        }
                        Text("開始5分前と開始時刻に通知します。時刻は日本時間です。放送予定が変更された場合は登録し直してください。")
                            .font(.footnote).foregroundStyle(.secondary)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal)
                }
                .id(reminders.destination)
                .onChange(of: now, initial: true) { _, _ in reminders.prune() }
            }
        }
        .tint(.mint)
        .frame(minWidth: 300, minHeight: 280)
    }

    private func row(_ show: Listing, at now: Date) -> some View {
        VStack(alignment: .leading) {
            HStack {
                VStack(alignment: .leading, spacing: 4) {
                    let day = show.start.formatted(Date.VerbatimFormatStyle(
                        format: "\(month: .twoDigits)/\(day: .twoDigits)", timeZone: GuideTime.tokyo,
                        calendar: Calendar(identifier: .gregorian)))
                    Text("\(show.station.source.name)・\(day) \(GuideTime.display(show.start))〜")
                        .font(.caption).foregroundStyle(.secondary)
                    Text(show.title).bold()
                }
                Spacer()
                ReminderBell(show: show)
            }
            if show.live(at: now) {
                Button("この番組を観る") {
                    guard show.live(at: .now), tv.canSend(.tune(show)) else { return }
                    dismiss()
                    send(.tune(show))
                }
                .buttonStyle(.bordered)
                .disabled(!tv.canSend(.tune(show)))
                if !tv.connected { Text("テレビ接続後に選局できます").font(.caption) }
            }
        }
    }
}
