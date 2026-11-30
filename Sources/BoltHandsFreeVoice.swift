import Combine
import Foundation
import UIKit
@preconcurrency import AVFoundation
@preconcurrency import Speech

/// The microphone tap only touches the request while it is active and returns level as a value.
private final class BoltVoiceInput: @unchecked Sendable {
    private let lock = NSLock()
    private let request: SFSpeechAudioBufferRecognitionRequest
    private var open = true

    init(_ request: SFSpeechAudioBufferRecognitionRequest) { self.request = request }

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock()
        defer { lock.unlock() }
        if open { request.append(buffer) }
    }

    func end() {
        lock.lock()
        defer { lock.unlock() }
        if open { open = false; request.endAudio() }
    }
}

private final class BoltVoiceDelegate: NSObject, AVSpeechSynthesizerDelegate {
    let id: UUID
    let ended: @MainActor @Sendable (UUID, Bool) -> Void

    init(id: UUID, ended: @escaping @MainActor @Sendable (UUID, Bool) -> Void) {
        self.id = id
        self.ended = ended
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let action = ended
        let id = id
        Task { @MainActor in action(id, true) }
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        let action = ended
        let id = id
        Task { @MainActor in action(id, false) }
    }
}

private final class BoltVoiceInterruption {
    private var tokens: [any NSObjectProtocol] = []

    init(onBegan: @escaping @MainActor @Sendable () -> Void,
         onRouteLost: @escaping @MainActor @Sendable () -> Void) {
        tokens.append(NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: nil
        ) { note in
            guard note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt ==
                AVAudioSession.InterruptionType.began.rawValue else { return }
            Task { @MainActor in onBegan() }
        })
        tokens.append(NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification, object: nil, queue: nil
        ) { note in
            guard let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt,
                  [AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue,
                   AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue,
                   AVAudioSession.RouteChangeReason.noSuitableRouteForCategory.rawValue].contains(reason) else { return }
            Task { @MainActor in onRouteLost() }
        })
    }

    deinit { for token in tokens { NotificationCenter.default.removeObserver(token) } }
}

@MainActor
final class BoltHandsFreeVoice: ObservableObject {
    @Published private(set) var active = false
    @Published private(set) var status = "Voice is off"

    private var awaitingPermission = false
    private var turn: (@MainActor (String) -> Void)?
    private var lifetime: UUID?
    private var captureID: UUID?
    private var speakingID: UUID?
    private var audioActive = false
    private var ownsSpeakerOverride = false
    private var engine: AVAudioEngine?
    private var tapInstalled = false
    private var input: BoltVoiceInput?
    private var recognition: SFSpeechRecognitionTask?
    private var recognizer: SFSpeechRecognizer?
    private var silence: Task<Void, Never>?
    private var finalizer: Task<Void, Never>?
    private var playbackTimeout: Task<Void, Never>?
    private var speech: AVSpeechSynthesizer?
    private var speechDelegate: BoltVoiceDelegate?
    private var observer: BoltVoiceInterruption?
    private var transcript = ""
    private var began = ContinuousClock().now
    private var lastAudio = ContinuousClock().now
    private var listening = false

    init() {
        observer = BoltVoiceInterruption(onBegan: { [weak self] in
            guard let self, self.active else { return }
            self.stop(reason: "Voice was interrupted. Tap the mic to restart.")
        }, onRouteLost: { [weak self] in
            guard let self, self.active else { return }
            self.stop(reason: "The audio route changed. Tap the mic to restart.")
        })
    }

    func start(turn: @escaping @MainActor (String) -> Void) async {
        guard !active, UIApplication.shared.applicationState == .active else { return }
        let id = UUID()
        lifetime = id
        self.turn = turn
        active = true
        awaitingPermission = true
        status = "Checking voice permissions…"
        let speechAllowed = await Self.authorizeSpeech()
        guard lifetime == id else { return }
        guard speechAllowed else { stop(reason: "Allow Speech Recognition in iOS Settings."); return }
        let micAllowed = await AVAudioApplication.requestRecordPermission()
        guard lifetime == id else { return }
        guard micAllowed else { stop(reason: "Allow Microphone in iOS Settings."); return }

        // The app may briefly be inactive as the system dismisses its permission sheet.
        for _ in 0..<15 where UIApplication.shared.applicationState != .active {
            guard lifetime == id, UIApplication.shared.applicationState != .background else { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard lifetime == id else { return }
        awaitingPermission = false
        beginCapture()
    }

    func stop(reason: String = "Voice is off") {
        lifetime = nil
        awaitingPermission = false
        turn = nil
        active = false
        status = reason
        cancelCapture()
        speakingID = nil
        playbackTimeout?.cancel()
        playbackTimeout = nil
        speech?.delegate = nil
        speech?.stopSpeaking(at: .immediate)
        speech = nil
        speechDelegate = nil
        deactivateSession()
    }

    func becameInactive() {
        if active && !awaitingPermission { stop() }
    }

    func respond(_ reply: String?) {
        guard active, captureID == nil, speakingID == nil else { return }
        guard let reply, !reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            stop(reason: "Bolt couldn’t answer. Tap the mic to restart.")
            return
        }
        guard UIApplication.shared.applicationState == .active else { stop(); return }
        let installed = AVSpeechSynthesisVoice.speechVoices()
        let code = Locale.current.language.languageCode?.identifier
        let voice = installed.first { Locale(identifier: $0.language).language.languageCode?.identifier == code }
            ?? installed.first { $0.language == "en-US" }
        guard let voice else { stop(reason: "No installed iOS voice is available."); return }

        do {
            try activateAudio()
            let session = AVAudioSession.sharedInstance()
            let route = session.currentRoute
            let builtInOutput = !route.outputs.isEmpty && route.outputs.allSatisfy {
                $0.portType == .builtInReceiver || $0.portType == .builtInSpeaker
            }
            let builtInInput = !route.inputs.isEmpty && route.inputs.allSatisfy { $0.portType == .builtInMic }
            if builtInOutput && builtInInput {
                do {
                    try session.overrideOutputAudioPort(.speaker)
                    ownsSpeakerOverride = true
                } catch { /* The system-selected route stays available. */ }
            }
        } catch {
            stop(reason: "Couldn’t open the audio output.")
            return
        }

        let id = UUID()
        let delegate = BoltVoiceDelegate(id: id) { [weak self] token, completed in
            guard let self, self.speakingID == token, self.active else { return }
            self.speakingID = nil
            self.playbackTimeout?.cancel()
            self.playbackTimeout = nil
            self.speech = nil
            self.speechDelegate = nil
            self.deactivateSession()
            if completed { self.beginCapture() }
            else { self.stop(reason: "Speech stopped. Tap the mic to restart.") }
        }
        let speech = AVSpeechSynthesizer()
        speech.usesApplicationAudioSession = true
        speech.delegate = delegate
        let utterance = AVSpeechUtterance(string: String(reply.prefix(4_000)))
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        self.speech = speech
        speechDelegate = delegate
        speakingID = id
        status = "Speaking… mic paused"
        speech.speak(utterance)
        playbackTimeout = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(210)) } catch { return }
            guard let self, self.speakingID == id else { return }
            self.stop(reason: "Speech timed out. Tap the mic to restart.")
        }
    }

    private func activateAudio() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .default, options: [.allowBluetooth, .allowBluetoothA2DP])
        try session.setActive(true)
        audioActive = true
    }

    private func deactivateSession() {
        guard audioActive else { return }
        audioActive = false
        let session = AVAudioSession.sharedInstance()
        if ownsSpeakerOverride {
            ownsSpeakerOverride = false
            try? session.overrideOutputAudioPort(.none)
        }
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func beginCapture() {
        guard active, captureID == nil, speakingID == nil else { return }
        guard UIApplication.shared.applicationState == .active else { stop(); return }
        guard let recognizer = SFSpeechRecognizer(locale: .current),
              recognizer.supportsOnDeviceRecognition, recognizer.isAvailable else {
            stop(reason: "Offline recognition isn’t available for this iPhone language. Type instead.")
            return
        }

        do {
            try activateAudio()
            let engine = AVAudioEngine()
            self.engine = engine
            let node = engine.inputNode
            let format = node.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                stop(reason: "No microphone input is available.")
                return
            }
            let id = UUID()
            let request = SFSpeechAudioBufferRecognitionRequest()
            request.requiresOnDeviceRecognition = true
            request.shouldReportPartialResults = true
            request.taskHint = .dictation
            let input = BoltVoiceInput(request)
            self.input = input
            self.recognizer = recognizer
            captureID = id
            transcript = ""
            began = ContinuousClock().now
            lastAudio = began

            node.installTap(onBus: 0, bufferSize: 1_024, format: format, block: Self.tap(input) { [weak self] in
                guard let self, self.captureID == id, self.listening else { return }
                self.lastAudio = ContinuousClock().now
            })
            tapInstalled = true
            recognition = recognizer.recognitionTask(with: request,
                resultHandler: Self.recognized { [weak self] text, final, failed in
                    guard let self, self.captureID == id else { return }
                    if let text {
                        let portion = String(text.prefix(850))
                        if portion != self.transcript { self.lastAudio = ContinuousClock().now }
                        self.transcript = portion
                    }
                    if failed && self.listening {
                        self.stop(reason: "Offline recognition stopped. Tap the mic to restart.")
                    } else if final || failed {
                        self.completeCapture(id: id)
                    }
                })
            engine.prepare()
            try engine.start()
            listening = true
            status = "Listening… pause to send"
            silence = Task { @MainActor [weak self] in
                while !Task.isCancelled {
                    do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
                    guard let self, self.captureID == id, self.listening else { return }
                    let now = ContinuousClock().now
                    if now - self.began >= .seconds(45)
                        || (self.transcript.isEmpty && now - self.began >= .seconds(15))
                        || (!self.transcript.isEmpty && now - self.lastAudio >= .milliseconds(1_200)) {
                        self.endAudio()
                        self.finalizer = Task { @MainActor [weak self] in
                            do { try await Task.sleep(for: .milliseconds(800)) } catch { return }
                            self?.completeCapture(id: id)
                        }
                        return
                    }
                }
            }
        } catch {
            stop(reason: "Couldn’t open the microphone.")
        }
    }

    private func completeCapture(id: UUID) {
        guard active, captureID == id else { return }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        cancelCapture()
        deactivateSession()
        guard !text.isEmpty else { stop(reason: "No speech heard. Tap the mic to restart."); return }
        guard UIApplication.shared.applicationState == .active else { stop(); return }
        status = "Thinking… mic paused"
        turn?(text)
    }

    private func endAudio() {
        listening = false
        engine?.stop()
        if tapInstalled { engine?.inputNode.removeTap(onBus: 0) }
        tapInstalled = false
        engine = nil
        input?.end()
        input = nil
    }

    private func cancelCapture() {
        captureID = nil
        silence?.cancel()
        silence = nil
        finalizer?.cancel()
        finalizer = nil
        endAudio()
        recognition?.cancel()
        recognition = nil
        recognizer = nil
        transcript = ""
    }

    private nonisolated static func authorizeSpeech() async -> Bool {
        await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status == .authorized)
            }
        }
    }

    private nonisolated static func tap(
        _ input: BoltVoiceInput, heard: @escaping @MainActor @Sendable () -> Void
    ) -> AVAudioNodeTapBlock {
        { buffer, _ in
            input.append(buffer)
            guard let channel = buffer.floatChannelData?.pointee, buffer.frameLength > 0 else { return }
            let count = Int(buffer.frameLength)
            let stride = buffer.stride
            var squares = 0.0
            for index in Swift.stride(from: 0, to: count, by: 8) {
                let sample = Double(channel[index * stride])
                squares += sample * sample
            }
            if sqrt(squares / Double((count + 7) / 8)) >= 0.013 {
                Task { @MainActor in heard() }
            }
        }
    }

    private nonisolated static func recognized(
        _ update: @escaping @MainActor @Sendable (String?, Bool, Bool) -> Void
    ) -> @Sendable (SFSpeechRecognitionResult?, Error?) -> Void {
        { result, error in
            let text = result?.bestTranscription.formattedString
            let final = result?.isFinal == true
            let failed = error != nil
            Task { @MainActor in update(text, final, failed) }
        }
    }
}
