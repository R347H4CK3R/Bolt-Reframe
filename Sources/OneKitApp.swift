import SwiftUI
import BackgroundTasks
import UniformTypeIdentifiers
import UIKit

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
            .tint(Color(red:0.49,green:0.72,blue:1))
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
}

@MainActor
private final class ChatState: ObservableObject {
    @Published var entries: [Bubble] = []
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

    init() {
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
        voiceOwnsPrompt = voiceFinished != nil
        task = Task {
            var spokenReply: String?
            defer {
                busy = false; task = nil; voiceOwnsPrompt = false
                voiceFinished?(spokenReply)
            }
            do {
                guard let active=try Storage.activeModel() else { throw OneKitError.message("Model not available.") }
                let reply = try await model.answer(text,file:active,workspace:Storage.workspace(),prior:context,memories:memories)
                try Task.checkCancellation()
                entries.append(Bubble(mine:false,text:reply.text,trace:reply.trace))
                recent = [(text,reply.text)]
                spokenReply = reply.text
                status = reply.embeddedToolCount.map { "Offline · \($0) bundled tools · \(reply.trace.count) used" }
                    ?? "Offline · \(reply.trace.count) tool calls"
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
    func newChat() { guard !busy else { return }; entries=[];recent=[];status="New chat." }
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
    @State private var showVoiceCorrection = false
    @State private var correctionDraft = ""
    @State private var showPicker = false
    @State private var modelPicker = true
    @State private var showTools = false
    @State private var showDesk = false
    @State private var showRecipes = false
    private let accent = Color(red:0.49,green:0.72,blue:1)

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
                            Color.clear.frame(height:1).id("latest")
                        }
                        .padding(.horizontal,18)
                    }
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
                LinearGradient(colors:[Color(red:0.10,green:0.17,blue:0.32),Color(red:0.04,green:0.07,blue:0.14)],
                               startPoint:.topTrailing,endPoint:.bottomLeading)
                    .ignoresSafeArea()
            }
            .navigationTitle("Bolt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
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
                        Button("New chat",systemImage:"square.and.pencil",action:state.newChat)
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
                Text("\(network.mode.title) · \(state.status)")
                    .font(.footnote).foregroundStyle(.secondary)
                    .accessibilityIdentifier("bolt-status")
            }
            Spacer()
            if state.importing { ProgressView().tint(accent).accessibilityLabel("Copying files") }
        }
        .padding(15)
        .background(.white.opacity(0.07),in:RoundedRectangle(cornerRadius:18))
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
            Label("Your private workspace", systemImage: "bolt.circle.fill")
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

    private func message(_ item: Bubble) -> some View {
        VStack(alignment:item.mine ? .trailing : .leading,spacing:8) {
            Text(item.mine ? "You" : "Bolt").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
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
            .disabled(!state.busy && (voice.active || state.importing || (!state.hasModel && BoltReleaseQuery.parse(state.input) == nil) || state.input.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty))
        }
        .padding(.horizontal,18)
        .padding(.bottom,8)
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
    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Bolt Toolbox", systemImage: "bolt.fill")
                            .font(.title2.bold())
                            .foregroundStyle(.primary)
                            .accessibilityAddTraits(.isHeader)
                        Text("Send Bolt an idea, open a workspace, or check your Windows PC.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 7)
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
                Section("Connect a device") {
                    NavigationLink { WindowsPeerScreen() } label: {
                        entry("Windows PC", "Check the connection and open supported apps.", "desktopcomputer", .blue)
                    }
                }
                Section {
                    Label("35 built-in tools, no laptop required",systemImage:"iphone")
                }
            }
            .navigationTitle("Toolbox")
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
