import Foundation
import AVFoundation

enum SpeechReadingResult {
    case finished
    case failed(started: Bool)
}

@MainActor
final class ServerSpeechReader {
    static let audioFormat = "pcm"

    private let format = AVAudioFormat(standardFormatWithSampleRate: 24000, channels: 1)!
    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var observers: [NSObjectProtocol] = []
    private var task: Task<Void, Never>?
    private var completion: ((SpeechReadingResult) -> Void)?
    private var generation = 0
    private var schedule = 0
    private var queue = SpeechPlaybackQueue()
    private var played = false
    private var streamDone = false
    private var streamFailed = false
    private var remainder = Data()

    var isActive: Bool {
        completion != nil
    }

    func read(_ text: String, client: HubClient, voice: SpeechVoice, completion: @escaping (SpeechReadingResult) -> Void) {
        stop()
        let current = generation
        self.completion = completion
        let stream = client.speechSay(text: text, voice: voice, format: Self.audioFormat)
        task = Task { [weak self] in
            var failed = false
            do {
                for try await data in stream {
                    guard let self, current == self.generation else { return }
                    self.enqueue(data)
                }
            } catch {
                failed = true
            }
            self?.streamEnded(current, failed: failed)
        }
    }

    func stop() {
        generation += 1
        task?.cancel()
        task = nil
        close()
        completion = nil
        queue.removeAll()
        played = false
        streamDone = false
        streamFailed = false
        remainder = Data()
    }

    private func close() {
        schedule += 1
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
        }
        observers = []
        player?.stop()
        engine?.stop()
        player = nil
        engine = nil
    }

    private func enqueue(_ data: Data) {
        var bytes = remainder
        bytes.append(data)
        let usable = bytes.count - bytes.count % 2
        remainder = usable < bytes.count ? Data(bytes.suffix(1)) : Data()
        guard usable > 0, let buffer = Self.buffer(Data(bytes.prefix(usable)), format: format) else { return }
        if engine == nil {
            SpeechPlaybackSession.begin()
            guard open() else {
                finish(.failed(started: played))
                return
            }
        }
        played = true
        let running = engine?.isRunning == true
        let id = queue.add(buffer, at: running ? SpeechPlaybackQueue.now : nil)
        if running {
            play(buffer, id: id)
        }
    }

    private func open() -> Bool {
        let engine = AVAudioEngine()
        let player = AVAudioPlayerNode()
        engine.attach(player)
        engine.connect(player, to: engine.mainMixerNode, format: format)
        engine.prepare()
        do {
            try engine.start()
        } catch {
            return false
        }
        player.play()
        self.engine = engine
        self.player = player
        observers = [NotificationCenter.default.addObserver(forName: .AVAudioEngineConfigurationChange, object: engine, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.reopen()
            }
        }]
#if os(iOS)
        observers.append(SpeechInterruption.observe { [weak self] in
            self?.finish(.finished)
        })
        observers.append(SpeechInterruption.observeUnplugged { [weak self] in
            self?.finish(.finished)
        })
#endif
        return true
    }

    private func reopen() {
        guard isActive, engine != nil else { return }
        let stopped = SpeechPlaybackQueue.now
        close()
        guard open() else {
            finish(.failed(started: played))
            return
        }
        for entry in queue.resume(stoppedAt: stopped, at: SpeechPlaybackQueue.now) {
            play(entry.buffer, id: entry.id)
        }
    }

    private func play(_ buffer: AVAudioPCMBuffer, id: Int) {
        let current = schedule
        player?.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { @Sendable [weak self] _ in
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self?.bufferPlayed(id, schedule: current)
                }
            }
        }
    }

    private func bufferPlayed(_ id: Int, schedule current: Int) {
        guard current == schedule else { return }
        _ = queue.played(id, at: SpeechPlaybackQueue.now)
        check()
    }

    private func streamEnded(_ current: Int, failed: Bool) {
        guard current == generation else { return }
        streamDone = true
        streamFailed = failed
        check()
    }

    private func check() {
        guard streamDone, queue.isEmpty else { return }
        finish(streamFailed || !played ? .failed(started: played) : .finished)
    }

    private func finish(_ result: SpeechReadingResult) {
        let completion = completion
        stop()
        SpeechPlaybackSession.end()
        completion?(result)
    }

    private static func buffer(_ data: Data, format: AVAudioFormat) -> AVAudioPCMBuffer? {
        let frames = data.count / 2
        guard frames > 0,
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)),
              let channel = buffer.floatChannelData?[0] else { return nil }
        data.withUnsafeBytes { raw in
            for index in 0..<frames {
                channel[index] = Float(Int16(littleEndian: raw.loadUnaligned(fromByteOffset: index * 2, as: Int16.self))) / 32768
            }
        }
        buffer.frameLength = AVAudioFrameCount(frames)
        return buffer
    }
}
