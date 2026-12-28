import SwiftUI
import UserNotifications

/// What a reminder is for. Flash cards are planned; their reminders will use the same system.
enum ReminderKind: String {
    case dailyReview = "daily"
    case spacedReview = "spaced"
    case sectionReview = "section"
    case flashCards = "flashcards"
}

/// Keys for the reminder settings.
enum ReminderSettings {
    static let dailyOn = "reminders.daily.on"
    static let dailyMinutes = "reminders.daily.minutes"   // minutes after midnight
    static let spacedOn = "reminders.spaced.on"
    static let defaultMinutes = 19 * 60                  // 7 pm

    /// Days after a lecture when it's worth looking at it again (spaced repetition).
    static let spacedDays = [1, 3, 7]
}

/// A reminder that's waiting to go off, for the list in Settings.
struct UpcomingReminder: Identifiable {
    var id: String
    var title: String
    var body: String
    var date: Date?
    var repeats: Bool
}

/// Study reminders, as local notifications on the iPad. Nothing is sent anywhere.
///
/// - Daily: "Review your latest notes", at a time you choose.
/// - After a lecture: the day after, 3 days after and a week after you wrote in a section.
/// - Per section: "Remind me to review" from the section's ⋯ menu.
@MainActor
final class StudyReminders: ObservableObject {
    static let shared = StudyReminders()

    @Published private(set) var permission: UNAuthorizationStatus = .notDetermined
    @Published private(set) var upcoming: [UpcomingReminder] = []
    /// Set when you tap a reminder: the section to open.
    @Published var sectionToOpen: UUID?

    private let center = UNUserNotificationCenter.current()

    // MARK: Permission

    func refreshPermission() async {
        permission = await center.notificationSettings().authorizationStatus
    }

    /// Asks once; afterwards the choice is in the iPad's Settings › Notifications › TrueStory.
    @discardableResult
    func requestPermission() async -> Bool {
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        await refreshPermission()
        return granted
    }

    // MARK: Scheduling

    /// Re-plans the daily and after-lecture reminders from the current notes.
    /// Called when the app opens or goes to the background, so the text stays up to date.
    func reschedule(using store: NoteStore) async {
        await refreshPermission()
        guard permission == .authorized || permission == .provisional else {
            await loadUpcoming()
            return
        }
        let defaults = UserDefaults.standard
        let minutes = defaults.object(forKey: ReminderSettings.dailyMinutes) as? Int ?? ReminderSettings.defaultMinutes

        // Daily review.
        center.removePendingNotificationRequests(withIdentifiers: [ReminderKind.dailyReview.rawValue])
        if defaults.bool(forKey: ReminderSettings.dailyOn) {
            let content = UNMutableNotificationContent()
            content.title = "Time to review your notes"
            if let latest = latestSection(in: store) {
                content.body = "Pick up where you left off: \(latest.name)."
                content.userInfo = ["sectionID": latest.id.uuidString]
            } else {
                content.body = "A few minutes with your latest notes helps them stick."
            }
            content.sound = .default
            var time = DateComponents()
            time.hour = minutes / 60
            time.minute = minutes % 60
            let trigger = UNCalendarNotificationTrigger(dateMatching: time, repeats: true)
            try? await center.add(UNNotificationRequest(identifier: ReminderKind.dailyReview.rawValue,
                                                        content: content, trigger: trigger))
        }

        // After-lecture reviews: 1, 3 and 7 days after you last wrote in a section.
        let pending = await center.pendingNotificationRequests()
        let oldSpaced = pending.map(\.identifier).filter { $0.hasPrefix(ReminderKind.spacedReview.rawValue + ".") }
        center.removePendingNotificationRequests(withIdentifiers: oldSpaced)
        if defaults.bool(forKey: ReminderSettings.spacedOn) {
            let calendar = Calendar.current
            let recent = Date().addingTimeInterval(-8 * 24 * 3600)
            for notebook in store.notebooks {
                for section in notebook.sections {
                    let pages = store.pages(in: section.id).filter { !$0.drawing.strokes.isEmpty }
                    guard let lastEdit = pages.map(\.updatedAt).max(), lastEdit > recent else { continue }
                    let name = "\(notebook.title) › \(section.title)"
                    for (step, days) in ReminderSettings.spacedDays.enumerated() {
                        guard let day = calendar.date(byAdding: .day, value: days, to: lastEdit),
                              let when = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day),
                              when > Date() else { continue }
                        let content = UNMutableNotificationContent()
                        content.title = days == 1 ? "Review yesterday's notes" : "Review: \(section.title)"
                        content.body = days == 1
                            ? "Go over \(name) once more while it's fresh."
                            : "It's been \(days) days since \(name). A quick look now helps you remember it."
                        content.sound = .default
                        content.userInfo = ["sectionID": section.id.uuidString]
                        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: when)
                        let id = "\(ReminderKind.spacedReview.rawValue).\(section.id.uuidString).\(step)"
                        try? await center.add(UNNotificationRequest(
                            identifier: id, content: content,
                            trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
                    }
                }
            }
        }
        await loadUpcoming()
    }

    /// "Remind me to review" for one section, at a time you pick.
    func remindToReview(sectionID: UUID, name: String, at date: Date) async -> Bool {
        await refreshPermission()
        if permission == .notDetermined { await requestPermission() }
        guard permission == .authorized || permission == .provisional else { return false }
        let content = UNMutableNotificationContent()
        content.title = "Review your notes"
        content.body = "You asked to look at \(name) again."
        content.sound = .default
        content.userInfo = ["sectionID": sectionID.uuidString]
        let parts = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        let id = "\(ReminderKind.sectionReview.rawValue).\(sectionID.uuidString).\(Int(date.timeIntervalSince1970))"
        do {
            try await center.add(UNNotificationRequest(
                identifier: id, content: content,
                trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)))
        } catch {
            return false
        }
        await loadUpcoming()
        return true
    }

    func cancel(_ id: String) async {
        center.removePendingNotificationRequests(withIdentifiers: [id])
        await loadUpcoming()
    }

    func loadUpcoming() async {
        let pending = await center.pendingNotificationRequests()
        upcoming = pending.map { request in
            let trigger = request.trigger as? UNCalendarNotificationTrigger
            return UpcomingReminder(id: request.identifier, title: request.content.title, body: request.content.body,
                                    date: trigger?.nextTriggerDate(), repeats: trigger?.repeats ?? false)
        }
        .sorted { ($0.date ?? .distantFuture) < ($1.date ?? .distantFuture) }
    }

    /// The section you wrote in most recently.
    private func latestSection(in store: NoteStore) -> (id: UUID, name: String)? {
        let latest = store.notes
            .filter { $0.sectionID != nil && !$0.drawing.strokes.isEmpty }
            .max { $0.updatedAt < $1.updatedAt }
        guard let page = latest, let sectionID = page.sectionID,
              let section = store.section(id: sectionID),
              let notebook = store.notebook(containingSection: sectionID) else { return nil }
        return (sectionID, "\(notebook.title) › \(section.title)")
    }

    // MARK: Tapping a reminder

    func handleTap(userInfo: [AnyHashable: Any]) {
        if let text = userInfo["sectionID"] as? String, let id = UUID(uuidString: text) {
            sectionToOpen = id
        }
    }
}

/// Lets reminders show while the app is open, and opens the right section when you tap one.
final class ReminderAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound, .list])
    }

    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        let userInfo = response.notification.request.content.userInfo
        Task { @MainActor in
            StudyReminders.shared.handleTap(userInfo: userInfo)
            completionHandler()
        }
    }
}
