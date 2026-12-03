import SwiftUI
import UIKit

@MainActor
struct BoltVideoSaveScreen: View {
    let initialURL: URL?
    @EnvironmentObject private var network: BoltNetwork
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var address: String
    @State private var candidates: [URL] = []
    @State private var running: Task<Void,Never>?
    @State private var tryFinishingInBackground = false
    @State private var transferLease: BoltFiniteVideoTransferLease?
    @State private var status = "Enter a video file link or a public page."
    @State private var received = 0
    @State private var expected: Int?
    @State private var file: URL?

    init(initialURL:URL? = nil) {
        self.initialURL=initialURL
        _address=State(initialValue:initialURL?.absoluteString ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Save video with audio") {
                    TextField("HTTPS video link or public page",text:$address)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .disabled(running != nil)
                        .accessibilityIdentifier("bolt-video-address")
                    Button("Find video files",systemImage:"magnifyingglass") { find() }
                        .disabled(network.mode != .auto || running != nil || BoltMediaSource.enteredURL(address)==nil)
                    Text(network.mode == .offline ? "Select Auto to look up a video. Saved files stay available." : status)
                        .font(.footnote).accessibilityIdentifier("bolt-video-status")
                    Toggle("Try finishing when switching apps", isOn:$tryFinishingInBackground)
                        .disabled(network.mode != .auto || running != nil)
                        .accessibilityIdentifier("bolt-video-finite-background")
                    if running != nil {
                        if let expected, expected>0 {
                            ProgressView(value:min(1,Double(received)/Double(expected)))
                        } else {
                            ProgressView(received>0 ? "\(received/1_000_000) MB downloaded" : "Checking the link…")
                        }
                        Button("Cancel",role:.cancel) { cancelRunning() }
                    }
                }
                if !candidates.isEmpty {
                    Section("Choose a file to save") {
                        ForEach(candidates,id:\.self) { url in
                            Button {
                                save(url)
                            } label: {
                                VStack(alignment:.leading) {
                                    Text(String(url.lastPathComponent.prefix(90)))
                                    Text(url.host() ?? "").font(.caption).foregroundStyle(.secondary)
                                }
                            }.disabled(network.mode != .auto || running != nil)
                        }
                    }
                }
                if let file {
                    Section("Verified local file") {
                        ShareLink(item:file) { Label("Save or share video",systemImage:"square.and.arrow.up") }
                    }
                }
                Section {
                    Text("Supports direct MP4, MOV, or M4V files exposed by the page, up to 300 MB. Bolt requires both an audio and a video track. It doesn’t sign in, download protected streams, or combine separate tracks. Only save videos you’re allowed to download.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Text("The switch-apps option is off by default. iOS may allow the current download a short time to finish while you use another app. Keep the phone unlocked; it won’t keep downloading after Bolt closes or iOS ends that time.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Video Download")
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Done") { cancelRunning(); dismiss() } } }
            .task { if initialURL != nil && network.mode == .auto { find() } }
            .onChange(of:network.generation) { _,_ in cancelRunning() }
            .onChange(of:scenePhase) { _,new in
                if new == .background && transferLease?.isActive != true { cancelRunning() }
            }
            .onDisappear {
                cancelRunning()
                if let file { try? FileManager.default.removeItem(at:file) }
            }
        }
    }

    private func find() {
        guard running==nil, network.mode == .auto, let target=BoltMediaSource.enteredURL(address) else { return }
        candidates=[]; received=0; expected=nil
        status="Looking for video files…"
        running=Task { @MainActor in
            defer { running=nil }
            do {
                let found=try await network.videoCandidates(at:target)
                try Task.checkCancellation()
                guard network.mode == .auto else { throw CancellationError() }
                candidates=found
                status=found.isEmpty ? "The page didn’t expose a downloadable video file." : "Choose a video file below."
            } catch is CancellationError {
                status="Lookup cancelled."
            } catch {
                status=network.mode == .offline ? "Lookup cancelled." : "Bolt couldn’t read this public page. Try a direct video link."
            }
        }
    }

    private func cancelRunning() {
        running?.cancel()
        transferLease?.finish()
    }

    private func save(_ url:URL) {
        guard running==nil, network.mode == .auto, scenePhase == .active else { return }
        guard BoltMediaSource.isVideoFile(url) else { return }
        if tryFinishingInBackground {
            let lease = BoltFiniteVideoTransferLease(begin: { expire in
                let id = UIApplication.shared.beginBackgroundTask(withName:"Finish Bolt video", expirationHandler:expire)
                guard id != .invalid else { return nil }
                return { UIApplication.shared.endBackgroundTask(id) }
            }, onExpire: { running?.cancel() })
            if lease.didExpire { status="iOS ended the download window. Try again in Bolt."; return }
            transferLease=lease
        }
        status="Downloading, then checking the audio track…"; received=0; expected=nil
        running=Task { @MainActor in
            defer { transferLease?.finish(); transferLease=nil; running=nil }
            do {
                let saved=try await network.saveVideoWithAudio(url) { count,total in received=count; expected=total }
                guard !Task.isCancelled, network.mode == .auto else {
                    try? FileManager.default.removeItem(at:saved)
                    throw CancellationError()
                }
                if let file { try? FileManager.default.removeItem(at:file) }
                file=saved
                status="Verified video and audio. Use Save or share to keep the file."
            } catch is CancellationError {
                status=transferLease?.didExpire == true ? "iOS ended the download window. Try again in Bolt." : "Download cancelled."
            } catch let error as BoltVideoSaveError {
                status=error.localizedDescription
            } catch {
                if transferLease?.didExpire == true { status="iOS ended the download window. Try again in Bolt." }
                else { status=Task.isCancelled || network.mode == .offline ? "Download cancelled." : "Download failed. Check the link or try again." }
            }
        }
    }
}
