import SwiftUI
import UserNotifications

@MainActor
struct BoltDailyReviewScreen: View {
    @EnvironmentObject private var memory: BoltMemoryState
    @EnvironmentObject private var network: BoltNetwork
    @AppStorage(BoltDailyReview.enabledKey) private var automatic = true
    @AppStorage(BoltDailyReviewNotification.alertKey) private var alerts = false
    @State private var review: BoltDailyReview.Report?
    @State private var rule = ""

    private var automaticSchedule: Binding<Bool> {
        Binding(get: { automatic }, set: { enabled in
            guard enabled != automatic else { return }
            automatic = enabled
            memory.schedule(network.mode)
        })
    }

    var body: some View {
        List {
            Section("What’s new") {
                if let review {
                    LabeledContent("Last checked", value: review.date.formatted(date: .abbreviated, time: .shortened))
                    LabeledContent("Build", value: review.build)
                    Text(review.firstForBuild ? "First local report for this build."
                         : review.changedChecks.isEmpty ? "No changes found since the previous check."
                         : "Changed results: " + review.changedChecks.joined(separator: ", "))
                    LabeledContent("Checks passed", value: "\(review.passed) of \(review.checks.count)")
                    ForEach(review.checks) { check in
                        Label(check.title, systemImage: check.passed ? "checkmark.circle" : "exclamationmark.circle")
                            .foregroundStyle(check.passed ? Color.primary : .orange)
                    }
                } else {
                    Text("Bolt has not run a daily review yet.")
                }
                Button("Run local checks now", systemImage: "checklist") {
                    review = BoltDailyReview.refreshIfDue(force: true)
                }
                .accessibilityIdentifier("bolt-daily-run")
            }
            if let review, review.passed != review.checks.count {
                Section("Suggested next steps") {
                    ForEach(review.checks.filter { !$0.passed }) { check in Text(check.nextIfFailed) }
                }
            }
            Section("Daily checks and alerts") {
                Toggle("Check automatically once a day", isOn: automaticSchedule)
                    .accessibilityIdentifier("bolt-daily-enabled")
                if alerts {
                    Button("Turn off review alerts", role: .destructive) { alerts = false; rule = "Review alerts are off." }
                } else {
                    Button("Enable review alerts") {
                        Task { @MainActor in
                            do {
                                alerts = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                                rule = alerts ? "Bolt can alert when it completes a background check." : "Notifications aren’t allowed. See iPhone Settings to change that."
                            } catch {
                                rule = "Bolt couldn’t enable notifications."
                            }
                        }
                    }
                }
                if !rule.isEmpty { Text(rule).foregroundStyle(.secondary) }
                Text("Bolt checks when you open it or iOS lets it run in the background. Background timing isn’t guaranteed. Checks use no prompt text or chat history and send nothing.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Section("Not checked automatically") {
                Text("Live search, model inference, image generation, media downloads and device pairing still need their own actual tests. Bolt doesn’t install a new build or edit itself from this screen.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Daily review")
        .onAppear { review = BoltDailyReview.latest() }
    }
}

enum BoltDailyReviewNotification {
    static let alertKey = "bolt.daily.alerts"

    static func announce(_ report: BoltDailyReview.Report) async {
        guard UserDefaults.standard.bool(forKey: alertKey) else { return }
        let hour = Calendar.current.component(.hour, from: Date())
        guard (7..<22).contains(hour) else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        let content = UNMutableNotificationContent()
        content.title = "Bolt daily review"
        content.body = report.changedChecks.isEmpty
            ? "Checked this build: \(report.passed) of \(report.checks.count) local checks passed."
            : "\(report.changedChecks.count) check results changed. Open Bolt to see what’s new."
        let id = "bolt.daily." + String(Int(report.date.timeIntervalSince1970 / 86_400))
        do { try await center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) }
        catch { /* Local report remains available even when notifications are unavailable. */ }
    }
}
