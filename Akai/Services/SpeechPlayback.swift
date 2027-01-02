import Foundation
import AVFoundation

struct SpeechPlaybackQueue {
    struct Entry {
        let id: Int
        var buffer: AVAudioPCMBuffer
        let completion: () -> Void
    }

    static let overlap: TimeInterval = 0.3
    static let shortest: AVAudioFrameCount = 1200

    private var entries: [Entry] = []
    private var counter = 0
    private var headStarted: TimeInterval?

    static var now: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }

    var isEmpty: Bool {
        entries.isEmpty
    }

    mutating func add(_ buffer: AVAudioPCMBuffer, at time: TimeInterval?, completion: @escaping () -> Void = {}) -> Int {
        counter += 1
        if entries.isEmpty {
            headStarted = time
        }
        entries.append(Entry(id: counter, buffer: buffer, completion: completion))
        return counter
    }

    mutating func played(_ id: Int, at time: TimeInterval) -> (() -> Void)? {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return nil }
        headStarted = time
        return entries.remove(at: index).completion
    }

    mutating func resume(stoppedAt stopped: TimeInterval, at time: TimeInterval) -> [Entry] {
        if let head = entries.first, let headStarted {
            let elapsed = max(stopped - headStarted - Self.overlap, 0)
            let frames = AVAudioFrameCount(min(elapsed * head.buffer.format.sampleRate, Double(head.buffer.frameLength)))
            if let rest = Self.tail(of: head.buffer, from: frames) {
                entries[0].buffer = rest
            }
        }
        headStarted = time
        return entries
    }

    mutating func removeAll() {
        entries.removeAll()
        headStarted = nil
    }

    static func tail(of buffer: AVAudioPCMBuffer, from start: AVAudioFrameCount) -> AVAudioPCMBuffer? {
        guard buffer.frameLength > shortest, !buffer.format.isInterleaved, let source = buffer.floatChannelData else { return nil }
        let first = min(start, buffer.frameLength - shortest)
        guard first > 0 else { return nil }
        let count = buffer.frameLength - first
        guard let rest = AVAudioPCMBuffer(pcmFormat: buffer.format, frameCapacity: count), let target = rest.floatChannelData else { return nil }
        for channel in 0..<Int(buffer.format.channelCount) {
            memcpy(target[channel], source[channel] + Int(first), Int(count) * MemoryLayout<Float>.size)
        }
        rest.frameLength = count
        return rest
    }
}

@MainActor
enum SpeechPlaybackSession {
    private static var turn = 0
    private static var active = false

    static func begin() {
#if os(iOS)
        turn += 1
        active = true
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .spokenAudio, options: .duckOthers)
        try? session.setActive(true)
#endif
    }

    static func taken() {
        turn += 1
        active = false
    }

    static func end() {
#if os(iOS)
        guard active else { return }
        active = false
        let current = turn
        Task {
            for delay in [0, 300, 1000] {
                if delay > 0 {
                    try? await Task.sleep(for: .milliseconds(delay))
                }
                guard turn == current else { return }
                do {
                    try AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                    return
                } catch {
                    continue
                }
            }
        }
#endif
    }
}

enum SpeechInterruption {
#if os(iOS)
    static func observe(_ began: @escaping @MainActor () -> Void) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { note in
            let raw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard raw.flatMap(AVAudioSession.InterruptionType.init(rawValue:)) == .began else { return }
            MainActor.assumeIsolated {
                began()
            }
        }
    }

    static func observeUnplugged(_ unplugged: @escaping @MainActor () -> Void) -> NSObjectProtocol {
        NotificationCenter.default.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { note in
            let raw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard raw.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:)) == .oldDeviceUnavailable else { return }
            MainActor.assumeIsolated {
                unplugged()
            }
        }
    }
#endif
}
