import Foundation

struct BoltV3Catalog: Identifiable, Sendable {
    enum Route: Equatable, Sendable {
        case generalSettings, updates, dailyReview, desk, projects, studio, recipes, skills, memory, chat, browserSettings, windows, video, tools, learn
        case starter(String)
    }

    let id: String
    let title: String
    let detail: String
    let icon: String
    let route: Route

    static let work: [Self] = [
        .init(id: "space", title: "Space", detail: "Work with local notes and files.", icon: "tray.full", route: .desk),
        .init(id: "files", title: "Files", detail: "Open Bolt’s local workspace for notes and files.", icon: "doc.on.doc", route: .desk),
        .init(id: "projects", title: "Projects", detail: "Open saved projects, tasks, notes and files.", icon: "folder", route: .projects),
        .init(id: "images", title: "Images", detail: "Open Studio to generate an image.", icon: "photo.on.rectangle", route: .studio),
        .init(id: "scheduled", title: "Tasks", detail: "Open Daily Review and manage its background checks.", icon: "calendar.badge.clock", route: .dailyReview),
        .init(id: "code", title: "Code", detail: "Open the on-device workspace.", icon: "terminal", route: .desk),
        .init(id: "plugins", title: "Plugins", detail: "Browse built-in skills; integrations depend on setup.", icon: "puzzlepiece.extension", route: .skills),
        .init(id: "customize", title: "Customize", detail: "Review the personal context Bolt stores.", icon: "slider.horizontal.3", route: .memory),
        .init(id: "health", title: "Health", detail: "Start a private, manual symptom log.", icon: "heart", route: .starter("Symptom log")),
        .init(id: "finance", title: "Finance", detail: "Start a budget without linking a bank.", icon: "chart.bar", route: .starter("Budget worksheet")),
        .init(id: "sites", title: "Sites", detail: "Draft a site brief without publishing.", icon: "globe", route: .starter("Site brief")),
        .init(id: "search", title: "Search", detail: "Open Bolt Chat to choose a web or local lookup.", icon: "magnifyingglass", route: .chat),
        .init(id: "video", title: "Video download", detail: "Find a supported video with audio from a URL.", icon: "arrow.down.to.line", route: .video),
        .init(id: "tools", title: "Tool Finder", detail: "Find built-in tools and verified tool packs.", icon: "wrench.and.screwdriver", route: .tools)
    ]

    static let settings: [Self] = [
        .init(id: "updates", title: "Bolt updates", detail: "Check the public catalog for a newer Bolt build.", icon: "arrow.clockwise", route: .updates),
        .init(id: "general", title: "General", detail: "Choose appearance and chat text size.", icon: "gearshape", route: .generalSettings),
        .init(id: "wallet", title: "Wallet", detail: "Organize receipts without storing card numbers.", icon: "wallet.bifold", route: .starter("Receipt log")),
        .init(id: "usage", title: "Usage and limits", detail: "See the local model and training workspace.", icon: "gauge.with.dots.needle.50percent", route: .learn),
        .init(id: "notifications", title: "Notifications", detail: "Choose whether Bolt can announce a completed daily check.", icon: "bell", route: .dailyReview),
        .init(id: "voice", title: "Voice", detail: "Open Chat and tap the microphone to start.", icon: "waveform", route: .chat),
        .init(id: "safety", title: "Safety", detail: "Manage SafeSearch for browser searches.", icon: "shield", route: .browserSettings),
        .init(id: "security", title: "Security and login", detail: "Review a local device security checklist.", icon: "lock", route: .starter("Device security checklist")),
        .init(id: "storage", title: "Storage", detail: "Work with the files saved on this iPhone.", icon: "internaldrive", route: .desk),
        .init(id: "data", title: "Data controls", detail: "Review saved memory before changing it.", icon: "externaldrive", route: .memory),
        .init(id: "devices", title: "Devices", detail: "Open Windows pairing and connection status.", icon: "desktopcomputer", route: .windows),
        .init(id: "browser", title: "Browser", detail: "Choose whether to request filtered web results.", icon: "safari", route: .browserSettings)
    ]

    private static let searchAliases: [String: [String]] = [
        "space": ["library", "workspace"],
        "files": ["attachments", "documents", "storage"],
        "projects": ["work", "project brief"],
        "scheduled": ["schedule", "automations", "daily review", "what’s new"],
        "plugins": ["integrations", "connectors", "skills"],
        "customize": ["preferences", "personalization"],
        "voice": ["dictation", "microphone"]
    ]

    static func matches(_ item: Self, query: String) -> Bool {
        let terms = query.split(whereSeparator: { $0.isWhitespace })
        let fields = ([item.title, item.detail] + (searchAliases[item.id] ?? [])).joined(separator: " ")
        return terms.allSatisfy { fields.localizedCaseInsensitiveContains(String($0)) }
    }

    static func starter(_ title: String) -> String {
        let fields: String
        switch title {
        case "Project brief": fields = "Goal:\nSuccess criteria:\nTasks:\nNext step:"
        case "Schedule draft": fields = "Reminder:\nDate, time and time zone:\nRepeat:\nAdd to your calendar manually:"
        case "Symptom log": fields = "Date and time:\nWhat you noticed:\nDuration:\nContext:\nQuestions for a clinician:"
        case "Budget worksheet": fields = "Month:\nIncome:\nBills:\nPlanned spending:\nSavings or debt payment:"
        case "Site brief": fields = "Audience:\nPurpose:\nPages:\nContent:\nPublishing checklist:"
        case "Receipt log": fields = "Merchant:\nDate:\nAmount:\nCategory:\nReceipt location:"
        case "Notification plan": fields = "What to be notified about:\nWhen:\nSound or silent:\nSource app:"
        case "Device security checklist": fields = "Device lock enabled:\nSystem updated:\nAccounts reviewed:\nRecovery options checked:"
        default: fields = "Notes:\nNext step:"
        }
        return title + "\n\n" + fields
    }
}
