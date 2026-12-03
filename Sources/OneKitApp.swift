import SwiftUI
import BackgroundTasks
import UniformTypeIdentifiers
import UIKit

private enum BoltAppearance {
    static let aqua = Color(uiColor: UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.40, green: 0.91, blue: 0.84, alpha: 1)
            : UIColor(red: 0.00, green: 0.38, blue: 0.38, alpha: 1)
    })
    static let amber = Color(red: 1.0, green: 0.78, blue: 0.47)
    static let ink = Color(red: 0.035, green: 0.065, blue: 0.09)
    static let deepTeal = Color(red: 0.045, green: 0.19, blue: 0.19)
}

@main
struct BoltApp: App {
    @StateObject private var network = BoltNetwork()
    @StateObject private var memory = BoltMemoryState()
    @Environment(\.scenePhase) private var scenePhase
    @State private var tab: BoltTab = .assistant
    @State private var workDraft = BoltTaskDraft()
    @State private var hasLoadedWorkDraft = false

    @State private var showRootDesk = false
    @AppStorage("bolt.appearance.scheme") private var appearance = BoltV3AppearanceChoice.system
    private enum BoltTab: Hashable { case home, assistant, work, toolbox }

    init() {
        BoltTemporaryWorkspace.discardInterruptedTurns()
        Storage.recoverInterruptedModelImports()
    }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                BoltV3Home(openChat: { tab = .assistant }, openDesk: { showRootDesk = true },
                           openMore: { tab = .toolbox })
                    .tabItem { Label("Home", systemImage: "house") }.tag(BoltTab.home)
                ChatScreen(openWorkspace: { showRootDesk = true }, openWork: { tab = .work })
                    .tabItem { Label("Bolt", systemImage: "bolt.fill") }.tag(BoltTab.assistant)
                BoltWorkScreen(draft: $workDraft, didLoad: $hasLoadedWorkDraft, openChat: { tab = .assistant })
                    .tabItem { Label("Work", systemImage: "briefcase") }.tag(BoltTab.work)
                BoltToolbox(openChat: { tab = .assistant })
                    .tabItem { Label("More", systemImage: "square.grid.2x2.fill") }.tag(BoltTab.toolbox)
            }
            .tint(BoltAppearance.aqua)
            .preferredColorScheme(appearance.colorScheme)
            .environmentObject(network)
            .environmentObject(memory)
            .sheet(isPresented: $showRootDesk) {
                DeskScreen(showsClose: true)
                    .environmentObject(network)
                    .environmentObject(memory)
            }
            .task(id:scenePhase) {
                if scenePhase == .background {memory.schedule(network.mode)}
                guard scenePhase == .active else {return}
                _ = BoltDailyReview.refreshIfDue()
                while !Task.isCancelled {
                    await memory.refresh(through:network)
                    do {try await Task.sleep(for:.seconds(1800))}
                    catch {break}
                }
            }
            .onChange(of:network.generation) { _,_ in memory.schedule(network.mode) }
            .onOpenURL { url in
                switch BoltLaunchDestination.parse(url) {
                case .assistant: tab = .assistant
                case .desk: showRootDesk = true
                case nil: break
                }
            }
        }
        .backgroundTask(.appRefresh(BoltMemoryState.refreshID)) {
            // A system refresh request is one-shot. Requeue before cancellable work.
            await memory.schedule(network.mode)
            if let report = BoltDailyReview.refreshIfDue() {
                await BoltDailyReviewNotification.announce(report)
            }
            await memory.refresh(through:network,limit:2)
        }
    }
}

private enum BoltAnswerOrigin {
    case local, localFallback, web, localSummary, unavailable, saved

    var label: String {
        switch self {
        case .local: "On this iPhone"
        case .localFallback: "On this iPhone · no web result"
        case .web: "Web source"
        case .localSummary: "On-device summary of web sources"
        case .unavailable: "No web result"
        case .saved: "Saved reply"
        }
    }

    var icon: String {
        switch self {
        case .local, .localFallback: "iphone"
        case .web: "globe"
        case .localSummary: "doc.text.magnifyingglass"
        case .unavailable: "wifi.slash"
        case .saved: "clock"
        }
    }
}

private struct Bubble: Identifiable {
    let id = UUID()
    let mine: Bool
    let text: String
    var trace: [ToolEvent] = []
    var sources: [BoltReference] = []
    var researchQuestion: String? = nil
    var action: BoltChatAction? = nil
    var actionPrompt = ""
    var origin: BoltAnswerOrigin? = nil

    var displayedOrigin: BoltAnswerOrigin {
        origin ?? .saved
    }
}

private enum BoltModelReplyPhase: Equatable {
    case working, stopping

    var label: String {
        switch self {
        case .working: "Loading or running the offline model…"
        case .stopping: "Stopping… Waiting for the current model step."
        }
    }
}

@MainActor
private final class ChatState: ObservableObject {
    @Published var entries: [Bubble] = [] { didSet { archiveEntries() } }
    @Published var input = ""
    @Published var busy = false
    @Published var importing = false
    @Published var hasModel = false
    @Published var modelName = "Local model"
    @Published var status = "Ready when you are."
    @Published private(set) var modelReplyPhase: BoltModelReplyPhase?
    private var recent: [(String,String)] = []
    private var task: Task<Void,Never>?
    private var voiceOwnsPrompt = false
    @Published private(set) var plainTextDraft: String?
    private var plainDraftGate = BoltRegularDraftGate()
    private var plainDraftTurn: BoltRegularDraftGate.Turn?
    private let model = LocalModel.shared

    private var history: BoltChatHistory?
    private var chatID = UUID()
    private var historyDefaults = UserDefaults.standard
    private var suppressHistoryWrite = false
    private var persistenceStart = 0
    private var ephemeralChat = false
    private let temporarySession: Bool
    @Published private(set) var savesHistory = true
    @Published var historyIssue: String?
    @Published private var pinnedHistoryIDs: [UUID] = []
    private static let pinKey = "bolt.chat.pinnedArchiveIDs"
    private static let archiveKey = "bolt.chat.activeArchive"
    private static let saveKey = "bolt.chat.saveHistory"

    private func setupHistory() {
        #if DEBUG && targetEnvironment(simulator)
        ephemeralChat = temporarySession || ProcessInfo.processInfo.arguments.contains("--bolt-ephemeral-chat")
        #endif
        guard !ephemeralChat else { return }
        #if DEBUG && targetEnvironment(simulator)
        if let value = ProcessInfo.processInfo.environment["BOLT_CHAT_TEST_NAMESPACE"], let id = UUID(uuidString: value),
           let testDefaults = UserDefaults(suiteName: "com.nickel.boltreframe.chat.test.\(id.uuidString)") {
            historyDefaults = testDefaults
        }
        #endif
        let defaults = historyDefaults
        pinnedHistoryIDs = defaults.stringArray(forKey: Self.pinKey)?.compactMap { UUID(uuidString: $0) } ?? []
        savesHistory = defaults.object(forKey: Self.saveKey) as? Bool ?? true
        do {
            var folder = try Storage.home().appendingPathComponent("ChatHistory", isDirectory: true)
            #if DEBUG && targetEnvironment(simulator)
            if let value = ProcessInfo.processInfo.environment["BOLT_CHAT_TEST_NAMESPACE"], let id = UUID(uuidString: value) {
                folder = folder.appendingPathComponent("UITest-\(id.uuidString)", isDirectory: true)
            }
            #endif
            let disk = try BoltChatHistory(folder: folder)
            history = disk
            if savesHistory, let stored = defaults.string(forKey: Self.archiveKey),
               let id = UUID(uuidString: stored), let chat = try disk.load(id) { restore(chat) }
        } catch { historyIssue = "Saved chats could not be read. Nothing was removed." }
    }

    private func archiveEntries() {
        guard !ephemeralChat, !suppressHistoryWrite, savesHistory, let history, entries.count > persistenceStart else { return }
        do {
            let records: [BoltChatHistory.Entry] = entries.dropFirst(persistenceStart).map { message in
                .init(isUser: message.mine, text: message.text, sources: message.sources.map {
                    .init(id: $0.id, title: $0.title, url: $0.url)
                })
            }
            try history.save(.init(id: chatID, updated: Date(), entries: records))
            historyDefaults.set(chatID.uuidString, forKey: Self.archiveKey)
            historyIssue = nil
        } catch { historyIssue = "Could not save this chat. Export it before closing Bolt." }
    }

    private func restore(_ session: BoltChatHistory.Session) {
        suppressHistoryWrite = true
        defer { suppressHistoryWrite = false }
        chatID = session.id
        persistenceStart = 0
        entries = session.entries.map { message in
            Bubble(mine: message.isUser, text: message.text, sources: message.sources.map {
                BoltReference(id: $0.id, title: $0.title, excerpt: "", url: $0.url)
            })
        }
        recent = []
        if let answer = session.entries.last, let question = session.entries.dropLast().last,
           !answer.isUser, question.isUser { recent = [(question.text, answer.text)] }
        input = ""
    }

    func historyPage(limit: Int) -> (rows: [BoltChatHistory.Session], hasOlder: Bool) {
        guard let history, let page = try? history.page(limit: limit) else { return ([], false) }
        return page
    }
    func pinnedChats() -> [BoltChatHistory.Session] {
        guard let history else { return [] }
        return pinnedHistoryIDs.compactMap { try? history.load($0) }
    }

    func isPinned(_ id: UUID) -> Bool { pinnedHistoryIDs.contains(id) }

    func togglePin(_ session: BoltChatHistory.Session) {
        guard !ephemeralChat, history != nil else { return }
        if isPinned(session.id) {
            pinnedHistoryIDs.removeAll { $0 == session.id }
        } else {
            pinnedHistoryIDs.insert(session.id, at: 0)
        }
        savePins()
    }

    private func savePins() {
        historyDefaults.set(pinnedHistoryIDs.map(\.uuidString), forKey: Self.pinKey)
    }

    func openChat(_ session: BoltChatHistory.Session) {
        guard !busy, !importing else { return }
        archiveEntries()
        restore(session)
        if savesHistory && !ephemeralChat { historyDefaults.set(chatID.uuidString, forKey: Self.archiveKey) }
        status = "Opened saved chat."
    }
    func setHistorySaving(_ enabled: Bool) {
        guard savesHistory != enabled else { return }
        savesHistory = enabled
        persistenceStart = entries.count
        chatID = UUID()
        if !ephemeralChat {
            historyDefaults.set(enabled, forKey: Self.saveKey)
            historyDefaults.removeObject(forKey: Self.archiveKey)
        }
    }
    func deleteSavedChat(_ session: BoltChatHistory.Session) {
        do {
            try history?.delete(session.id)
            if isPinned(session.id) {
                pinnedHistoryIDs.removeAll { $0 == session.id }
                savePins()
            }
            if session.id == chatID { newChat(archive: false) }
            historyIssue = nil
        } catch { historyIssue = "Could not delete that chat." }
    }

    init(temporarySession: Bool = false) {
        self.temporarySession = temporarySession
        if temporarySession {
            ephemeralChat = true
            savesHistory = false
        } else {
            setupHistory()
        }
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let fixture: (Int, String)? = arguments.contains("--bolt-article-offline-fixture")
            ? (3901, "Test article: coastal geology")
            : arguments.contains("--bolt-article-live-fixture") ? (12, "Public Wikipedia page 12") : nil
        if !temporarySession, let (id, title) = fixture, let url = URL(string: "https://en.wikipedia.org/?curid=\(id)") {
            entries = [Bubble(mine: false, text: "Test citation for the Wikipedia follow flow.",
                              sources: [BoltReference(id: id, title: title, excerpt: "", url: url)])]
        }
        #endif
    }

    func canAnswerWithoutModel(mode: BoltConnectionMode) -> Bool {
        BoltReleaseQuery.parse(input) != nil || BoltChatAction.match(input) != nil
            || BoltQuickTool.parse(input) != nil
            || BoltMediaSource.address(for:input) != nil
            || BoltModeGuidance.reply(input, mode:mode) != nil
            || BoltMediaGuidance.reply(to:input, previousQuestion:recent.last?.0) != nil
    }

    func send(through network: BoltNetwork, memories:[String]) {
        let question = input.trimmingCharacters(in:.whitespacesAndNewlines)
        if BoltQuickTool.parse(question) != nil {
            prompt(memories:memories,mode:network.mode)
            return
        }
        if !busy, !importing, let action = BoltChatAction.match(question) {
            input = ""
            entries.append(Bubble(mine: true, text: question))
            entries.append(Bubble(mine: false, text: action.reply, action: action, actionPrompt: question, origin:.local))
            status = "Found a tool on this iPhone."
            return
        }
        if let query = BoltReleaseQuery.parse(question) {
            release(question:question,query:query,network:network)
        } else {
            prompt(memories:memories, mode:network.mode)
        }
    }

    private func release(question:String,query:BoltReleaseQuery,network:BoltNetwork) {
        guard !busy, !importing else {return}
        input = ""
        entries.append(Bubble(mine:true,text:question))
        guard network.mode == .auto else {
            entries.append(Bubble(mine:false,text:"Offline mode is on. I can’t verify the latest release without GitHub.", origin:.unavailable))
            status = "Offline · no live verification"
            return
        }
        let requestGeneration = network.generation
        busy = true
        status = "Checking the public GitHub release…"
        task = Task {
            defer {busy = false;task = nil}
            do {
                let release = try await network.latestPublicRelease(query)
                try Task.checkCancellation()
                guard network.generation == requestGeneration else {throw CancellationError()}
                let name = "\(query.owner)/\(query.repo)"
                let reference = BoltReference(id:0,title:"Official GitHub release",excerpt:"",url:release.page)
                entries.append(Bubble(mine:false,text:"The latest stable public release for \(name) is \(release.tag), published \(release.day) (UTC). [1]",sources:[reference], origin:.web))
                status = "Verified public GitHub release"
            } catch is CancellationError {
                let restored = BoltSearchDraft.recover(question:question, existingDraft:input)
                if let restored { input = restored }
                let hint = restored == nil ? "Your newer draft was kept." : "Your question is back in the message box."
                entries.append(Bubble(mine:false,text:"Release check stopped. No web result was used. " + hint, origin:.unavailable))
                status = "Release check stopped. Nothing will restart automatically."
            } catch {
                entries.append(Bubble(mine:false,text:BoltReleaseError.unverified.localizedDescription, origin:.unavailable))
                status = "No verified release"
            }
        }
    }

    func research(through network: BoltNetwork) {
        let question = input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !busy, !importing, !question.isEmpty, question.count <= 350 else { return }
        guard network.mode == .auto else {
            status = "Offline is on. Select Auto to search."
            return
        }
        if let query = BoltReleaseQuery.parse(question) {
            release(question:question,query:query,network:network)
            return
        }
        let requestGeneration = network.generation
        entries.append(Bubble(mine:true,text:question))
        input = ""
        busy = true
        status = "Checking Wikipedia…"
        task = Task {
            defer { busy = false; task = nil }
            do {
                var sources: [BoltReference] = []
                var unavailable = false
                do { sources = try await BoltReferenceSearch.lookup(question,through:network) }
                catch is CancellationError { throw CancellationError() }
                catch { unavailable = true }
                try Task.checkCancellation()
                guard network.mode == .auto, network.generation == requestGeneration else { throw CancellationError() }
                let notice = unavailable ? "Internet unavailable or Wikipedia couldn’t be reached."
                    : "No matching Wikipedia sources."
                if sources.isEmpty {
                    guard let active = try Storage.activeModel() else {
                        entries.append(Bubble(mine:false,text:notice + " Try Search again later, or use Send for a local answer if a model is available.", origin:.unavailable))
                        status = "No verified source"
                        return
                    }
                    let reply = try await model.unsourcedResearch(question,file:active)
                    try Task.checkCancellation()
                    guard network.mode == .auto, network.generation == requestGeneration else { throw CancellationError() }
                    entries.append(Bubble(mine:false,text:notice + " Answered on this iPhone.\n\n" + reply, origin:.localFallback))
                    status = "Local answer · no web result"
                } else {
                    let first = sources[0]
                    let excerpt = first.excerpt.count > 320 ? String(first.excerpt.prefix(320)) + "…" : first.excerpt
                    entries.append(Bubble(mine:false,text:"From Wikipedia: \(first.title) [1]\n\n\(excerpt)",
                                          sources:sources,researchQuestion:question, origin:.web))
                    status = "Online references · source excerpt ready"
                }
            } catch is CancellationError {
                let restored = BoltSearchDraft.recover(question:question, existingDraft:input)
                if let restored { input = restored }
                let hint = restored == nil ? "Your newer draft was kept." : "Your question is back in the message box."
                entries.append(Bubble(mine:false,text:"Search stopped. No web result was used. " + hint, origin:.unavailable))
                status = "Search stopped. Nothing will restart automatically."
            }
            catch { status = error.localizedDescription }
        }
    }

    func summarize(_ item: Bubble) {
        guard let question = item.researchQuestion, !item.sources.isEmpty, !busy, !importing, hasModel else {return}
        let evidence = item.sources
        let started = Date()
        busy = true
        status = "Summarizing fetched sources on this iPhone…"
        task = Task {
            defer {busy = false; task = nil}
            do {
                guard let active = try Storage.activeModel() else {throw OneKitError.message("Model not available.")}
                let text = try await model.sourceAnswer(question,file:active,sources:evidence)
                try Task.checkCancellation()
                let seconds = Date().timeIntervalSince(started)
                entries.append(Bubble(mine:false,text:"Local summary of the fetched sources:\n\n"+text,sources:evidence, origin:.localSummary))
                status = String(format:"Local summary · %.0f s", seconds)
            } catch is CancellationError {status = "Summary stopped."}
            catch {status = error.localizedDescription}
        }
    }

    func refresh() {
        let active = try? Storage.activeModel()
        hasModel = active != nil
        modelName = active?.lastPathComponent == Storage.packedModelFileName ? "BoltCore · 35 tools" : "Local model"
    }
    func cancelVoiceTurn() { if voiceOwnsPrompt { cancel() } }

    private func temporaryWorkspaceRoot() -> URL? {
        guard temporarySession else { return nil }
        return BoltTemporaryWorkspace.newRoot()
    }

    private func toolWorkspace(disposable: URL?) throws -> URL {
        guard let disposable else { return try Storage.workspace() }
        let workspace = disposable.appendingPathComponent("ImportedText", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        return workspace
    }

    func prompt(_ replacement: String? = nil,memories:[String]=[], mode: BoltConnectionMode, voiceFinished: (@MainActor (String?) -> Void)? = nil) {
        let text = (replacement ?? input).trimmingCharacters(in:.whitespacesAndNewlines)
        guard !busy, !importing, !text.isEmpty else { voiceFinished?(nil); return }
        guard text.count <= 850 else { status = "Keep this first version to 850 characters per request."; voiceFinished?(nil); return }
        if let guidance = BoltModeGuidance.reply(text, mode: mode)
            ?? BoltMediaGuidance.reply(to: text, previousQuestion: recent.last?.0) {
            if voiceFinished == nil { input = "" }
            entries.append(Bubble(mine:true,text:text))
            entries.append(Bubble(mine:false,text:guidance, origin:.local))
            recent = [(text,guidance)]
            status = "On-device guidance · no tool ran"
            voiceFinished?(guidance)
            return
        }
        if let quick = BoltQuickTool.parse(text) {
            if voiceFinished == nil { input = "" }
            entries.append(Bubble(mine:true,text:text))
            let result: String
            let success: Bool
            do {
                let disposable = temporaryWorkspaceRoot()
                defer { if let disposable { try? FileManager.default.removeItem(at: disposable) } }
                let workspace = try toolWorkspace(disposable: disposable)
                result = try ToolCore(folder:workspace).run(quick.call)
                success = true
            } catch {
                result = error.localizedDescription
                success = false
            }
            let event = ToolEvent(name:quick.call.tool,output:result,success:success)
            entries.append(Bubble(mine:false,text:result,trace:[event], origin:.local))
            recent = [(text,result)]
            status = success ? "Ran one on-device tool" : "On-device tool could not run"
            voiceFinished?(result)
            return
        }
        guard hasModel else { voiceFinished?(nil); return }
        if voiceFinished == nil { input = "" }
        entries.append(Bubble(mine:true,text:text))
        busy = true
        modelReplyPhase = .working
        status = BoltModelReplyPhase.working.label
        let context = recent
        let recall = savesHistory ? (history?.relevant(to: text, excluding: chatID) ?? []) : []
        let recallContext = temporarySession ? [] : Array((memories + recall).prefix(2))
        voiceOwnsPrompt = voiceFinished != nil
        task = Task {
            var spokenReply: String?
            defer {
                modelReplyPhase = nil
                busy = false; task = nil; voiceOwnsPrompt = false
                voiceFinished?(spokenReply)
            }
            do {
                guard let active=try Storage.activeModel() else { throw OneKitError.message("Model not available.") }
                let disposable = temporaryWorkspaceRoot()
                defer { if let disposable { try? FileManager.default.removeItem(at: disposable) } }
                let workspace = try toolWorkspace(disposable: disposable)
                let reply = try await model.answer(text,file:active,workspace:workspace,prior:context,memories:recallContext)
                try Task.checkCancellation()
                entries.append(Bubble(mine:false,text:reply.text,trace:reply.trace, origin:.local))
                recent = [(text,reply.text)]
                spokenReply = reply.text
                status = reply.embeddedToolCount.map { "On-device reply · \($0) bundled tools · \(reply.trace.count) used" }
                    ?? "On-device reply · \(reply.trace.count) tool calls"
            } catch is CancellationError { status = "Stopped." }
            catch {
                if Task.isCancelled { status = "Stopped." }
                else { status = error.localizedDescription }
            }
        }
    }
    func sendOfflinePlainText(through network: BoltNetwork) {
        let question = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !temporarySession, network.mode == .offline, !busy, !importing, !question.isEmpty else { return }
        guard hasModel else { status = "Import an offline model to use plain chat."; return }
        guard question.utf8.count <= BoltRegularTextOnlyPolicy.maximumInputBytes else {
            status = "Offline plain chat accepts up to 850 UTF-8 bytes."
            return
        }
        guard let turn = plainDraftGate.begin(.regularTextNoTools) else { return }
        plainDraftTurn = turn
        plainTextDraft = nil
        let generation = network.generation
        let pipe = AsyncStream<String>.makeStream(bufferingPolicy: .bufferingNewest(1))
        let continuation = pipe.continuation
        let stream = pipe.stream
        input = ""
        entries.append(Bubble(mine:true,text:question))
        busy = true
        modelReplyPhase = .working
        status = "Generating offline plain chat…"
        task = Task {
            let consumer = Task { [weak self, weak network] in
                for await partial in stream {
                    guard !Task.isCancelled, let self, let network,
                          network.mode == .offline, network.generation == generation else { break }
                    if self.plainDraftGate.accept(partial, for: turn) {
                        self.plainTextDraft = self.plainDraftGate.text
                    }
                }
            }
            defer {
                continuation.finish()
                consumer.cancel()
                clearPlainDraft(turn)
                modelReplyPhase = nil
                busy = false
                task = nil
            }
            do {
                guard let active = try Storage.activeModel() else { throw OneKitError.message("Model not available.") }
                let reply = try await model.answerRegularTextOnly(question, file: active) { partial in
                    continuation.yield(partial)
                }
                try Task.checkCancellation()
                guard network.mode == .offline, network.generation == generation,
                      plainDraftGate.retire(turn) else { throw CancellationError() }
                plainDraftTurn = nil
                plainTextDraft = nil
                entries.append(Bubble(mine:false,text:reply.text, origin:.local))
                status = "Offline plain reply · no tools or memory used"
            } catch is CancellationError { status = "Stopped." }
            catch { status = Task.isCancelled ? "Stopped." : error.localizedDescription }
        }
    }

    func cancelPlainTextTurn() {
        if plainDraftTurn != nil { cancel() }
    }

    private func clearPlainDraft(_ turn: BoltRegularDraftGate.Turn) {
        guard plainDraftTurn == turn else { return }
        plainDraftGate.retire(turn)
        plainDraftTurn = nil
        plainTextDraft = nil
    }

    private struct CheckFixture: Decodable {
        let tool:String
        let args:[String:String]
        let expected:String
    }
    func checkModel(full:Bool) {
        guard hasModel,!busy,!importing else {return}
        busy=true;status="Testing the on-device model…"
        task=Task {
            defer {busy=false;task=nil}
            do {
                guard let active=try Storage.activeModel(),
                      let source=Bundle.main.url(forResource:"model-tool-fixtures",withExtension:"json") else {
                    throw OneKitError.message("Model or test fixtures not available.")
                }
                let root=FileManager.default.temporaryDirectory.appendingPathComponent("OneKitCheck-"+UUID().uuidString)
                let work=root.appendingPathComponent("ImportedText",isDirectory:true)
                defer {try? FileManager.default.removeItem(at:root)}
                try FileManager.default.createDirectory(at:work,withIntermediateDirectories:true)
                try Data("Valve label: east service inlet.\nCheck fixture after valve placement.\n".utf8)
                    .write(to:work.appendingPathComponent("pump-room-demo.txt"))
                try ToolCore(folder:work).desk.saveFromUser("Pump memo","Use chalk.")
                let all=try JSONDecoder().decode([CheckFixture].self,from:Data(contentsOf:source))
                let cases=full ? all : all.filter {["calculate","convert_units","desk_run_program"].contains($0.tool)}
                var lines:[String]=[]
                var traces:[ToolEvent]=[]
                for (index,fixture) in cases.enumerated() {
                    try Task.checkCancellation()
                    status="Test \(index+1) of \(cases.count): \(fixture.tool)"
                    let json=try JSONSerialization.data(withJSONObject:fixture.args,options:[.sortedKeys,.withoutEscapingSlashes])
                    let prompt="Call the \(fixture.tool) tool with exactly these string arguments: \(String(decoding:json,as:UTF8.self)). Use its tool result to answer."
                    do {
                        let answer=try await model.answer(prompt,file:active,workspace:work,prior:[])
                        let match=answer.trace.first?.name==fixture.tool && answer.trace.first?.success==true
                            && answer.trace.first?.output.contains(fixture.expected)==true
                        lines.append((match ? "PASS " : "FAIL ")+fixture.tool)
                        traces+=Array(answer.trace.prefix(1))
                    } catch is CancellationError {
                        throw CancellationError()
                    } catch {
                        lines.append("FAIL "+fixture.tool+": "+error.localizedDescription)
                    }
                }
                let passes=lines.filter{$0.hasPrefix("PASS ")}.count
                entries.append(Bubble(mine:false,text:"\(passes) of \(cases.count) passed.\n"+lines.joined(separator:"\n"),trace:traces, origin:.local))
                status="Local check complete."
            } catch is CancellationError {status="Test stopped."}
            catch {status=error.localizedDescription}
        }
    }
    func cancel() {
        guard let task else { return }
        if let turn = plainDraftTurn { clearPlainDraft(turn) }
        if modelReplyPhase != nil {
            modelReplyPhase = .stopping
            status = BoltModelReplyPhase.stopping.label
        }
        task.cancel()
    }
    func memoryWarning() {
        cancel()
        status = "iOS requested memory back. The model will reload on your next message."
        Task { await model.unload() }
    }
    func imported(_ urls: [URL], modelFile: Bool) {
        guard !busy,!importing else { return }
        importing = true
        status = modelFile ? "Preparing the offline model and tools. Keep Bolt open." : "Copying approved text files…"
        Task {
            defer { importing=false;refresh() }
            do {
                if modelFile, let file=urls.first {
                    await model.unload()
                    try await Task.detached(priority:.userInitiated) { try Storage.importModel(file) }.value
                    status = "Model imported. It will load on your first message."
                    recent = []
                } else if !modelFile {
                    let n = try await Task.detached(priority:.userInitiated) { try Storage.importText(urls) }.value
                    status = "\(n) text files copied. Originals were not changed."
                }
            } catch { status = error.localizedDescription }
        }
    }
    func sample() {
        do { try Storage.loadSample();status = "Sample added. Try searching for “east service inlet”." }
        catch { status = error.localizedDescription }
    }
    func newChat(archive: Bool = true) {
        guard !busy, !importing else { return }
        if archive { archiveEntries() }
        chatID = UUID()
        if !ephemeralChat { historyDefaults.removeObject(forKey: Self.archiveKey) }
        persistenceStart = 0
        entries = []; recent = []; input = ""; status = "New chat."
    }
}

struct ChatScreen: View {
    private let openWorkspace: () -> Void
    private let openWork: (() -> Void)?

    init(openWorkspace: @escaping () -> Void = {}, openWork: (() -> Void)? = nil) {
        self.openWorkspace = openWorkspace
        self.openWork = openWork
    }
    @AppStorage("bolt.chat.largeText") private var largeChatText = BoltCandidateDefaults.largeChatText
    @AppStorage("bolt.search.includeAdultResults") private var includeAdultWebResults = false
    @Environment(\.openURL) private var openWebURL
    @EnvironmentObject private var memory:BoltMemoryState
    @EnvironmentObject private var network: BoltNetwork
    @StateObject private var state = ChatState()
    @StateObject private var voice = BoltHandsFreeVoice()
    @Environment(\.scenePhase) private var voiceScene
    @State private var voiceScreenVisible = false
    @FocusState private var composing: Bool
    @State private var showChatHistory = false
    @State private var showTemporaryChat = false
    @State private var confirmOfflinePlainText = false
    private enum WorkRoute: Hashable { case projects, plugins }
    @State private var workRoute: WorkRoute?
    private struct ActionPresentation: Identifiable {
        let id = UUID()
        let action: BoltChatAction
        let prompt: String
    }
    @State private var chatAction: ActionPresentation?
    @State private var historyLimit = 8
    @State private var pendingHistoryDelete: BoltChatHistory.Session?
    @State private var showDeleteChatConfirmation = false
    @State private var chatExport: ChatExportDraft?
    @State private var showVoiceCorrection = false
    @State private var correctionDraft = ""
    @State private var showPicker = false
    @State private var modelPicker = true
    @State private var showTools = false
    private struct MediaRequest: Identifiable { let id=UUID(); let url:URL? }
    @State private var mediaRequest: MediaRequest?
    @State private var showDesk = false
    @State private var showRecipes = false
    private let accent = BoltV4Palette.accent

    var body: some View {
        NavigationStack {
            VStack(alignment:.leading,spacing:12) {
                Rectangle().fill(BoltV4Palette.border).frame(height: 1).accessibilityHidden(true)
                if state.modelReplyPhase == .working {
                    Label("Local intelligence", systemImage: "checkmark.shield.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(BoltV4Palette.success)
                        .padding(.horizontal, 18)
                        .accessibilityIdentifier("bolt-v4-local-inference")
                }
                secondaryChatActions
                GeometryReader { viewport in
                    ScrollViewReader { proxy in
                        ScrollView {
                            VStack(alignment: .leading, spacing: 15) {
                                // Status can grow with Dynamic Type; it belongs inside the
                                // scroller instead of reducing the transcript's viewport.
                                banner
                                if state.entries.isEmpty {
                                    intro
                                }
                                ForEach(state.entries) { item in
                                    message(item)
                                }
                                if let partial = state.plainTextDraft {
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text("Offline reply in progress").font(.caption)
                                        Text(partial).fixedSize(horizontal: false, vertical: true)
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(12)
                                    .background(BoltV4Palette.surface, in: RoundedRectangle(cornerRadius: 12))
                                    .accessibilityIdentifier("bolt-offline-plain-transient")
                                }
                                if state.busy { ProgressView(state.modelReplyPhase?.label ?? "Generating on this iPhone").tint(accent) }
                                if let issue = state.historyIssue { Label(issue, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.orange) }
                                Color.clear.frame(height: 1).id("latest")
                            }
                            .frame(width: max(0, viewport.size.width - 36), alignment: .leading)
                            .frame(width: viewport.size.width)
                        }
                        .accessibilityIdentifier("bolt-chat-transcript")
                        .scrollBounceBehavior(.always, axes: .vertical)
                        .scrollDismissesKeyboard(.interactively)
                        .onChange(of: state.entries.count) { _, _ in proxy.scrollTo("latest", anchor: .bottom) }
                        .onChange(of:state.plainTextDraft != nil) { _, visible in
                            if visible { proxy.scrollTo("latest", anchor: .bottom) }
                        }
                    }
                }
                HStack {
                    Text(voice.status).font(.caption).foregroundStyle(.secondary)
                        .accessibilityIdentifier("bolt-voice-status")
                    Spacer()
                    Button("Save correction", systemImage: "bookmark") {
                        voice.stop()
                        state.cancelVoiceTurn()
                        correctionDraft = ""
                        showVoiceCorrection = true
                    }
                    .font(.caption)
                    .accessibilityIdentifier("bolt-save-voice-correction")
                }
                .padding(.horizontal,18)
                connectionModeBar
                workComposerBar
                composer
                Text("Private by design · Powered by open technology")
                    .font(.caption2)
                    .foregroundStyle(BoltV4Palette.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.horizontal, 18)
            }
            .background(BoltV4Palette.background.ignoresSafeArea())
            .navigationTitle("Bolt v4")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(BoltV4Palette.background, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { composing = false; historyLimit = 8; showChatHistory = true } label: {
                        Image(systemName: "sidebar.left")
                    }
                    .accessibilityLabel("Chat history")
                    .accessibilityIdentifier("bolt-chat-history")
                }
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 5) {
                        Image(systemName: "bolt.fill").foregroundStyle(accent).accessibilityHidden(true)
                        Text("Bolt v4").font(.headline).foregroundStyle(BoltV4Palette.primary)
                    }
                    .accessibilityAddTraits(.isHeader)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        composing = false
                        voice.stop()
                        state.cancelVoiceTurn()
                        state.newChat()
                    } label: {
                        Image(systemName: "square.and.pencil")
                    }
                    .accessibilityLabel("New conversation")
                    .accessibilityIdentifier("bolt-v4-new-conversation")
                    .disabled(state.busy || state.importing)
                }
            }
            .navigationDestination(item: $workRoute) { route in
                switch route {
                case .projects:
                    BoltProjectsScreen(navigationTitle: "Project brief")
                        .navigationBarTitleDisplayMode(.inline)
                case .plugins:
                    BoltSkillsScreen()
                }
            }
        }
        .tint(accent)
        .sheet(item:$mediaRequest) { request in BoltVideoSaveScreen(initialURL:request.url) }
        .fileImporter(isPresented:$showPicker,allowedContentTypes:modelPicker ? [UTType(filenameExtension:"gguf") ?? .data] : [.item],allowsMultipleSelection:!modelPicker) { result in
            switch result {
            case .success(let urls): state.imported(urls,modelFile:modelPicker)
            case .failure(let error): state.status=error.localizedDescription
            }
        }
        .sheet(item: $chatExport) { draft in
            BoltChatExportView(document: draft.document)
        }
        .sheet(item: $chatAction) { request in
            switch request.action {
            case .imageStudio: BoltImageStudioView(prompt: request.prompt)
            case .toolFinder: BoltToolFinder(fetchSuggestedPack: request.prompt.lowercased().contains("quick text tools"))
            }
        }
        .sheet(isPresented: $showChatHistory) { historySheet }
        .sheet(isPresented: $showTemporaryChat) { BoltTemporaryChatScreen() }
        .confirmationDialog("Send one offline plain chat message?", isPresented: $confirmOfflinePlainText, titleVisibility: .visible) {
            Button("Send this message as offline plain chat") {
                guard !voice.active, voiceScene == .active, voiceScreenVisible else { return }
                composing = false
                state.sendOfflinePlainText(through: network)
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Uses only this question and the local model. No tools, saved memory, earlier messages, or internet. Partial text isn’t saved. The question and final reply follow your regular chat history setting.")
        }
        .sheet(isPresented:$showTools) { toolsSheet }
        .sheet(isPresented:$showDesk) { DeskScreen(showsClose: true) }
        .sheet(isPresented:$showRecipes) { RecipeScreen() }
        .sheet(isPresented:$showVoiceCorrection) {
            NavigationStack {
                Form {
                    Section {
                        TextField("What should Bolt remember?", text:$correctionDraft, axis:.vertical)
                            .lineLimit(3...6)
                            .accessibilityIdentifier("bolt-voice-correction-text")
                    } footer: {
                        Text("Only the text you save is remembered. It stays in Memory on this iPhone and can help with future calls.")
                    }
                    if let problem=memory.problem { Text(problem).foregroundStyle(.orange) }
                }
                .navigationTitle("Voice memory")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement:.cancellationAction) {
                        Button("Cancel") { showVoiceCorrection = false }
                    }
                    ToolbarItem(placement:.confirmationAction) {
                        Button("Save") {
                            if memory.change({ try $0.remember(correctionDraft, now:Date()) }) {
                                correctionDraft = ""
                                showVoiceCorrection = false
                            }
                        }
                        .disabled(correctionDraft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("bolt-confirm-voice-correction")
                    }
                }
            }
        }
        .onAppear { voiceScreenVisible = true; state.refresh() }
        .onDisappear {
            voiceScreenVisible = false; voice.stop(); state.cancelVoiceTurn(); state.cancelPlainTextTurn()
            confirmOfflinePlainText = false
        }
        .onChange(of:network.generation) { _,_ in state.cancelPlainTextTurn() }
        .onChange(of:voiceScene) { _, scene in
            if scene == .background { voice.stop(); state.cancelVoiceTurn(); state.cancelPlainTextTurn() }
            else if scene == .inactive { voice.becameInactive() }
        }
        .onChange(of:voice.active) { _, enabled in if !enabled { state.cancelVoiceTurn() } }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didReceiveMemoryWarningNotification)) { _ in
            voice.stop(); state.cancelVoiceTurn(); state.memoryWarning()
        }
    }

    private var secondaryChatActions: some View {
        HStack(spacing: 14) {
            Spacer(minLength: 0)
            Button {
                composing = false
                voice.stop()
                state.cancelVoiceTurn()
                showTemporaryChat = true
            } label: {
                Text("Temporary").font(.subheadline.weight(.semibold))
            }
            .accessibilityLabel("Temporary Chat")
            .accessibilityIdentifier("bolt-temporary-chat")
            .disabled(state.busy || state.importing)
            Button(action: startChatExport) { Image(systemName: "square.and.arrow.up") }
                .accessibilityLabel("Export chat")
                .accessibilityIdentifier("bolt-export-chat")
                .disabled(state.entries.isEmpty || state.busy)
            Menu {
                Button(network.mode == .auto ? "Switch to Offline" : "Switch to Auto",
                       systemImage:network.mode == .auto ? "wifi.slash" : "wifi") {
                    network.set(network.mode == .auto ? .offline : .auto)
                }
                .accessibilityIdentifier("bolt-setup-connection-toggle")
                Button("Offline plain chat for this message", systemImage: "text.bubble") {
                    confirmOfflinePlainText = true
                }
                .accessibilityIdentifier("bolt-offline-plain-choice")
                .disabled(network.mode != .offline || state.busy || state.importing || voice.active || !state.hasModel
                          || state.input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                Button("Import model",systemImage:"cpu") { openPicker(true) }
                Button("Import text files",systemImage:"doc.on.doc") { openPicker(false) }
                Button("Add sample file",systemImage:"folder.badge.plus",action:state.sample)
                Button("Virtual desk",systemImage:"terminal") { showDesk=true }
                Button("Tool recipes",systemImage:"tray.and.arrow.down") {showRecipes=true}
                Button("Quick model check",systemImage:"checkmark.circle") {state.checkModel(full:false)}
                    .disabled(!state.hasModel || state.busy || state.importing)
                Button("Test all 35 tools",systemImage:"list.bullet.clipboard") {state.checkModel(full:true)}
                    .disabled(!state.hasModel || state.busy || state.importing)
                Button("See tool list",systemImage:"wrench.and.screwdriver") { showTools=true }
                Button("Export chat", systemImage: "square.and.arrow.up", action: startChatExport)
                    .disabled(state.entries.isEmpty || state.busy)
                Button("New chat",systemImage:"square.and.pencil") { state.newChat() }
            } label: { Image(systemName:"ellipsis.circle") }
            .accessibilityLabel("Tools and setup")
            .accessibilityIdentifier("bolt-setup-menu")
        }
        .padding(.horizontal, 18)
    }

    private var banner: some View {
        VStack(alignment: .leading, spacing: 8) {
        HStack(alignment:.top,spacing:11) {
            Image(systemName:state.hasModel ? "checkmark.shield.fill" : "cpu")
                .font(.title2).foregroundStyle(accent).accessibilityHidden(true)
            VStack(alignment:.leading,spacing:4) {
                Text(state.hasModel ? state.modelName : "Add your offline model")
                    .font(.headline)
                Label(network.mode == .auto ? "Auto: web on request" : "Offline: web off",
                      systemImage: network.mode == .auto ? "globe" : "wifi.slash")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(network.mode == .auto ? accent : BoltAppearance.amber)
                Text(state.status)
                    .font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("bolt-status")
            }
            Spacer()
            if state.importing { ProgressView().tint(accent).accessibilityLabel("Copying files") }
        }
        .padding(15)
        .background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:18))
        .overlay {
            RoundedRectangle(cornerRadius: 18)
                .strokeBorder(accent.opacity(0.17), lineWidth: 1)
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }
        .padding(.horizontal,18)
        .accessibilityElement(children:.combine)
        .accessibilityIdentifier("bolt-status-card")
            HStack(spacing: 8) {
                Button(network.mode == .auto ? "Switch to Offline" : "Switch to Auto",
                       systemImage: network.mode == .auto ? "wifi.slash" : "wifi") {
                    network.set(network.mode == .auto ? .offline : .auto)
                }
                .accessibilityIdentifier("bolt-connection-toggle")
                if let openWork {
                    Button("Open Work", systemImage: "briefcase") {
                        composing = false
                        openWork()
                    }
                    .accessibilityIdentifier("bolt-open-work-mode")
                }
            }
            .font(.footnote)
            .buttonStyle(.bordered)
            .padding(.horizontal,18)
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 16) {
            BoltV4Welcome { suggestion in
                guard !state.busy, !state.importing, !voice.active else { return }
                let draft = state.input.trimmingCharacters(in: .whitespacesAndNewlines)
                if draft.isEmpty {
                    state.input = suggestion.draft
                } else if draft != suggestion.draft {
                    state.input += "\n\n" + suggestion.draft
                }
                composing = true
            }
            Label("BOLT WORKSPACE", systemImage: "bolt.circle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
            Text("What should we work on?")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .fixedSize(horizontal: false, vertical: true)
            Text("Talk it through, check a public source, or use your notes and tools in Desk.")
                .font(.body).foregroundStyle(.secondary)
            Divider()
            Button("Open Virtual Desk", systemImage: "terminal", action: openWorkspace)
                .tint(accent).buttonStyle(.borderedProminent).controlSize(.large)
                .accessibilityIdentifier("bolt-open-desk")
            ViewThatFits(in: .horizontal) {
                HStack { quickAction(.imageStudio); quickAction(.toolFinder) }
                VStack(alignment: .leading) { quickAction(.imageStudio); quickAction(.toolFinder) }
            }
            if state.hasModel {
                Button("Start a voice conversation", systemImage: "waveform", action: toggleVoice)
                    .buttonStyle(.bordered).controlSize(.large)
                    .disabled(voice.active || state.busy || state.importing)
            } else {
                Button("Import a model from Files", systemImage: "square.and.arrow.down") { openPicker(true) }
                    .buttonStyle(.bordered).controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(22)
        .background(
            LinearGradient(colors: [accent.opacity(0.16), .white.opacity(0.04)],
                           startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 26)
        )
        .overlay {
            RoundedRectangle(cornerRadius: 26)
                .strokeBorder(.white.opacity(0.10))
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var workComposerBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                Button("Projects", systemImage: "folder") {
                    composing = false
                    workRoute = .projects
                }
                .accessibilityIdentifier("bolt-work-projects")
                Button("Files", systemImage: "doc.on.doc") {
                    composing = false
                    openWorkspace()
                }
                .accessibilityIdentifier("bolt-work-files")
                Button("Plugins", systemImage: "puzzlepiece.extension") {
                    composing = false
                    workRoute = .plugins
                }
                .accessibilityIdentifier("bolt-work-plugins")
            }
            .buttonStyle(.bordered)
            .padding(.horizontal, 18)
        }
        .scrollIndicators(.hidden)
        .fixedSize(horizontal: false, vertical: true)
    }

    private func quickAction(_ action: BoltChatAction, prompt: String = "") -> some View {
        Button(action.title, systemImage: action.icon) {
            composing = false
            chatAction = ActionPresentation(action: action, prompt: prompt)
        }
        .buttonStyle(.bordered)
        .tint(action == .imageStudio ? .mint : .cyan)
    }

    private func message(_ item: Bubble) -> some View {
        VStack(alignment:item.mine ? .trailing : .leading,spacing:8) {
            Label(item.mine ? "You" : "Bolt", systemImage: item.mine ? "person.circle" : "bolt.circle.fill").font(.caption.weight(.semibold)).foregroundStyle(item.mine ? Color.secondary : accent)
            if !item.mine {
                Label(item.displayedOrigin.label, systemImage:item.displayedOrigin.icon)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("bolt-answer-origin")
            }
            Text(item.text).font(largeChatText ? .title3 : .body).textSelection(.enabled).frame(maxWidth:.infinity,alignment:item.mine ? .trailing : .leading)
            ForEach(Array(item.sources.enumerated()),id:\.element.id) { number, source in
                Link(destination:source.url) {
                    Label("[\(number + 1)] " + source.title,systemImage:"arrow.up.right.square")
                }
                .font(.caption).foregroundStyle(accent).disabled(network.mode == .offline)
                if let pageID = source.articlePageID {
                    let following = memory.value?.beginArticleCheck(pageID) != nil
                    Button(following ? "Following article" : "Follow article", systemImage: following ? "checkmark" : "bookmark") {
                        guard memory.change({ try $0.followArticle(pageID, title: source.title, at: Date()) }) else { return }
                        memory.schedule(network.mode)
                        Task { await memory.refreshArticle(pageID, through: network) }
                    }
                    .font(.caption).disabled(following)
                    .accessibilityIdentifier("bolt-wiki-follow-\(pageID)")
                }
            }
            if let action = item.action { quickAction(action, prompt: item.actionPrompt) }
            if item.researchQuestion != nil {
                Button("Summarize sources locally",systemImage:"text.alignleft") { state.summarize(item) }
                    .font(.caption)
                    .disabled(state.busy || !state.hasModel)
            }
            ForEach(item.trace) { event in
                DisclosureGroup {
                    Text(event.output).font(.footnote.monospaced()).textSelection(.enabled)
                        .frame(maxWidth:.infinity,alignment:.leading)
                } label: {
                    Label(event.name,systemImage:event.success ? "checkmark.circle" : "exclamationmark.circle")
                }
                .font(.caption).foregroundStyle(accent)
            }
        }
        .padding(14)
        .background(item.mine ? accent.opacity(0.13) : Color.primary.opacity(0.08),
                    in:RoundedRectangle(cornerRadius:19))
        .padding(.leading,item.mine ? 32 : 0)
        .padding(.trailing,item.mine ? 0 : 24)
    }

    private func toggleVoice() {
        if voice.active { voice.stop(); state.cancelVoiceTurn(); return }
        let state = self.state
        let voice = self.voice
        let memory = self.memory
        let network = self.network
        Task { @MainActor in
            guard voiceScreenVisible, voiceScene == .active else { return }
            await voice.start { [weak voice, weak state, weak memory] text in
                guard let voice, let state else { return }
                // Voice responses stay local, including an explicit read of the current mode.
                state.prompt(text, memories: memory?.value?.relevant(to:text).map(\.text) ?? [], mode: network.mode) { [weak voice] reply in
                    voice?.respond(reply)
                }
            }
        }
    }

    private var connectionModeBar: some View {
        VStack(alignment:.leading,spacing:5) {
            HStack(spacing:8) {
                connectionChoice(.auto, title:"Auto", icon:"globe", id:"bolt-mode-online")
                connectionChoice(.offline, title:"Offline", icon:"wifi.slash", id:"bolt-mode-offline")
            }
            HStack(alignment:.center,spacing:8) {
                Text(network.mode == .auto ? "Auto is on. Send stays local unless you ask for a GitHub release."
                     : "Offline is on. No internet requests.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal:false, vertical:true)
                    .accessibilityIdentifier("bolt-mode-current")
                    .frame(maxWidth:.infinity,alignment:.leading)
                wikipediaButton
                openWebMenu
            }
            if state.status == "Checking Wikipedia…" || state.status == "Checking the public GitHub release…" {
                Text(state.status).font(.caption)
                    .accessibilityIdentifier("bolt-active-search-status")
            }
        }
        .padding(.horizontal,18)
    }

    private func connectionChoice(_ mode: BoltConnectionMode, title: String, icon: String, id: String) -> some View {
        let selected = network.mode == mode
        return Button { network.set(mode) } label: {
            Label(title, systemImage: selected ? "checkmark.circle.fill" : icon)
                .font(.subheadline.weight(selected ? .bold : .medium))
                .frame(maxWidth:.infinity,minHeight:44)
                .background(selected ? accent.opacity(0.19) : Color.primary.opacity(0.07),
                            in:RoundedRectangle(cornerRadius:11))
                .overlay {
                    RoundedRectangle(cornerRadius:11).stroke(selected ? accent : Color.primary.opacity(0.13), lineWidth:1)
                }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private var wikipediaButton: some View {
        let isRelease = BoltReleaseQuery.parse(state.input) != nil
        let actionTitle = isRelease ? "Check GitHub release" : "Search Wikipedia"
        return Button {
            composing = false
            state.research(through:network)
        } label: {
            Label(actionTitle, systemImage:isRelease ? "arrow.up.right.square" : "globe")
                .font(.caption.weight(.semibold))
                .multilineTextAlignment(.center)
                .frame(minHeight:44)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(actionTitle)
        .accessibilityHint(network.mode == .auto ? (isRelease ? "Sends only the public repository name to GitHub." : "Sends only this question to Wikipedia.") : "Select Auto to enable web search.")
        .accessibilityIdentifier("bolt-research-action")
        .disabled(network.mode != .auto || voice.active || state.busy || state.importing
                  || state.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || state.input.count > 350)
    }

    private var openWebMenu: some View {
        Menu {
            Button("Search Web in Browser",systemImage:"safari") {
                guard let url = BoltOpenWeb.url(for:state.input, mode:network.mode,
                                                includeAdultResults:includeAdultWebResults) else { return }
                composing = false
                openWebURL(url)
            }
            .disabled(BoltOpenWeb.url(for:state.input, mode:network.mode,includeAdultResults:includeAdultWebResults)==nil)
            Toggle("Include adult results",isOn:$includeAdultWebResults)
            Button("Video Download",systemImage:"square.and.arrow.down") {
                mediaRequest=MediaRequest(url:nil)
            }
        } label: {
            Image(systemName:"safari").frame(width:44,height:44)
        }
        .accessibilityLabel("General web search and Safe Search")
        .accessibilityHint("Sends your typed query only when you choose Search Web in Browser. Results open outside Bolt.")
        .accessibilityIdentifier("bolt-general-web-menu")
    }

    private var composer: some View {
        HStack(alignment:.bottom,spacing:10) {
            Button(action:toggleVoice) {
                Image(systemName:voice.active ? "stop.fill" : "waveform")
                    .font(.body.weight(.semibold))
                    .frame(width:44,height:44)
                    .background(accent, in: Circle())
                    .foregroundStyle(BoltV4Palette.background)
            }
            .accessibilityLabel(voice.active ? "Stop voice conversation" : "Start offline voice conversation")
            .accessibilityIdentifier("bolt-voice-toggle")
            .disabled(!voice.active && (!state.hasModel || state.busy || state.importing))
            TextField("Ask Bolt anything…",text:$state.input,axis:.vertical)
                .accessibilityIdentifier("bolt-question")
                .focused($composing)
                .lineLimit(1...4)
                .padding(12)
                .background(BoltV4Palette.surface,in:RoundedRectangle(cornerRadius:16))
                .disabled(voice.active || state.importing)
            Button {
                composing = false
                if state.busy {
                    if voice.active { voice.stop() }
                    state.cancel()
                } else if let url=BoltMediaSource.address(for:state.input) {
                    mediaRequest=MediaRequest(url:url)
                } else {
                    state.send(through:network,memories:memory.value?.relevant(to:state.input).map(\.text) ?? [])
                }
            } label: {
                Label(state.busy ? "Stop" : "Send", systemImage:state.busy ? "stop.fill" : "arrow.up")
                    .font(.subheadline.weight(.semibold)).frame(minHeight:44)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel(state.busy ? "Stop generating" : "Send message")
            .disabled(state.modelReplyPhase == .stopping || (!state.busy && (voice.active || state.importing || (!state.hasModel && !state.canAnswerWithoutModel(mode:network.mode)) || state.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)))
        }
        .padding(.horizontal,18)
        .padding(.bottom,8)
    }

    private func startChatExport() {
        let transcript = BoltChatExport.plainText(state.entries.map {
            .init(isUser: $0.mine, text: $0.text, sourceLinks: $0.sources.map { $0.url.absoluteString })
        })
        guard !transcript.isEmpty else { return }
        composing = false
        chatExport = ChatExportDraft(document: BoltChatFile(text: transcript))
    }

    private func historyRow(_ session: BoltChatHistory.Session, pinned: Bool) -> some View {
        Button {
            state.openChat(session)
            showChatHistory = false
        } label: {
            HStack(alignment: .top, spacing: 11) {
                if pinned { Image(systemName: "pin.fill").foregroundStyle(accent).accessibilityHidden(true) }
                VStack(alignment: .leading, spacing: 4) {
                    Text(session.title).font(.headline).lineLimit(2)
                    Text(session.updated.formatted(date: .abbreviated, time: .shortened))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .disabled(state.busy || state.importing)
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button(state.isPinned(session.id) ? "Unpin chat" : "Pin chat",
                   systemImage: pinned ? "pin.slash" : "pin") { state.togglePin(session) }
                .tint(.indigo)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", role: .destructive) {
                pendingHistoryDelete = session
                showDeleteChatConfirmation = true
            }
            .disabled(state.busy || state.importing)
        }
        .contextMenu {
            Button(state.isPinned(session.id) ? "Unpin chat" : "Pin chat",
                   systemImage: pinned ? "pin.slash" : "pin") { state.togglePin(session) }
        }
    }

    private var historySheet: some View {
        NavigationStack {
            List {
                Section {
                    Toggle("Save chats on this iPhone", isOn: Binding(get: { state.savesHistory },
                                                                    set: { state.setHistorySaving($0) }))
                    Button("New chat", systemImage: "square.and.pencil") {
                        state.newChat()
                        showChatHistory = false
                    }
                    .accessibilityIdentifier("bolt-history-new-chat")
                    .disabled(state.busy || state.importing)
                    Text("Pinned chats stay at the top. Turn saving off to stop saving and recalling new messages. Existing chats remain.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let issue = state.historyIssue { Text(issue).font(.footnote).foregroundStyle(.orange) }
                }
                let page = state.historyPage(limit: historyLimit)
                let pins = state.pinnedChats()
                let saved = page.rows.filter { !state.isPinned($0.id) }
                if !pins.isEmpty {
                    Section("Pinned") {
                        ForEach(pins) { historyRow($0, pinned: true) }
                    }
                    .accessibilityIdentifier("bolt-chat-pinned")
                }
                Section("Recent chats") {
                    if saved.isEmpty && pins.isEmpty && !page.hasOlder {
                        ContentUnavailableView("No saved chats", systemImage: "bubble.left.and.bubble.right",
                                               description: Text("Start a conversation with Bolt to see it here."))
                    }
                    ForEach(saved) { historyRow($0, pinned: false) }
                    if page.hasOlder {
                        Button("Show older chats", systemImage: "clock.arrow.circlepath") { historyLimit += 8 }
                    }
                }
            }
            .navigationTitle("Chat history")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) {
                Button("Done") { showChatHistory = false }
            } }
            .confirmationDialog("Delete this saved chat?", isPresented: $showDeleteChatConfirmation,
                                titleVisibility: .visible, presenting: pendingHistoryDelete) { session in
                Button("Delete chat", role: .destructive) { state.deleteSavedChat(session); pendingHistoryDelete = nil }
                Button("Cancel", role: .cancel) { pendingHistoryDelete = nil }
            } message: { _ in Text("This removes the transcript stored by Bolt. Files you already exported are not affected.") }
        }
    }

    private var toolsSheet: some View {
        NavigationStack {
            List {
                LabeledContent("List files",value:"See text imported into Bolt")
                LabeledContent("Read",value:"Show the text in an imported file")
                LabeledContent("Search",value:"Find text and line numbers")
                LabeledContent("Preview edits",value:"Compare proposed changes")
                LabeledContent("Format JSON",value:"Make data easier to read")
                LabeledContent("Summarize CSV",value:"Count rows and identify columns")
                LabeledContent("Calculate",value:"Use real decimal arithmetic")
                LabeledContent("Text stats",value:"Count words, lines, and characters")
                LabeledContent("Sort and deduplicate",value:"Reorder lines or remove repeats")
                LabeledContent("Find and replace",value:"Preview a text replacement")
                LabeledContent("Base64",value:"Encode or decode UTF-8 text")
                LabeledContent("Inspect URL",value:"Read the parts without connecting")
                LabeledContent("CSV to JSON",value:"Convert a table to structured data")
                LabeledContent("Unit converter",value:"Length, weight, volume, pressure, time, temperature")
                LabeledContent("Date math",value:"Add days or calculate the gap between dates")
                LabeledContent("Inspect JSON",value:"List keys or compact a document")
                LabeledContent("Markdown outline",value:"Extract headings")
                LabeledContent("Filter lines",value:"Keep lines matching a phrase")
                LabeledContent("Links and percent encoding",value:"Extract URLs or encode/decode text without opening sites")
                LabeledContent("Virtual desk",value:"Private notes and a small offline guest CPU")
                LabeledContent("Text and tables",value:"Number lines, clean whitespace, get JSON keys and CSV columns")
                LabeledContent("Timers and names",value:"Format elapsed seconds and generate URL-friendly names")
            }
            .navigationTitle("On-device tools")
        }
        .presentationDetents([.medium,.large])
    }
    private func openPicker(_ model: Bool) {
        guard !state.busy,!state.importing else { return }
        modelPicker=model
        showPicker=true
    }
}


private struct BoltTemporaryChatScreen: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var state = ChatState(temporarySession: true)
    @FocusState private var composing: Bool

    private var canSend: Bool {
        let text = state.input.trimmingCharacters(in: .whitespacesAndNewlines)
        return !state.busy && !text.isEmpty && (state.hasModel || BoltQuickTool.parse(text) != nil)
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Label("Offline. Not saved in history or memory. Closing discards this chat.",
                      systemImage: "lock.shield")
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("bolt-temporary-explanation")
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(state.entries) { entry in
                                Text(entry.text)
                                    .textSelection(.enabled)
                                    .padding(12)
                                    .frame(maxWidth: .infinity, alignment: entry.mine ? .trailing : .leading)
                                    .background(.secondary.opacity(0.09), in: RoundedRectangle(cornerRadius: 12))
                            }
                            Color.clear.frame(height: 1).id("temporary-latest")
                        }
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: state.entries.count) { _, _ in proxy.scrollTo("temporary-latest", anchor: .bottom) }
                }
                Text(state.modelReplyPhase?.label ?? (state.hasModel || !state.entries.isEmpty ? state.status :
                     "The local model is unavailable. Try a calculation, or install a model in regular chat."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack(alignment: .bottom) {
                    TextField("Temporary message", text: $state.input, axis: .vertical)
                        .lineLimit(1...4)
                        .textFieldStyle(.roundedBorder)
                        .focused($composing)
                        .accessibilityIdentifier("bolt-temporary-input")
                    if state.busy {
                        Button("Stop", action: state.cancel)
                            .disabled(state.modelReplyPhase == .stopping)
                    } else {
                        Button {
                            composing = false
                            state.prompt(mode: .offline)
                        } label: {
                            Image(systemName: "arrow.up.circle.fill")
                                .font(.title2)
                        }
                        .buttonStyle(.bordered)
                        .accessibilityLabel("Send temporary message")
                        .accessibilityIdentifier("bolt-temporary-send")
                        .disabled(!canSend)
                    }
                }
            }
            .padding()
            .navigationTitle("Temporary Chat")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { state.cancel(); dismiss() }
                        .accessibilityIdentifier("bolt-temporary-done")
                }
            }
            .onAppear { state.refresh() }
            .onDisappear { state.cancel() }
        }
    }
}

private struct BoltToolbox: View {
    let openChat: () -> Void
    @State private var showToolFinder = false
    @State private var selectedCatalogID: String?
    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Bolt Toolbox", systemImage: "bolt.fill")
                            .font(.system(.title2, design: .rounded, weight: .bold))
                            .foregroundStyle(BoltAppearance.aqua)
                            .accessibilityAddTraits(.isHeader)
                        Text("Send Bolt an idea, open a workspace, or check your Windows PC.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 7)
                }
                BoltV3ReferenceHub { item in
                    switch item.route {
                    case .chat: openChat()
                    case .tools: showToolFinder = true
                    default: selectedCatalogID = item.id
                    }
                }
                Section("Connect a device") {
                    NavigationLink { WindowsPeerScreen() } label: {
                        entry("Windows PC", "Check the connection and open supported apps.", "desktopcomputer", .blue)
                    }
                    NavigationLink { BoltCrossDeviceInbox() } label: {
                        entry("Phone inbox", "Exchange messages with Bolt on your other phone.", "bubble.left.and.bubble.right", .mint)
                    }
                    .accessibilityIdentifier("bolt-open-phone-inbox")
                }
                Section("Create and find") {
                    NavigationLink { BoltStudioHome() } label: {
                        entry("Studio", "Photo, video planning, writing, code and prompts.", "sparkles", .mint)
                    }
                    .accessibilityIdentifier("bolt-open-studio")
                    NavigationLink { BoltSkillsScreen() } label: {
                        entry("Skills & Plugins", "Find Computer Use and other ready-to-run workflows.", "square.stack.3d.up", .mint)
                    }
                    .accessibilityIdentifier("bolt-open-skills")
                    Button { showToolFinder = true } label: {
                        entry("Tool Finder", "Find local tools and open the right workflow.", "wrench.and.screwdriver", .cyan)
                    }
                }
                Section("Make Bolt better") {
                    NavigationLink { SuggestionScreen() } label: {
                        entry("Suggestions", "Draft and track changes for the next update.", "sparkles", .cyan)
                    }
                }
                Section("Works offline") {
                    NavigationLink { DeskScreen() } label: {
                        entry("Virtual desk", "Work with notes and files on this iPhone.", "note.text", .mint)
                    }
                    NavigationLink { RecipeScreen() } label: {
                        entry("Tool recipes", "Save repeatable steps for your built-in tools.", "shippingbox", .orange)
                    }
                }
                Section {
                    Label("35 built-in tools, no laptop required",systemImage:"iphone")
                }
            }
            .navigationTitle("More")
            .navigationDestination(item: $selectedCatalogID) { id in
                if let item = BoltV3Catalog.work.first(where: { $0.id == id }) {
                    BoltV3RouteDestination(item: item)
                }
            }
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    NavigationLink {
                        BoltV3Settings(openChat: openChat, openTools: { showToolFinder = true })
                    } label: { Label("Settings", systemImage: "gearshape") }
                       .accessibilityIdentifier("bolt-v3-settings")
                }
            }
            .sheet(isPresented: $showToolFinder) { BoltToolFinder() }
        }
    }

    private func entry(_ title: String, _ detail: String, _ icon: String, _ color: Color) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.headline)
                Text(detail).font(.subheadline).foregroundStyle(.secondary)
            }
        } icon: {
            Image(systemName: icon)
                .font(.title3.weight(.semibold))
                .foregroundStyle(color)
                .frame(width: 34, height: 34)
                .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 9))
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
    }
}

private struct BoltV3ReferenceHub: View {
    let select: (BoltV3Catalog) -> Void
    @State private var query = ""
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Section("Explore Bolt") {
            TextField("Search categories", text: $query)
                .accessibilityIdentifier("bolt-v3-catalog-search")
            let items = BoltV3Catalog.work.filter { BoltV3Catalog.matches($0, query: query) }
            if items.isEmpty {
                Text("No matching categories. Try a shorter search.").foregroundStyle(.secondary)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10),
                                          count: typeSize.isAccessibilitySize ? 1 : 2), spacing: 10) {
                    ForEach(items) { item in
                        Button { select(item) } label: {
                            VStack(alignment: .leading, spacing: 7) {
                                Image(systemName: item.icon).foregroundStyle(BoltAppearance.aqua)
                                Text(item.title).font(.headline).foregroundStyle(.primary)
                                Text(item.detail).font(.caption).foregroundStyle(.secondary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 72, alignment: .topLeading)
                            .padding(12)
                            .background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .combine)
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("bolt-v3-\(item.id)")
                    }
                }
                .padding(.vertical, 4)
                .accessibilityIdentifier("bolt-v3-catalog")
            }
        }
    }
}

private struct BoltV3Settings: View {
    let openChat: () -> Void
    let openTools: () -> Void

    var body: some View {
        List {
            Section("Bolt settings") {
                ForEach(BoltV3Catalog.settings) { item in
                    BoltV3RouteLink(item: item, openChat: openChat, openTools: openTools) {
                        Label(item.title, systemImage: item.icon)
                    }
                    .accessibilityIdentifier("bolt-v3-setting-\(item.id)")
                }
            }
            Section("Offline AI") {
                NavigationLink {
                    BoltV4BundledModelCatalog()
                } label: {
                    Label("Models", systemImage: "cpu")
                }
                .accessibilityIdentifier("bolt-v4-settings-models")
            }
        }
        .navigationTitle("Settings")
    }
}

private struct BoltV3RouteLink<LabelContent: View>: View {
    let item: BoltV3Catalog
    let openChat: () -> Void
    let openTools: () -> Void
    @ViewBuilder let label: () -> LabelContent

    @ViewBuilder var body: some View {
        switch item.route {
        case .chat: Button(action: openChat, label: label)
        case .tools: Button(action: openTools, label: label)
        default: NavigationLink {
            BoltV3RouteDestination(item: item)
        } label: { label() }
        }
    }
}

private struct BoltV3RouteDestination: View {
    let item: BoltV3Catalog

    @ViewBuilder var body: some View {
        switch item.route {
        case .desk:
            if item.id == "space" { BoltSpaceScreen() }
            else { DeskScreen() }
        case .projects: BoltProjectsScreen()
        case .studio: BoltStudioHome()
        case .recipes: RecipeScreen()
        case .skills: BoltSkillsScreen()
        case .memory: BoltMemoryScreen()
        case .windows: WindowsPeerScreen()
        case .video: BoltVideoSaveScreen(initialURL: nil)
        case .learn: LearnScreen()
        case .generalSettings: BoltV3GeneralSettings()
        case .updates: BoltUpdateScreen()
        case .dailyReview: BoltDailyReviewScreen()
        case .browserSettings: BoltV3BrowserSettings()
        case let .starter(title): BoltV3StarterScreen(title: title, help: item.detail)
        case .chat, .tools: EmptyView()
        }
    }
}

private struct BoltV3BrowserSettings: View {
    @AppStorage("bolt.search.includeAdultResults") private var includeAdultWebResults = false

    var body: some View {
        Form {
            Section {
                Button {
                    includeAdultWebResults.toggle()
                } label: {
                    HStack {
                        Text("SafeSearch").foregroundStyle(.primary)
                        Spacer()
                        Capsule()
                            .fill(includeAdultWebResults ? Color.secondary.opacity(0.31) : Color.accentColor)
                            .frame(width: 51, height: 31)
                            .overlay(alignment: includeAdultWebResults ? .leading : .trailing) {
                                Circle()
                                    .fill(.white)
                                    .frame(width: 25, height: 25)
                                    .padding(3)
                            }
                            .accessibilityHidden(true)
                    }
                    .frame(minHeight: 46)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityIdentifier("bolt-v3-safe-search")
                .accessibilityLabel("SafeSearch")
                .accessibilityValue(includeAdultWebResults ? "Off" : "On")
                .accessibilityHint("Changes filtering requested for Bolt browser searches.")
                Text(includeAdultWebResults
                    ? "Off. Bolt requests unfiltered DuckDuckGo results in Auto."
                    : "On. Bolt requests DuckDuckGo’s moderate filtering in Auto.")
            } footer: {
                Text("Applies only to browser searches opened by Bolt. A provider, network, or device may still enforce its own filters. Does not change image or video generation. Offline never opens a web search.")
            }
        }
        .navigationTitle("Browser")
    }
}

private struct BoltV3StarterScreen: View {
    let title: String
    let help: String
    @State private var draft: String

    init(title: String, help: String) {
        self.title = title
        self.help = help
        _draft = State(initialValue: BoltV3Catalog.starter(title))
    }

    var body: some View {
        Form {
            Section {
                Text(help)
                TextEditor(text: $draft).frame(minHeight: 190)
                    .accessibilityLabel("Editable local draft")
            } footer: {
                Text("This draft stays on this iPhone unless you share it. Save or copy it before leaving.")
            }
            ShareLink(item: draft) { Label("Share or Save to Files", systemImage: "square.and.arrow.up") }
            Button("Copy draft", systemImage: "doc.on.doc") { UIPasteboard.general.string = draft }
        }
        .navigationTitle(title)
    }
}

private enum BoltV3AppearanceChoice: String, CaseIterable, Identifiable {
    case system = "System", light = "Light", dark = "Dark"
    var id: Self { self }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

private struct BoltV3Home: View {
    @EnvironmentObject private var network: BoltNetwork
    let openChat: () -> Void
    let openDesk: () -> Void
    let openMore: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Label("Bolt", systemImage: "bolt.fill")
                        .font(.system(.largeTitle, design: .rounded, weight: .bold))
                        .foregroundStyle(BoltAppearance.aqua)
                    Text("Your chat, tools, and workspace.").foregroundStyle(.secondary)
                    Label(network.mode == .offline ? "Offline · no internet requests" : "Auto · web tools available",
                          systemImage: network.mode == .offline ? "wifi.slash" : "globe")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .accessibilityIdentifier("bolt-home-current-mode")
                }
                Section("Start here") {
                    Button("Continue chat", systemImage: "bubble.left.and.bubble.right", action: openChat)
                    Button("Open local workspace", systemImage: "tray.full", action: openDesk)
                    Button("Explore all categories", systemImage: "square.grid.2x2", action: openMore)
                    NavigationLink {
                        BoltV3GeneralSettings()
                    } label: {
                        Label("General settings", systemImage: "gearshape")
                    }
                }
                Section("On this iPhone") {
                    NavigationLink { BoltDailyReviewScreen() } label: { Label("Daily review", systemImage: "checklist") }
                    NavigationLink { BoltMemoryScreen() } label: { Label("Saved memory", systemImage: "bookmark") }
                    NavigationLink { LearnScreen() } label: { Label("Models and learning", systemImage: "cpu") }
                }
            }
            .navigationTitle("Home")
        }
    }
}

private struct BoltV3GeneralSettings: View {
    @AppStorage("bolt.appearance.scheme") private var appearance = BoltV3AppearanceChoice.system
    @AppStorage("bolt.chat.largeText") private var largeChatText = BoltCandidateDefaults.largeChatText

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Appearance", selection: $appearance) {
                    ForEach(BoltV3AppearanceChoice.allCases) { choice in
                        Text(choice.rawValue).tag(choice)
                    }
                }
                .accessibilityIdentifier("bolt-v3-appearance")
                Toggle("Larger chat text", isOn: $largeChatText)
                    .accessibilityIdentifier("bolt-v3-larger-chat-text")
            }
            Section {
                Text("These settings apply only to Bolt on this device.").foregroundStyle(.secondary)
            }
        }
        .navigationTitle("General")
    }
}
