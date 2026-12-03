import Foundation

enum BoltDailyReview {
    static let enabledKey = "bolt.daily.enabled"
    private static let reportKey = "bolt.daily.latestReport"

    struct Check: Codable, Equatable, Identifiable, Sendable {
        let id: String
        let title: String
        let passed: Bool
        let nextIfFailed: String
    }

    struct Report: Codable, Equatable, Sendable {
        let date: Date
        let build: String
        let checks: [Check]
        let changedChecks: [String]
        let firstForBuild: Bool
        var passed: Int { checks.filter { $0.passed }.count }
    }

    static func latest(in defaults: UserDefaults = .standard) -> Report? {
        guard let data = defaults.data(forKey: reportKey) else { return nil }
        return try? JSONDecoder().decode(Report.self, from: data)
    }

    static func refreshIfDue(now: Date = Date(), calendar: Calendar = .current,
                             defaults: UserDefaults = .standard, force: Bool = false) -> Report? {
        guard force || (defaults.object(forKey: enabledKey) as? Bool ?? true) else { return nil }
        let metadata = Bundle.main.infoDictionary ?? [:]
        let build = (metadata["CFBundleShortVersionString"] as? String ?? "Local")
            + " (" + (metadata["CFBundleVersion"] as? String ?? "test") + ")"
        let previous = latest(in: defaults)
        if !force, let previous, previous.build == build, calendar.isDate(previous.date, inSameDayAs: now) { return nil }
        let checks = localChecks()
        let old = previous?.checks ?? []
        let changed = checks.filter { item in
            old.first(where: { $0.id == item.id }).map { $0.passed != item.passed } ?? false
        }.map { $0.title }
        let report = Report(date: now, build: build, checks: checks, changedChecks: changed,
                            firstForBuild: previous?.build != build)
        if let data = try? JSONEncoder().encode(report) { defaults.set(data, forKey: reportKey) }
        return report
    }

    static func backgroundRequestDate(now: Date = Date(), calendar: Calendar = .current,
                                      defaults: UserDefaults = .standard, hasOnlineWork: Bool) -> Date? {
        let online = hasOnlineWork ? now.addingTimeInterval(3 * 3600) : nil
        let automatic = defaults.object(forKey: enabledKey) as? Bool ?? true
        guard automatic,
              let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
              let localMorning = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: tomorrow) else { return online }
        return online.map { min($0, localMorning) } ?? localMorning
    }

    private static func localChecks() -> [Check] {
        let core = ToolCore(folder: FileManager.default.temporaryDirectory)
        let calc = BoltQuickTool.parse("Calculate: 12.5 * 2").flatMap { try? core.run($0.call) } == "25"
        let json = BoltQuickTool.parse("Format JSON: {\"one\":1}").flatMap { try? core.run($0.call) }
        let validJSON = json?.contains("\"one\"") == true
        let offline = BoltOpenWeb.url(for: "local health check", mode: .offline, includeAdultResults: true) == nil
        let normal = BoltOpenWeb.url(for: "Bolt +1", mode: .auto, includeAdultResults: false)
        let auto = normal.flatMap { URLComponents(url: $0, resolvingAgainstBaseURL: false) }?.queryItems?.first?.value == "Bolt +1"
        let media = BoltMediaSource.enteredURL("https://example.com/example.mp4").map(BoltMediaSource.isVideoFile) == true
            && BoltMediaSource.enteredURL("http://localhost/test.mp4") == nil
        return [
            .init(id: "calc", title: "Local calculation", passed: calc, nextIfFailed: "Re-run a simple calculation in Offline and inspect the local calculator result."),
            .init(id: "format", title: "JSON formatting", passed: validJSON, nextIfFailed: "Check JSON formatting with a small sample before changing the formatter."),
            .init(id: "offline", title: "Offline browser block", passed: offline, nextIfFailed: "Keep Bolt offline and review the browser entry point before routing any requests."),
            .init(id: "browser", title: "Browser query encoding", passed: auto, nextIfFailed: "Verify search punctuation and spaces locally before sending a query."),
            .init(id: "media", title: "Video link validation", passed: media, nextIfFailed: "Check a supported MP4 address and confirm local addresses are still rejected.")
        ]
    }
}
