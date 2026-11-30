import SwiftUI
import BackgroundTasks
import UIKit

@MainActor
final class BoltMemoryState: ObservableObject {
    static let refreshID = "com.nickel.boltreframe.memory-refresh"
    @Published private(set) var value:BoltMemory?
    @Published private(set) var problem:String?
    @Published private(set) var checking = false
    @Published private(set) var backgroundNote:String?

    init() {
        do {value=try BoltMemory.open(Storage.home().appendingPathComponent("Memory/memory-v1.json"))}
        catch {problem="Couldn’t open saved memory. No data was replaced."}
    }

    @discardableResult
    func change(_ apply:(inout BoltMemory)throws->Void) -> Bool {
        guard var next=value else {return false}
        do {
            try apply(&next)
            value=next
            problem=nil
            return true
        } catch BoltMemoryError.full {
            problem="Memory is full. Remove a saved item before adding another."
        } catch BoltMemoryError.tooLong {
            problem="That note is too long. Save it as two shorter notes."
        } catch BoltMemoryError.empty {
            problem="Enter something to remember."
        } catch {
            problem="Couldn’t save the change."
        }
        return false
    }

    func refresh(through network: BoltNetwork, only: PublicReleaseKey? = nil, limit: Int = 8) async {
        let items = only.map { [BoltMemory.PublicRefreshItem.release($0)] }
            ?? value?.publicRefreshBatch(at: Date(), limit: limit) ?? []
        await refresh(through: network, items: items)
    }

    func refreshArticle(_ pageID: Int64, through network: BoltNetwork) async {
        await refresh(through: network, items: [.article(pageID)])
    }

    private func refresh(through network: BoltNetwork, items: [BoltMemory.PublicRefreshItem]) async {
        guard network.mode == .auto, !checking, !Task.isCancelled, !items.isEmpty else { return }
        checking = true
        defer { checking = false }
        let generation = network.generation
        func isCurrent() -> Bool {
            network.mode == .auto && network.generation == generation && !Task.isCancelled
        }
        for item in items {
            guard isCurrent() else { return }
            switch item {
            case .release(let key):
                guard value?.watches.contains(where: { $0.key == key }) == true,
                      let query = BoltReleaseQuery.parse("latest GitHub release " + key.slug) else { continue }
                do {
                    let result = try await network.latestPublicRelease(query)
                    guard isCurrent() else { return }
                    change { try $0.record(key, tag: result.tag, page: result.page, now: Date()) }
                } catch {
                    guard isCurrent() else { return }
                    change { try $0.failed(key, now: Date()) }
                }
            case .article(let pageID):
                guard let ticket = value?.beginArticleCheck(pageID) else { continue }
                do {
                    let result = try await network.latestArticleRevision(pageID)
                    guard isCurrent(), value?.beginArticleCheck(pageID) == ticket else { continue }
                    change { try $0.recordArticle(result, for: ticket, at: Date()) }
                } catch {
                    guard isCurrent(), value?.beginArticleCheck(pageID) == ticket else { continue }
                    change { try $0.failedArticle(ticket, at: Date()) }
                }
            }
        }
    }

    func schedule(_ mode:BoltConnectionMode) {
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier:Self.refreshID)
        guard mode == .auto, let value, !value.watches.isEmpty || !value.articles.isEmpty else {
            backgroundNote=nil
            return
        }
        guard UIApplication.shared.backgroundRefreshStatus == .available else {
            backgroundNote="Background refresh is off. Bolt checks when you open it."
            return
        }
        let later=BGAppRefreshTaskRequest(identifier:Self.refreshID)
        // Bounded batches can catch up several entries. The store enforces the actual per-source cadence.
        later.earliestBeginDate=Date(timeIntervalSinceNow:3*3600)
        do {
            try BGTaskScheduler.shared.submit(later)
            backgroundNote=nil
        } catch {
            backgroundNote="Background scheduling is unavailable here. Bolt checks when you open it."
        }
    }
}

struct BoltMemoryScreen: View {
    @EnvironmentObject private var network:BoltNetwork
    @EnvironmentObject private var memory:BoltMemoryState
    @State private var draft=""
    @State private var slug=""
    @State private var badSource=false
    @State private var noteToDelete:UUID?
    @State private var showingDeleteConfirmation=false

    var body:some View {
        NavigationStack {
            List {
                if let problem=memory.problem { Text(problem).foregroundStyle(.orange) }
                Section {
                    TextField("Something to remember",text:$draft,axis:.vertical).lineLimit(2...4).accessibilityIdentifier("bolt-memory-editor")
                    Button("Save private note",systemImage:"plus") {
                        if memory.change({try $0.remember(draft,now:Date())}) {draft=""}
                    }
                    .disabled(draft.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty)
                    ForEach(memory.value?.notes ?? []) {note in
                        HStack {
                            VStack(alignment:.leading) {
                                Text(note.text)
                                Text(note.saved,style:.date).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer(minLength:12)
                            Button {
                                noteToDelete=note.id
                                showingDeleteConfirmation=true
                            } label: {
                                Image(systemName:"trash").frame(width:44,height:44)
                            }
                            .buttonStyle(.borderless)
                            .accessibilityLabel("Remove note")
                            .accessibilityIdentifier("bolt-delete-note")
                        }
                    }
                    .onDelete { offsets in
                        let rows=memory.value?.notes ?? []
                        for index in offsets where rows.indices.contains(index) {
                            memory.change {try $0.remove(rows[index].id)}
                        }
                    }
                } header: {Text("Private memory")}
                  footer: {Text("Saved on this iPhone. Bolt can recall relevant notes in local chat. Web checks never receive these notes.")}
                Section {
                    TextField("Public GitHub owner/repo",text:$slug)
                        .accessibilityIdentifier("bolt-public-source-editor")
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    if badSource {Text("Use a public GitHub repository name, like owner/repo.").foregroundStyle(.orange)}
                    Button("Follow releases",systemImage:"plus") {
                        guard let key=PublicReleaseKey(slug) else {badSource=true;return}
                        badSource=false
                        guard memory.change({try $0.follow(key,now:Date())}) else {return}
                        slug=""
                        memory.schedule(network.mode)
                        Task {await memory.refresh(through:network,only:key)}
                    }
                    ForEach(memory.value?.watches ?? []) {watch in
                        VStack(alignment:.leading,spacing:6) {
                            Text(watch.key.slug).font(.headline)
                            if let page=watch.page,let tag=watch.tag {Link("Verified release: "+tag,destination:page)}
                            if let checked=watch.checked {Text("Last verified: "+checked.formatted()).font(.caption)}
                            if watch.needsRetry {Text("Check unavailable. Kept the last verified result.").font(.caption)}
                            Button("Check now") {Task {await memory.refresh(through:network,only:watch.key)}}
                                .disabled(network.mode == .offline || memory.checking)
                        }
                    }
                    .onDelete { offsets in
                        let rows=memory.value?.watches ?? []
                        for index in offsets where rows.indices.contains(index) {memory.change {try $0.unfollow(rows[index].key)}}
                        memory.schedule(network.mode)
                    }
                } header: {Text("Daily public checks")}
                  footer: {
                    Text(network.mode == .offline ? "Offline: no web checks." :
                         memory.backgroundNote ?? "Checks are due daily. iOS chooses when to run them in the background; Bolt catches up when you open it.")
                }
                if let articles = memory.value?.articles, !articles.isEmpty {
                    Section("Followed Wikipedia articles") {
                        ForEach(articles) { watch in
                            VStack(alignment: .leading, spacing: 6) {
                                let title = watch.title.flatMap { $0.isEmpty ? nil : $0 } ?? "Article \(watch.pageID)"
                                if let url = URL(string: "https://en.wikipedia.org/?curid=\(watch.pageID)") {
                                    Link(title, destination: url).font(.headline).disabled(network.mode == .offline)
                                }
                                if let edited = watch.editedAt { Text("Last edited: " + edited.formatted()).font(.caption) }
                                if watch.needsRetry { Text("Check unavailable. The last saved edit date is unchanged.").font(.caption) }
                                Button("Check article now") { Task { await memory.refreshArticle(watch.pageID, through: network) } }
                                    .disabled(network.mode == .offline || memory.checking)
                                Button("Unfollow article", role: .destructive) {
                                    memory.change { try $0.unfollowArticle(watch.pageID) }
                                    memory.schedule(network.mode)
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle("Memory")
            .toolbar {EditButton()}
            .alert("Delete this private note?",isPresented:$showingDeleteConfirmation) {
                Button("Cancel",role:.cancel) {noteToDelete=nil}
                Button("Delete note",role:.destructive) {
                    if let id=noteToDelete {memory.change {try $0.remove(id)}}
                    noteToDelete=nil
                }
            } message: {
                Text("This removes the note from Bolt on this iPhone.")
            }
        }
    }
}
