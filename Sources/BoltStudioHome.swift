import SwiftUI
import UIKit

@MainActor
struct BoltStudioHome: View {
    private struct VisualDraft: Identifiable {
        let id = UUID()
        let prompt: String
        let opensBoard: Bool
    }

    @State private var mode: BoltStudioMode = .write
    @State private var brief = ""
    @State private var result = ""
    @State private var notice: String?
    @State private var work: Task<Void, Never>?
    @State private var visual: VisualDraft?

    var body: some View {
        Form {
            Section {
                Label("Bolt Studio", systemImage: "sparkles").font(.largeTitle.bold())
                Text("Draft with Bolt’s local AI, or plan visuals in the offline studio.")
                    .foregroundStyle(.secondary)
                NavigationLink {
                    BoltPhotoScreen()
                } label: {
                    Label("AI Photo · Local model", systemImage: "camera.aperture")
                }
                .accessibilityIdentifier("bolt-studio-ai-photo")
                Button("Photo · Offline illustration", systemImage: "photo") {
                    visual = .init(prompt: "", opensBoard: false)
                }
                Button("Video · Storyboard of stills", systemImage: "film") {
                    visual = .init(prompt: "", opensBoard: true)
                }
            } header: { Text("Make something") } footer: {
                Text("Illustration and storyboard do not yet generate AI photos or video.")
            }
            Section("AI drafting · On this iPhone") {
                Picker("Mode", selection: $mode) {
                    ForEach(BoltStudioMode.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .disabled(work != nil)
                .accessibilityIdentifier("bolt-studio-mode")
                TextField("Describe what you want to make", text: $brief, axis: .vertical)
                    .lineLimit(3...7)
                    .disabled(work != nil)
                    .accessibilityIdentifier("bolt-studio-brief")
                if let work {
                    Button("Stop generation", systemImage: "stop.fill") { work.cancel() }
                } else {
                    Button("Generate draft", systemImage: "sparkles") { generate() }
                        .disabled(brief.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("bolt-studio-generate")
                }
                if let notice { Text(notice).font(.footnote).foregroundStyle(.secondary) }
            }
            if !result.isEmpty {
                Section("Draft") {
                    Text(result).textSelection(.enabled)
                        .accessibilityIdentifier("bolt-studio-result")
                    Button("Copy draft", systemImage: "document.on.document") {
                        UIPasteboard.general.string = result
                        notice = "Draft copied."
                    }
                    ShareLink(item: result) { Label("Share draft", systemImage: "square.and.arrow.up") }
                    if mode == .prompt {
                        Button("Open in illustration studio", systemImage: "photo.badge.plus") {
                            visual = .init(prompt: result, opensBoard: false)
                        }
                    }
                }
            }
        }
        .navigationTitle("Studio")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $visual) { item in
            BoltImageStudioView(prompt: item.prompt, opensBoard: item.opensBoard)
        }
        .onChange(of: mode) { _, _ in result = ""; notice = nil }
        .onDisappear { work?.cancel() }
    }

    private func generate() {
        guard work == nil else { return }
        do {
            let request = try BoltStudioDraft.make(mode, brief: brief)
            guard let file = try Storage.activeModel() else {
                notice = "No local GGUF is installed. Use the bundled IPA or import a model in Assistant."
                return
            }
            result = ""
            notice = "Generating with the local model…"
            work = Task { @MainActor in
                defer { work = nil }
                do {
                    let draft = try await LocalModel.shared.studioDraft(request, file: file)
                    try Task.checkCancellation()
                    result = draft
                    notice = "Created on this iPhone."
                } catch is CancellationError {
                    notice = "Generation stopped."
                } catch {
                    notice = error.localizedDescription
                }
            }
        } catch {
            notice = error.localizedDescription
        }
    }
}
