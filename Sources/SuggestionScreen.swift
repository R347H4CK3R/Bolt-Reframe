import UIKit
import SwiftUI

struct SuggestionScreen: View {
    @EnvironmentObject private var network: BoltNetwork
    @AppStorage("bolt.suggestions.autoLocal") private var autoLocal = false
    @AppStorage("bolt.suggestions.lastLocalChange") private var lastLocalChange = ""
    @AppStorage("bolt.chat.largeText") private var largeChatText = BoltCandidateDefaults.largeChatText
    @State private var store: BoltSuggestionStore?
    @State private var kind = BoltSuggestionKind.feature
    @State private var text = ""
    @State private var acceptance = ""
    @State private var feedback: String?
    @State private var pendingRemoval: BoltSuggestion?
    @State private var confirmRemoval = false
    @State private var candidateText: BoltCandidateChatText = .standard

    var body: some View {
        List {
            Section {
                Picker("Suggestion type", selection: $kind) {
                    ForEach(BoltSuggestionKind.allCases) { Text($0.rawValue).tag($0) }
                }
                TextField("What should Bolt do differently?", text: $text, axis: .vertical)
                    .lineLimit(3...6)
                    .accessibilityIdentifier("bolt-suggestion-text")
                TextField("How should Bolt verify it? (optional)", text: $acceptance, axis: .vertical)
                    .lineLimit(1...3)
                    .accessibilityIdentifier("bolt-suggestion-acceptance")
                if let change = BoltSuggestionQuickChange.explicit(text) {
                    Button(change.label, systemImage: "checkmark.circle") { apply(change) }
                }
                Button("Save private draft", systemImage: "tray.and.arrow.down", action: save)
                    .disabled(store == nil || (try? BoltSuggestionStore.clean(text)) == nil)
                if let feedback { Text(feedback).font(.footnote).foregroundStyle(.secondary) }
            } header: {
                Text("Suggest a change")
            } footer: {
                Text("This stays on your iPhone. Sharing a draft does not change, build, or publish Bolt.")
            }

            Section {
                Toggle("Apply supported improvements automatically", isOn: $autoLocal)
                    .accessibilityIdentifier("bolt-suggestions-auto-local")
                if !lastLocalChange.isEmpty {
                    LabeledContent("Last local change", value: lastLocalChange)
                }
                Toggle("Larger chat text", isOn: $largeChatText)
                    .accessibilityIdentifier("bolt-large-chat-text")
            } header: {
                Text("Change now")
            } footer: {
                Text("Auto-apply is off by default. When enabled, saving a matching request can change chat text size. Network settings, downloads, and new builds are never changed automatically.")
            }

            Section {
                Picker("Default text in the next build", selection: $candidateText) {
                    ForEach(BoltCandidateChatText.allCases) { option in
                        Text(option.label).tag(option)
                    }
                }
                ShareLink(item: candidateText.requestJSON) {
                    Label("Share build request", systemImage: "shippingbox")
                }
            } header: {
                Text("Request a test build")
            } footer: {
                Text("Sends only the selected default, not your drafts. Existing chat text preferences stay in place. This request does not publish an update.")
            }

            Section("Saved drafts") {
                if store?.drafts.isEmpty ?? true {
                    Text("No saved suggestions yet.").foregroundStyle(.secondary)
                }
                ForEach(store?.drafts ?? []) { draft in
                    VStack(alignment: .leading, spacing: 7) {
                        Text(draft.kind.rawValue).font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        Text(draft.text).textSelection(.enabled)
                        if let verify = draft.acceptance { Text("Check: " + verify).font(.caption) }
                        Button("Copy request", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = draft.implementationRequest
                            feedback = "Copied. Paste it in your Bolt project conversation when ready."
                        }
                        .buttonStyle(.borderless)
                        ShareLink(item: draft.sharedText) { Label("Share this draft", systemImage: "square.and.arrow.up") }
                        Button("Delete draft", role: .destructive) {
                            pendingRemoval = draft
                            confirmRemoval = true
                        }
                        .buttonStyle(.borderless)
                        .accessibilityIdentifier("bolt-remove-draft")
                    }
                    .padding(.vertical, 4)
                }
            }
        }
        .navigationTitle("Suggestions")
        .task {
            guard store == nil else { return }
            do {
                store = try BoltSuggestionStore.open(Storage.home().appendingPathComponent("Suggestions/drafts.json"))
            } catch {
                feedback = "Couldn’t open your drafts. Nothing was overwritten."
            }
        }
        .alert("Delete this draft?", isPresented: $confirmRemoval, presenting: pendingRemoval) { draft in
            Button("Cancel", role: .cancel) { pendingRemoval = nil }
            Button("Confirm deletion", role: .destructive) { remove(draft.id) }
        } message: { _ in
            Text("This only removes the local copy on this iPhone.")
        }
    }

    private func save() {
        guard var next = store else { return }
        do {
            let quickChange = BoltSuggestionQuickChange.automatic(text, enabled: autoLocal)
            try next.add(kind, text: text, acceptance: acceptance, at: Date())
            store = next
            text = ""
            acceptance = ""
            if let quickChange { apply(quickChange) }
            else { feedback = "Saved on this iPhone." }
        } catch { feedback = error.localizedDescription }
    }

    private func apply(_ change: BoltSuggestionQuickChange) {
        switch change {
        case .largerChat: largeChatText = true
        case .standardChat: largeChatText = false
        case .offline: network.set(.offline)
        case .online: network.set(.auto)
        }
        lastLocalChange = change.label
        feedback = "Updated on this iPhone. You can change it back anytime."
    }

    private func remove(_ id: UUID) {
        defer { pendingRemoval = nil }
        guard var next = store else { return }
        do {
            try next.remove(id)
            store = next
            feedback = "Draft deleted."
        } catch { feedback = error.localizedDescription }
    }
}
