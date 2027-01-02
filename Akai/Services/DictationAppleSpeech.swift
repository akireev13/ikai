import Foundation
import AVFoundation
import Speech

final class AppleSpeechDictation: DictationEngine, @unchecked Sendable {
    let kind = DictationEngineKind.appleSpeech
    var onPartial: ((String) -> Void)?
    var onEnded: ((Result<String, Error>) -> Void)?

    private let recognizer: SFSpeechRecognizer
    private let lock = SpeechLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var text = ""
    private var outcome: Result<String, Error>?
    private var waiter: CheckedContinuation<String, Error>?
    private var finishing = false
    private var progress = Date()
    private var heardSeconds: Double = 0

    init?(locale: Locale) {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized,
              let recognizer = SFSpeechRecognizer(locale: locale),
              recognizer.isAvailable else { return nil }
        self.recognizer = recognizer
    }

    func start() throws {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.taskHint = .dictation
        request.addsPunctuation = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = true
        }
        lock.run {
            self.request = request
        }
        let task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            self?.handle(result: result, error: error)
        }
        lock.run {
            self.task = task
        }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        let request: SFSpeechAudioBufferRecognitionRequest? = lock.run {
            heardSeconds += Double(buffer.frameLength) / max(buffer.format.sampleRate, 1)
            return outcome == nil ? self.request : nil
        }
        request?.append(buffer)
    }

    private func handle(result: SFSpeechRecognitionResult?, error: Error?) {
        if let result {
            let transcript = result.bestTranscription.formattedString
            lock.run {
                text = transcript
                progress = Date()
            }
            DispatchQueue.main.async { [weak self] in
                self?.onPartial?(transcript)
            }
            if result.isFinal {
                resolve(.success(transcript))
                return
            }
        }
        if let error {
            let current = lock.run { text }
            resolve(!current.isEmpty && Self.isSilence(error) ? .success(current) : .failure(error))
        }
    }

    private static func isSilence(_ error: Error) -> Bool {
        let error = error as NSError
        return error.domain == "kAFAssistantErrorDomain" && error.code == 1110
    }

    private func resolve(_ result: Result<String, Error>) {
        let (waiter, notify): (CheckedContinuation<String, Error>?, Bool) = lock.run {
            guard outcome == nil else { return (nil, false) }
            outcome = result
            let waiter = self.waiter
            self.waiter = nil
            return (waiter, !finishing)
        }
        if let waiter {
            waiter.resume(with: result)
        } else if notify {
            DispatchQueue.main.async { [weak self] in
                self?.onEnded?(result)
            }
        }
    }

    func finish() async throws -> String {
        let (request, done): (SFSpeechAudioBufferRecognitionRequest?, Result<String, Error>?) = lock.run {
            finishing = true
            progress = Date()
            return (self.request, outcome)
        }
        if let done {
            return try done.get().trimmingCharacters(in: .whitespacesAndNewlines)
        }
        request?.endAudio()
        let timeout = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                guard let self, !Task.isCancelled else { return }
                let (idle, patience, current, task) = self.lock.run {
                    (Date().timeIntervalSince(self.progress), min(3 + self.heardSeconds * 0.05, 20), self.text, self.task)
                }
                guard idle >= patience else { continue }
                self.resolve(current.isEmpty ? .success("") : .failure(DictationError.unfinished))
                task?.cancel()
                return
            }
        }
        defer {
            timeout.cancel()
        }
        let text = try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<String, Error>) in
                let ready: Result<String, Error>? = lock.run {
                    if let outcome {
                        return outcome
                    }
                    waiter = continuation
                    return nil
                }
                if let ready {
                    continuation.resume(with: ready)
                }
            }
        } onCancel: {
            self.cancel()
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func cancel() {
        let (task, request): (SFSpeechRecognitionTask?, SFSpeechAudioBufferRecognitionRequest?) = lock.run {
            finishing = true
            return (self.task, self.request)
        }
        request?.endAudio()
        task?.cancel()
        resolve(.failure(CancellationError()))
    }
}
