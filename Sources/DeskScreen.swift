import UIKit
import SwiftUI

struct DeskScreen: View {
    var showsClose = false
    @EnvironmentObject private var network: BoltNetwork
    @EnvironmentObject private var memory: BoltMemoryState
    @Environment(\.dismiss) private var dismiss
    @State private var filename = ""
    @State private var bodyText = ""
    @State private var program = DeskCore.scriptExamples[0].1
    @State private var output = ""
    @State private var notices: [String] = []
    @State private var status = ""
    @State private var terminalInput = ""
    @State private var terminalOutput = ""
    @State private var selectedURL: String?
    @State private var reviewPlan: DeskRecipe?
    @State private var showPlanReview = false
    @State private var showSaveResult = false
    @State private var resultName = ""
    @State private var resultToSave = ""
    @State private var urlRead: Task<Void, Never>?
    @State private var terminalSources: [BoltReference] = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        Label("Bolt’s workspace", systemImage: "terminal")
                            .font(.title2.weight(.bold))
                            .accessibilityAddTraits(.isHeader)
                        Text("Keep a note, run a command, or give Bolt a task.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        Label(network.mode == .auto ? "Auto · web when requested" : "Offline · no web access",
                              systemImage: network.mode == .auto ? "wifi" : "wifi.slash")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.cyan)
                    }
                    .padding(.vertical, 8)
                }
                Section("Private notes") {
                    TextField("Note name",text:$filename)
                    TextEditor(text: $bodyText)
                        .frame(minHeight: 72)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityLabel("Note contents")
                    Button("Paste into note", systemImage: "doc.on.clipboard") {
                        // This explicit tap is the only clipboard read. iOS may ask for
                        // permission if the text came from a different app.
                        guard let text = UIPasteboard.general.string, !text.isEmpty else {
                            status = "No text was pasted. You can also paste in the note field."
                            return
                        }
                        let separator = bodyText.isEmpty ? "" : "\n"
                        guard bodyText.utf8.count + separator.utf8.count + text.utf8.count <= DeskCore.sizeLimit else {
                            status = "That text won’t fit. Notes are limited to 8,000 bytes."
                            return
                        }
                        bodyText += separator + text
                        status = "Pasted into this note. No link was opened."
                    }
                    .buttonStyle(.borderless)
                    .accessibilityHint("Adds clipboard text without opening any links.")
                    .accessibilityIdentifier("bolt-note-paste")
                    Button("Save note",systemImage:"square.and.arrow.down") {
                        withDesk { try $0.saveFromUser(filename,bodyText);status="Note saved locally." }
                    }
                    .disabled(filename.isEmpty)
                    ForEach(notices,id:\.self) { name in
                        Button(name,systemImage:"doc.text") {
                            withDesk { let text=try $0.read(name);filename=name;bodyText=text;status="Note opened." }
                        }
                    }
                    if !status.isEmpty {Text(status).foregroundStyle(.secondary)}
                }
                Section {
                    TextField("Type a command, e.g. urls", text: $terminalInput)
                        .font(.body.monospaced())
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("bolt-terminal-input")
                        .onSubmit { runTerminal() }
                    Button("Run command", systemImage: "terminal", action: runTerminal)
                        .disabled(terminalInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if urlRead != nil {
                        Button("Stop task", role: .destructive) { stopReading() }
                    }
                    if !terminalOutput.isEmpty {
                        Text(verbatim: terminalOutput)
                            .font(.body.monospaced())
                            .textSelection(.enabled)
                            .accessibilityIdentifier("bolt-terminal-output")
                    }
                    if !terminalOutput.isEmpty && urlRead == nil {
                        Button("Save output to notes", systemImage: "tray.and.arrow.down") {
                            resultToSave = terminalOutput
                            resultName = ""
                            showSaveResult = true
                        }
                    }
                    ForEach(terminalSources) { source in Link(source.title, destination: source.url) }
                    if let selectedURL {
                        Button("Copy selected URL", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = selectedURL
                        }
                    }
                    DisclosureGroup("Commands") { Text(DeskURLTerminal.help).font(.footnote.monospaced()) }
                } header: {
                    Text("Local terminal")
                } footer: {
                    Text("Commands read the open note. Links stay local unless you explicitly read a supported public link in Auto.")
                }
                Section("Script runner") {
                    Label("An offline shell for small programs", systemImage: "terminal")
                        .font(.subheadline.weight(.semibold))
                    Text("Run simple whole-number scripts or the original stack instructions. No iPhone commands, web or files.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Menu("Load an example", systemImage: "list.bullet.rectangle") {
                        ForEach(DeskCore.scriptExamples, id: \.0) { example in
                            Button(example.0) { program = example.1; output = "" }
                        }
                    }
                    TextEditor(text: $program)
                        .font(.body.monospaced())
                        .frame(minHeight: 116)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityLabel("Guest program")
                    Button("Run script", systemImage: "play.fill") {
                        do { output = try DeskCore.execute(program) }
                        catch { output = error.localizedDescription }
                    }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("bolt-run-script")
                    if !output.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Output").font(.caption).foregroundStyle(.secondary)
                            Text(output).font(.body.monospaced()).textSelection(.enabled)
                                .accessibilityIdentifier("bolt-script-output")
                        }
                    }
                    DisclosureGroup("Script syntax") { Text(DeskCore.scriptHelp).font(.footnote.monospaced()) }
                    DisclosureGroup("Stack instructions") { Text(DeskCore.help).font(.footnote.monospaced()) }
                }
            }
            .navigationTitle("Virtual Desk")
            .toolbar { if showsClose { Button("Done") { dismiss() } } }
            .alert("Save terminal output", isPresented: $showSaveResult) {
                TextField("New note name", text: $resultName)
                Button("Cancel", role: .cancel) { resultToSave = "" }
                Button("Save") { saveTerminalOutput() }
            } message: {
                Text("This creates a local note. Existing notes are not replaced.")
            }
            .alert("Run local plan?", isPresented: $showPlanReview, presenting: reviewPlan) { recipe in
                Button("Cancel", role: .cancel) { reviewPlan = nil }
                Button("Run \(recipe.steps.count) steps") { runLocalPlan(recipe) }
            } message: { recipe in
                Text("\(recipe.name)\n\n\(recipe.steps.map(\.tool).joined(separator: " → "))\n\nNo network or iOS system commands.")
            }
            .onAppear {
                withDesk { _ in }
                #if DEBUG && targetEnvironment(simulator)
                if ProcessInfo.processInfo.arguments.contains("--bolt-desk-paste-fixture") {
                    UIPasteboard.general.string = "https://example.com/manual"
                }
                #endif
            }
            .onDisappear { stopReading() }
            .onChange(of: network.generation) { _, _ in stopReading() }
            .onChange(of: bodyText) { _, _ in selectedURL = nil; stopReading() }
        }
    }
    private func saveTerminalOutput() {
        let text = resultToSave
        resultToSave = ""
        withDesk { desk in
            let name = try DeskCore.noteName(resultName.trimmingCharacters(in: .whitespacesAndNewlines))
            let existing = try desk.notes()
            guard !existing.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) else {
                throw DeskURLTerminal.Error("A note with that name already exists. Choose a different name.")
            }
            try desk.saveFromUser(name, text)
            status = "Output saved locally in " + name + "."
        }
    }

    private func stopReading() {
        guard let urlRead else { return }
        urlRead.cancel()
        self.urlRead = nil
        terminalOutput = "Task stopped."
    }

    private func runTerminal() {
        stopReading()
        let input = terminalInput.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !input.isEmpty else { return }
        terminalInput = ""
        terminalSources = []
        if input == "tools" {
            terminalOutput = ToolManifest.expected.map {
                "\($0.name)(\($0.args.joined(separator: ", ")))"
            }.joined(separator: "\n")
            return
        }
        do {
            switch try DeskURLTerminal.run(input, note: bodyText) {
            case .text(let text): terminalOutput = text
            case .select(let value):
                selectedURL = value
                terminalOutput = "Selected URL:\n" + value
            case .tool(let json):
                guard let call = ToolCall.parse(json) else {
                    throw DeskURLTerminal.Error("Enter one JSON tool call. Type tools to see the available tools.")
                }
                let inputs = try DeskURLTerminal.bind(call.args, selectedURL: selectedURL)
                let bound = ToolCall(tool: call.tool, args: inputs)
                terminalOutput = String(try ToolCore(folder: Storage.workspace()).run(bound).prefix(12_000))
            case .ask(let goal): askBolt(goal)
            case .research(let topic): researchTopic(topic)
            case .plan(let json):
                reviewPlan = try DeskRecipe.opened(Data(json.utf8))
                showPlanReview = true
            case .recipe(let value): readLink(value, asRecipe: true)
            case .read(let value): readLink(value, asRecipe: false)
            }
        } catch { terminalOutput = error.localizedDescription }
    }

    private func readLink(_ value: String, asRecipe: Bool) {
        guard network.mode == .auto else { terminalOutput = "Offline mode is on. No link was opened."; return }
        guard let url = DeskURLTerminal.publicTextURL(value) else { return }
        let generation = network.generation
        terminalOutput = asRecipe ? "Checking the public recipe…" : "Reading public text…"
        urlRead = Task { @MainActor in
            do {
                let content = try await network.publicDeskText(url)
                try Task.checkCancellation()
                guard network.generation == generation else { return }
                if asRecipe {
                    let candidate = try DeskRecipe.opened(Data(content.utf8))
                    reviewPlan = candidate
                    showPlanReview = true
                    terminalOutput = "Recipe validated. Review the local steps before running."
                } else {
                    terminalOutput = content.isEmpty ? "The link returned empty text." : content
                }
                urlRead = nil
            } catch {
                guard !Task.isCancelled, network.generation == generation else { return }
                terminalOutput = asRecipe ? "Recipe rejected or unavailable. No tools were run." : "Couldn’t read public text. Nothing was run."
                urlRead = nil
            }
        }
    }

    private func askBolt(_ goal: String) {
        terminalOutput = "Bolt is working locally…"
        let notes = memory.value?.relevant(to: goal).map(\.text) ?? []
        urlRead = Task { @MainActor in
            do {
                guard let modelFile = try Storage.activeModel() else {
                    throw DeskURLTerminal.Error("Add the offline model to ask Bolt. The terminal’s built-in tools still work.")
                }
                let workspace = try Storage.workspace()
                let reply = try await LocalModel.shared.answer(goal, file: modelFile, workspace: workspace,
                                                               prior: [], memories: notes)
                try Task.checkCancellation()
                let audit = reply.trace.map { step in
                    (step.success ? "OK " : "Failed ") + step.name + "\n" + String(step.output.prefix(600))
                }.joined(separator: "\n\n")
                terminalOutput = audit.isEmpty ? reply.text : reply.text + "\n\nTools used\n" + audit
                urlRead = nil
            } catch {
                guard !Task.isCancelled else { return }
                terminalOutput = error.localizedDescription
                urlRead = nil
            }
        }
    }

    private func researchTopic(_ topic: String) {
        guard network.mode == .auto else { terminalOutput = "Offline mode is on. No web request was sent."; return }
        let generation = network.generation
        terminalOutput = "Looking up public Wikipedia sources…"
        urlRead = Task { @MainActor in
            do {
                let sources = try await BoltReferenceSearch.lookup(topic, through: network)
                try Task.checkCancellation()
                guard network.generation == generation else { return }
                terminalSources = sources
                guard let first = sources.first else {
                    terminalOutput = "No source was verified."
                    urlRead = nil
                    return
                }
                terminalOutput = "Source excerpt\n" + first.excerpt
                if let modelFile = try? Storage.activeModel() {
                    if let summary = try? await LocalModel.shared.sourceAnswer(topic, file: modelFile, sources: sources) {
                        try Task.checkCancellation()
                        guard network.generation == generation else { return }
                        terminalOutput = "Local summary\n" + summary
                    }
                }
                guard !Task.isCancelled, network.generation == generation else { return }
                urlRead = nil
            } catch {
                guard !Task.isCancelled, network.generation == generation else { return }
                terminalOutput = "No public source could be verified."
                urlRead = nil
            }
        }
    }

    private func runLocalPlan(_ recipe: DeskRecipe) {
        reviewPlan = nil
        do {
            let desk = try ToolCore(folder: Storage.workspace())
            terminalOutput = try recipe.run(in: desk)
        } catch { terminalOutput = error.localizedDescription }
    }

    private func withDesk(_ work:(DeskCore)throws -> Void) {
        do {let desk=try Storage.desk();try work(desk);notices=try desk.notes()}
        catch {status=error.localizedDescription}
    }
}
