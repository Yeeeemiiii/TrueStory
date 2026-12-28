import SwiftUI

/// Settings › Study reminders.
struct RemindersSettingsView: View {
    @EnvironmentObject private var store: NoteStore
    @ObservedObject private var reminders = StudyReminders.shared
    @AppStorage(ReminderSettings.dailyOn) private var dailyOn = false
    @AppStorage(ReminderSettings.dailyMinutes) private var dailyMinutes = ReminderSettings.defaultMinutes
    @AppStorage(ReminderSettings.spacedOn) private var spacedOn = false

    var body: some View {
        Form {
            if reminders.permission == .denied {
                Section {
                    Label("Notifications are turned off for TrueStory. Turn them on in the iPad's Settings › Notifications › TrueStory.",
                          systemImage: "bell.slash")
                        .foregroundStyle(.orange)
                    Button("Open iPad Settings") {
                        if let url = URL(string: UIApplication.openNotificationSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                }
            }

            Section {
                Toggle("Remind me to review my latest notes", isOn: $dailyOn)
                if dailyOn {
                    DatePicker("Every day at", selection: timeBinding, displayedComponents: .hourAndMinute)
                }
            } header: {
                Text("Daily review")
            } footer: {
                Text("Once a day, TrueStory reminds you to look over the section you wrote in last.")
            }

            Section {
                Toggle("Remind me after each lecture", isOn: $spacedOn)
            } header: {
                Text("After a lecture")
            } footer: {
                Text("After you write in a section, you get a reminder the next day, after 3 days and after a week, at the time above. Reviewing at growing gaps like this helps you remember for longer.")
            }

            Section {
                Label("Flash cards", systemImage: "rectangle.on.rectangle.angled")
                    .foregroundStyle(.secondary)
                Text("Coming soon: reminders to study your flash cards will appear here.")
                    .font(.app(.footnote))
                    .foregroundStyle(.secondary)
            } header: {
                Text("Flash cards")
            }

            Section {
                if reminders.upcoming.isEmpty {
                    Text("No reminders planned.").foregroundStyle(.secondary)
                }
                ForEach(reminders.upcoming) { reminder in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(reminder.title).font(.app(.body, weight: .semibold))
                        Text(reminder.body).font(.app(.footnote)).foregroundStyle(.secondary)
                        if let date = reminder.date {
                            Text(reminder.repeats ? "Every day, next \(date.formatted(date: .abbreviated, time: .shortened))"
                                                  : date.formatted(date: .abbreviated, time: .shortened))
                                .font(.app(.caption))
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                    .swipeActions {
                        Button("Cancel", role: .destructive) {
                            Task { await reminders.cancel(reminder.id) }
                        }
                    }
                }
            } header: {
                Text("Coming up")
            } footer: {
                Text("Swipe left on a reminder to cancel it. To remind yourself about one class, open it and choose ⋯ › Remind me to review.")
            }
        }
        .navigationTitle("Study reminders")
        .task { await reminders.reschedule(using: store) }
        .onChange(of: dailyOn) { _, isOn in update(askingIf: isOn) }
        .onChange(of: spacedOn) { _, isOn in update(askingIf: isOn) }
        .onChange(of: dailyMinutes) { _, _ in update(askingIf: false) }
    }

    private var timeBinding: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: dailyMinutes / 60, minute: dailyMinutes % 60, second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                dailyMinutes = (parts.hour ?? 19) * 60 + (parts.minute ?? 0)
            })
    }

    private func update(askingIf turnedOn: Bool) {
        Task {
            if turnedOn && reminders.permission == .notDetermined {
                await reminders.requestPermission()
            }
            await reminders.reschedule(using: store)
        }
    }
}
