import SwiftUI
import BackgroundTasks
import UniformTypeIdentifiers
import UIKit

private enum BoltAppearance {
    static let aqua = Color(red: 0.40, green: 0.91, blue: 0.84)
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

    private enum BoltTab: Hashable { case assistant, desk, memory, learn, toolbox }

    var body: some Scene {
        WindowGroup {
            TabView(selection: $tab) {
                ChatScreen(openWorkspace: { tab = .desk })
                    .tabItem { Label("Assistant", systemImage: "bolt.fill") }.tag(BoltTab.assistant)
                DeskScreen()
                    .tabItem { Label("Desk", systemImage: "terminal.fill") }.tag(BoltTab.desk)
                BoltMemoryScreen()
                    .tabItem { Label("Memory", systemImage: "bookmark.fill") }.tag(BoltTab.memory)
                LearnScreen()
                    .tabItem { Label("Learn", systemImage: "chart.line.uptrend.xyaxis") }.tag(BoltTab.learn)
                BoltToolbox()
                    .tabItem { Label("Toolbox", systemImage: "square.grid.2x2.fill") }.tag(BoltTab.toolbox)
            }
            .tint(BoltAppearance.aqua)
            .preferredColorScheme(.dark)
            .environmentObject(network)
            .environmentObject(memory)
            .task(id:scenePhase) {
                if scenePhase == .background {memory.schedule(network.mode)}
                guard scenePhase == .active else {return}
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
                case .desk: tab = .desk
                case nil: break
                }
            }
        }
        .backgroundTask(.appRefresh(BoltMemoryState.refreshID)) {
            await memory.refresh(through:network,limit:2)
            await memory.schedule(network.mode)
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
    private var recent: [(String,String)] = []
    private var task: Task<Void,Never>?
    private var voiceOwnsPrompt = false
    private let model = LocalModel.shared

    private var history: BoltChatHistory?
    private var chatID = UUID()
    private var historyDefaults = UserDefaults.standard
    private var suppressHistoryWrite = false
    private var persistenceStart = 0
    private var ephemeralChat = false
    @Published private(set) var savesHistory = true
    @Published var historyIssue: String?
    private static let archiveKey = "bolt.chat.activeArchive"
    private static let saveKey = "bolt.chat.saveHistory"

    private func setupHistory() {
        #if DEBUG && targetEnvironment(simulator)
        ephemeralChat = ProcessInfo.processInfo.arguments.contains("--bolt-ephemeral-chat")
        #endif
        guard !ephemeralChat else { return }
        #if DEBUG && targetEnvironment(simulator)
        if let value = ProcessInfo.processInfo.environment["BOLT_CHAT_TEST_NAMESPACE"], let id = UUID(uuidString: value),
           let testDefaults = UserDefaults(suiteName: "com.nickel.boltreframe.chat.test.\(id.uuidString)") {
            historyDefaults = testDefaults
        }
        #endif
        let defaults = historyDefaults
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
        guard !suppressHistoryWrite, savesHistory, let history, entries.count > persistenceStart else { return }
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
            if session.id == chatID { newChat(archive: false) }
            historyIssue = nil
        } catch { historyIssue = "Could not delete that chat." }
    }

    init() {
        setupHistory()
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        let fixture: (Int, String)? = arguments.contains("--bolt-article-offline-fixture")
            ? (3901, "Test article: coastal geology")
            : arguments.contains("--bolt-article-live-fixture") ? (12, "Public Wikipedia page 12") : nil
        if let (id, title) = fixture, let url = URL(string: "https://en.wikipedia.org/?curid=\(id)") {
            entries = [Bubble(mine: false, text: "Test citation for the Wikipedia follow flow.",
                              sources: [BoltReference(id: id, title: title, excerpt: "", url: url)])]
        }
        #endif
    }

    func send(through network: BoltNetwork, memories:[String]) {
        let question = input.trimmingCharacters(in:.whitespacesAndNewlines)
        if !busy, !importing, let action = BoltChatAction.match(question) {
            input = ""
            entries.append(Bubble(mine: true, text: question))
            entries.append(Bubble(mine: false, text: action.reply, action: action, actionPrompt: question))
            status = "Found a tool on this iPhone."
            return
        }
        if let query = BoltReleaseQuery.parse(question) {
            release(question:question,query:query,network:network)
        } else {
            prompt(memories:memories)
        }
    }

    private func release(question:String,query:BoltReleaseQuery,network:BoltNetwork) {
        guard !busy, !importing else {return}
        input = ""
        entries.append(Bubble(mine:true,text:question))
        guard network.mode == .auto else {
            entries.append(Bubble(mine:false,text:"Offline mode is on. I can’t verify the latest release without GitHub."))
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
                entries.append(Bubble(mine:false,text:"The latest stable public release for \(name) is \(release.tag), published \(release.day) (UTC). [1]",sources:[reference]))
                status = "Verified public GitHub release"
            } catch is CancellationError {
                status = "Release check stopped. Nothing will restart automatically."
            } catch {
                entries.append(Bubble(mine:false,text:BoltReleaseError.unverified.localizedDescription))
                status = "No verified release"
            }
        }
    }

    func research(through network: BoltNetwork) {
        let question = input.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !busy, !importing, !question.isEmpty, question.count <= 350 else { return }
        if let query = BoltReleaseQuery.parse(question) {
            release(question:question,query:query,network:network)
            return
        }
        let requestGeneration = network.generation
        entries.append(Bubble(mine:true,text:question))
        input = ""
        busy = true
        status = network.mode == .offline ? "Offline · no live sources" : "Checking Wikipedia…"
        task = Task {
            defer { busy = false; task = nil }
            do {
                var sources: [BoltReference] = []
                if network.mode == .auto {
                    do { sources = try await BoltReferenceSearch.lookup(question,through:network) }
                    catch is CancellationError { throw CancellationError() }
                    catch { status = "No live sources" }
                }
                try Task.checkCancellation()
                guard network.generation == requestGeneration else { throw CancellationError() }
                if sources.isEmpty {
                    guard let active = try Storage.activeModel() else {
                        entries.append(Bubble(mine:false,text:"No live sources were available. Add a local model to answer without web sources."))
                        status = "No verified source"
                        return
                    }
                    let reply = try await model.unsourcedResearch(question,file:active)
                    try Task.checkCancellation()
                    guard network.generation == requestGeneration else { throw CancellationError() }
                    entries.append(Bubble(mine:false,text:"No live sources. " + reply))
                    status = "Offline answer · no live verification"
                } else {
                    let first = sources[0]
                    let excerpt = first.excerpt.count > 320 ? String(first.excerpt.prefix(320)) + "…" : first.excerpt
                    entries.append(Bubble(mine:false,text:"From Wikipedia: \(first.title) [1]\n\n\(excerpt)",
                                          sources:sources,researchQuestion:question))
                    status = "Online references · source excerpt ready"
                }
            } catch is CancellationError { status = "Lookup stopped. Nothing will restart automatically." }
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
                entries.append(Bubble(mine:false,text:"Local summary of the fetched sources:\n\n"+text,sources:evidence))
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

    func prompt(_ replacement: String? = nil,memories:[String]=[],voiceFinished: (@MainActor (String?) -> Void)? = nil) {
        let text = (replacement ?? input).trimmingCharacters(in:.whitespacesAndNewlines)
        guard hasModel, !busy, !importing, !text.isEmpty else { voiceFinished?(nil); return }
        guard text.count <= 850 else { status = "Keep this first version to 850 characters per request."; voiceFinished?(nil); return }
        if voiceFinished == nil { input = "" }
        entries.append(Bubble(mine:true,text:text))
        busy = true
        status = "Working on your iPhone…"
        let context = recent
        let recall = savesHistory ? (history?.relevant(to: text, excluding: chatID) ?? []) : []
        let recallContext = Array((memories + recall).prefix(2))
        voiceOwnsPrompt = voiceFinished != nil
        task = Task {
            var spokenReply: String?
            defer {
                busy = false; task = nil; voiceOwnsPrompt = false
                voiceFinished?(spokenReply)
            }
            do {
                guard let active=try Storage.activeModel() else { throw OneKitError.message("Model not available.") }
                let reply = try await model.answer(text,file:active,workspace:Storage.workspace(),prior:context,memories:recallContext)
                try Task.checkCancellation()
                entries.append(Bubble(mine:false,text:reply.text,trace:reply.trace))
                recent = [(text,reply.text)]
                spokenReply = reply.text
                status = reply.embeddedToolCount.map { "On-device reply · \($0) bundled tools · \(reply.trace.count) used" }
                    ?? "On-device reply · \(reply.trace.count) tool calls"
            } catch is CancellationError { status = "Stopped." }
            catch { status = error.localizedDescription }
        }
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
                entries.append(Bubble(mine:false,text:"\(passes) of \(cases.count) passed.\n"+lines.joined(separator:"\n"),trace:traces))
                status="Local check complete."
            } catch is CancellationError {status="Test stopped."}
            catch {status=error.localizedDescription}
        }
    }
    func cancel() { task?.cancel() }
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

    init(openWorkspace: @escaping () -> Void = {}) { self.openWorkspace = openWorkspace }
    @AppStorage("bolt.chat.largeText") private var largeChatText = BoltCandidateDefaults.largeChatText
    @EnvironmentObject private var memory:BoltMemoryState
    @EnvironmentObject private var network: BoltNetwork
    @StateObject private var state = ChatState()
    @StateObject private var voice = BoltHandsFreeVoice()
    @Environment(\.scenePhase) private var voiceScene
    @State private var voiceScreenVisible = false
    @FocusState private var composing: Bool
    @State private var showChatHistory = false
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
    @State private var showDesk = false
    @State private var showRecipes = false
    private let accent = BoltAppearance.aqua

    var body: some View {
        NavigationStack {
            VStack(alignment:.leading,spacing:12) {
                banner
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment:.leading,spacing:15) {
                            if state.entries.isEmpty {
                                intro
                            }
                            ForEach(state.entries) { item in
                                message(item)
                            }
                            if state.busy { ProgressView("Generating on this iPhone").tint(accent) }
                            if let issue = state.historyIssue { Label(issue, systemImage: "exclamationmark.circle").font(.footnote).foregroundStyle(.orange) }
                            Color.clear.frame(height:1).id("latest")
                        }
                        .padding(.horizontal,18)
                    }
                    .accessibilityIdentifier("bolt-chat-transcript")
                    .scrollBounceBehavior(.always, axes: .vertical)
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of:state.entries.count) { _,_ in proxy.scrollTo("latest",anchor:.bottom) }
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
                composer
            }
            .background {
                LinearGradient(colors:[BoltAppearance.deepTeal, BoltAppearance.ink],
                               startPoint:.topTrailing,endPoint:.bottomLeading)
                    .ignoresSafeArea()
            }
            .navigationTitle("Bolt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { composing = false; historyLimit = 8; showChatHistory = true } label: {
                        Image(systemName: "clock.arrow.circlepath")
                    }
                    .accessibilityLabel("Chat history")
                    .accessibilityIdentifier("bolt-chat-history")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button(action: startChatExport) { Image(systemName: "square.and.arrow.up") }
                        .accessibilityLabel("Export chat")
                        .accessibilityIdentifier("bolt-export-chat")
                        .disabled(state.entries.isEmpty || state.busy)
                }
                ToolbarItem(placement:.topBarTrailing) {
                    Menu {
                        Button(network.mode == .auto ? "Switch to Offline" : "Switch to Auto",
                               systemImage:network.mode == .auto ? "wifi.slash" : "wifi") {
                            network.set(network.mode == .auto ? .offline : .auto)
                        }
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
            }
        }
        .preferredColorScheme(.dark)
        .tint(accent)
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
        .onDisappear { voiceScreenVisible = false; voice.stop(); state.cancelVoiceTurn() }
        .onChange(of:voiceScene) { _, scene in
            if scene == .background { voice.stop(); state.cancelVoiceTurn() }
            else if scene == .inactive { voice.becameInactive() }
        }
        .onChange(of:voice.active) { _, enabled in if !enabled { state.cancelVoiceTurn() } }
        .onReceive(NotificationCenter.default.publisher(for:UIApplication.didReceiveMemoryWarningNotification)) { _ in
            voice.stop(); state.cancelVoiceTurn(); state.memoryWarning()
        }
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
            Button(network.mode == .auto ? "Work offline" : "Go online",
                   systemImage: network.mode == .auto ? "wifi.slash" : "wifi") {
                network.set(network.mode == .auto ? .offline : .auto)
            }
            .font(.footnote)
            .buttonStyle(.bordered)
            .accessibilityIdentifier("bolt-connection-toggle")
            .padding(.horizontal,18)
        }
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 16) {
            Label("BOLT WORKSPACE", systemImage: "bolt.circle.fill")
                .font(.subheadline.weight(.semibold)).foregroundStyle(accent)
            Text("What are we working on?")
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
        .overlay { RoundedRectangle(cornerRadius: 26).strokeBorder(.white.opacity(0.10)) }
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
        .background(item.mine ? accent.opacity(0.13) : Color.white.opacity(0.08),
                    in:RoundedRectangle(cornerRadius:19))
        .padding(.leading,item.mine ? 32 : 0)
        .padding(.trailing,item.mine ? 0 : 24)
    }

    private func toggleVoice() {
        if voice.active { voice.stop(); state.cancelVoiceTurn(); return }
        let state = self.state
        let voice = self.voice
        let memory = self.memory
        Task { @MainActor in
            guard voiceScreenVisible, voiceScene == .active else { return }
            await voice.start { [weak voice, weak state, weak memory] text in
                guard let voice, let state else { return }
                // This calls only the on-device model, never the Auto/web send path.
                state.prompt(text, memories: memory?.value?.relevant(to:text).map(\.text) ?? []) { [weak voice] reply in
                    voice?.respond(reply)
                }
            }
        }
    }

    private var composer: some View {
        HStack(alignment:.bottom,spacing:10) {
            Button(action:toggleVoice) {
                Image(systemName:voice.active ? "mic.slash.fill" : "mic.fill")
                    .frame(width:35,height:44)
            }
            .accessibilityLabel(voice.active ? "Stop voice conversation" : "Start offline voice conversation")
            .accessibilityIdentifier("bolt-voice-toggle")
            .disabled(!voice.active && (!state.hasModel || state.busy || state.importing))
            TextField("Ask Bolt",text:$state.input,axis:.vertical)
                .accessibilityIdentifier("bolt-question")
                .focused($composing)
                .lineLimit(1...4)
                .padding(12)
                .background(.white.opacity(0.09),in:RoundedRectangle(cornerRadius:16))
                .disabled(voice.active || state.importing)
            Button {
                composing = false
                state.research(through:network)
            } label: {
                Image(systemName:network.mode == .auto ? "globe" : "wifi.slash")
                    .font(.title3).frame(width:35,height:44)
            }
            .accessibilityLabel(network.mode == .auto ? "Research on Wikipedia" : "Answer without web sources")
            .accessibilityHint("In Auto, only the question is sent to Wikipedia.")
            .disabled(voice.active || state.busy || state.importing || state.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || state.input.count > 350)
            Button {
                composing = false
                if state.busy { if voice.active { voice.stop() }; state.cancel() } else { state.send(through:network,memories:memory.value?.relevant(to:state.input).map(\.text) ?? []) }
            } label: {
                Image(systemName:state.busy ? "stop.fill" : "arrow.up")
                    .font(.title3.bold()).frame(width:44,height:44)
            }
            .buttonStyle(.borderedProminent)
            .accessibilityLabel(state.busy ? "Stop generating" : "Send message")
            .disabled(!state.busy && (voice.active || state.importing || (!state.hasModel && BoltReleaseQuery.parse(state.input) == nil && BoltChatAction.match(state.input) == nil) || state.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty))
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
                    Text("Turn off to stop saving and recalling chat history. Existing chats remain. Turning it back on saves only new messages.")
                        .font(.footnote).foregroundStyle(.secondary)
                    if let issue = state.historyIssue { Text(issue).font(.footnote).foregroundStyle(.orange) }
                }
                let page = state.historyPage(limit: historyLimit)
                let saved = page.rows
                Section("Recent chats") {
                    if saved.isEmpty {
                        ContentUnavailableView("No saved chats", systemImage: "bubble.left.and.bubble.right",
                                               description: Text("Start a conversation with Bolt to see it here."))
                    }
                    ForEach(saved) { session in
                        Button {
                            state.openChat(session)
                            showChatHistory = false
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(session.title).font(.headline).lineLimit(2)
                                Text(session.updated.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .disabled(state.busy || state.importing)
                        .swipeActions {
                            Button("Delete", role: .destructive) {
                                pendingHistoryDelete = session
                                showDeleteChatConfirmation = true
                            }
                            .disabled(state.busy || state.importing)
                        }
                    }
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


private struct BoltToolbox: View {
    @State private var showToolFinder = false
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
            .navigationTitle("Toolbox")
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
