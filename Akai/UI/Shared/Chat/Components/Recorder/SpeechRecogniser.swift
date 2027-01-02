//
//  SpeechRecogniser.swift
//  Enchanted
//
//  Created by Augustinas Malinauskas on 21/12/2023.
//  Modified for Akai by Andrei Kireyeu, 2026.
//

import Foundation
import AVFoundation
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

@MainActor
final class SpeechRecognizer: ObservableObject {
    enum State: Equatable {
        case idle
        case starting
        case recording
        case transcribing
    }

    @Published private(set) var state: State = .idle
    private(set) var transcript = ""
    @Published var failure: DictationFailure?
    private(set) var level: Float = 0

    private var io: SpeechAudioIO?
    private var engine: DictationEngine?
    private var finishing: Task<Void, Never>?
    private var activity = VoiceActivityDetector()
    private var onUpdate: ((String) -> Void)?
    private var recordedSeconds: Double = 0
    private var unrecognised: Data?
    private var interruption: NSObjectProtocol?

    private static let longest = Double(ServerBatchDictation.longestMinutes * 60 - 1)

    var isActive: Bool {
        state != .idle
    }

    var usesServer: Bool {
        engine.map { $0.kind == .serverBatch } ?? false
    }

    func start(onUpdate: @escaping (String) -> Void) async -> Bool {
        guard state == .idle else { return false }
        state = .starting
        transcript = ""
        recordedSeconds = 0
        unrecognised = nil
        self.onUpdate = onUpdate
        var made: DictationEngine?
        var opened: SpeechAudioIO?
        do {
            await SpeechSynthesizer.shared.stopSpeaking()
            let speechAuthorized = try await DictationEngines.prepare()
            guard state == .starting else { return false }
            let engine = try DictationEngines.make(speechAuthorized: speechAuthorized)
            made = engine
            let io = SpeechAudioIO(voiceProcessing: false, playback: false)
            opened = io
            engine.onPartial = { [weak self] text in
                guard let self, self.state == .recording else { return }
                self.transcript = text
                self.onUpdate?(text)
            }
            engine.onEnded = { [weak self] result in
                self?.ended(result)
            }
            activity.reset()
            io.onLevel = { @Sendable [weak self] level, duration in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.heard(level: level, duration: duration)
                    }
                }
            }
            io.onFailure = { @Sendable [weak self] error in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated {
                        self?.audioFailed(error)
                    }
                }
            }
            try engine.start()
            io.attach({ @Sendable buffer in
                engine.append(buffer)
            }, preroll: false)
            SpeechPlaybackSession.taken()
            try io.start()
            self.engine = engine
            self.io = io
            state = .recording
#if os(iOS)
            interruption = SpeechInterruption.observe { [weak self] in
                self?.stop(.interrupted)
            }
#endif
            return true
        } catch {
            made?.cancel()
            opened?.stop()
            state = .idle
            show(error)
            return false
        }
    }

    private func heard(level: Float, duration: Double) {
        guard state == .recording else { return }
        self.level = VoiceActivityDetector.normalized(level)
        if activity.process(level: level, duration: duration) == .started {
            engine?.noteSpeech()
        }
        recordedSeconds += duration
        if recordedSeconds >= Self.longest {
            stop(.limit)
        }
    }

    private func ended(_ result: Result<String, Error>) {
        guard state == .recording else { return }
        stopAudio()
        switch result {
        case .success(let text):
            if !text.isEmpty {
                transcript = text
                onUpdate?(text)
            }
        case .failure(let error):
            if !(error is CancellationError) {
                show(error, recorded: engine?.recorded)
            }
        }
        engine = nil
        state = .idle
    }

    private func audioFailed(_ error: Error) {
        stop(.microphone)
    }

    func stop(_ reason: DictationStop? = nil) {
        guard state == .recording, let engine else {
            if state == .starting {
                state = .idle
            }
            return
        }
        stopAudio()
        transcribe(engine, reason: reason)
    }

    private func transcribe(_ engine: DictationEngine, reason: DictationStop? = nil) {
        state = .transcribing
        finishing = Task { [weak self] in
            var problem: Error?
            do {
                let text = try await engine.finish()
                guard let self, !Task.isCancelled else { return }
                if !text.isEmpty {
                    self.transcript = text
                    self.onUpdate?(text)
                }
            } catch {
                problem = error
            }
            guard let self, !Task.isCancelled else { return }
            self.engine = nil
            self.finishing = nil
            self.state = .idle
            if let problem, !(problem is CancellationError) {
                self.show(problem, recorded: engine.recorded)
            } else if let reason {
                self.failure = DictationFailure(reason)
            }
        }
    }

    func retry() {
        guard state == .idle, let recorded = unrecognised else { return }
        unrecognised = nil
        do {
            let engine = try DictationEngines.make(speechAuthorized: DictationEngines.speechAuthorized, allowStreaming: false)
            try engine.start()
            engine.append(recorded: recorded)
            engine.noteSpeech()
            self.engine = engine
            transcribe(engine)
        } catch {
            show(error, recorded: recorded)
        }
    }

    func discard() {
        unrecognised = nil
    }

    func cancel() {
        unrecognised = nil
        finishing?.cancel()
        finishing = nil
        engine?.cancel()
        engine = nil
        stopAudio()
        state = .idle
    }

    private func stopAudio() {
        if let interruption {
            NotificationCenter.default.removeObserver(interruption)
        }
        interruption = nil
        io?.detach()
        io?.stop()
        io = nil
        level = 0
    }

    private func show(_ error: Error, recorded: Data? = nil) {
        if case DictationError.nothingRecognised = error {
            return
        }
        if let recorded, recorded.count >= ServerBatchDictation.sampleRate {
            unrecognised = recorded
            failure = DictationFailure(error, partial: !transcript.isEmpty)
        } else {
            failure = DictationFailure(error)
        }
    }
}

enum DictationStop {
    case interrupted
    case microphone
    case limit
}

struct DictationFailure: Identifiable, Equatable {
    enum Setting: Equatable {
        case microphone
        case speechRecognition
    }

    let id = UUID()
    let title: String
    let message: String
    let setting: Setting?
    var canRetry = false

    init(_ reason: DictationStop) {
        title = String(localized: "Recording stopped")
        setting = nil
        switch reason {
        case .interrupted:
            message = String(localized: "A call or another app took the microphone. To continue, start dictation again.")
        case .microphone:
            message = String(localized: "The microphone stopped working. To continue, start dictation again.")
        case .limit:
            message = String(localized: "One dictation can last up to \(ServerBatchDictation.longestMinutes) minutes. To continue, start dictation again.")
        }
    }

    init(_ error: Error, partial: Bool) {
        title = partial ? String(localized: "Not everything was transcribed") : String(localized: "Could not transcribe")
        let cause: Error
        if case HubError.server(_, let code, _) = error, code != "too_large" {
            cause = StreamingDictationError.server("recognition_failed")
        } else {
            cause = error
        }
        message = cause.localizedDescription + "\n" + String(localized: "The recording is kept, you can try again.")
        setting = nil
        canRetry = true
    }

    init(_ error: Error) {
        switch error {
        case DictationError.microphoneDenied:
            title = String(localized: "Microphone access is off")
            setting = .microphone
        case DictationError.unavailable:
            title = String(localized: "Dictation is unavailable")
            setting = .speechRecognition
        case DictationError.noMicrophone:
            title = String(localized: "Dictation is unavailable")
            setting = nil
        default:
            title = String(localized: "Could not transcribe")
            setting = nil
        }
        message = error.localizedDescription
    }

    var openSettingsTitle: String {
#if os(macOS)
        String(localized: "Open System Settings")
#else
        String(localized: "Open Settings")
#endif
    }

    func openSettings() {
#if os(iOS)
        if let url = URL(string: UIApplication.openSettingsURLString) {
            UIApplication.shared.open(url)
        }
#elseif os(macOS)
        let pane = setting == .speechRecognition ? "Privacy_SpeechRecognition" : "Privacy_Microphone"
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)") {
            NSWorkspace.shared.open(url)
        }
#endif
    }
}
