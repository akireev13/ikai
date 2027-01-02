import Foundation
import AVFoundation

final class GolosMic: @unchecked Sendable {
    static let shared = GolosMic()
    static let block = 3200

    private let lock = NSLock()
    private var queue = Data()
    private var position = 0
    private var targets: [ObjectIdentifier: SpeechAudioIO] = [:]
    private var thread: Thread?
    private var rate = 1.0
    private var taps = 0
    private(set) var playedSeconds = 0.0

    var speed: Double {
        get { locked { rate } }
        set { locked { rate = newValue } }
    }

    var left: Int {
        locked { queue.count - position }
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    static func samples(_ value: Int16, blocks: Int) -> Data {
        var data = Data(capacity: blocks * block)
        withUnsafeBytes(of: value.littleEndian) { raw in
            for _ in 0..<(blocks * block / 2) {
                data.append(contentsOf: raw)
            }
        }
        return data
    }

    func say(_ words: ClosedRange<Int>, silence: Double = 0) {
        var data = Data()
        for word in words {
            data.append(Self.samples(Int16(1000 + 100 * (word % 300)), blocks: 4))
            data.append(Self.samples(0, blocks: 2))
        }
        data.append(Self.samples(0, blocks: Int(silence * 10)))
        locked {
            queue.append(data)
        }
    }

    func clear() {
        locked {
            queue = Data()
            position = 0
        }
    }

    func connect(_ io: SpeechAudioIO) {
        locked {
            targets[ObjectIdentifier(io)] = io
            guard thread == nil else { return }
            let made = Thread { [weak self] in
                self?.work()
            }
            made.qualityOfService = .userInitiated
            thread = made
            made.start()
        }
    }

    func disconnect(_ io: SpeechAudioIO) {
        locked {
            targets[ObjectIdentifier(io)] = nil
        }
    }

    private func work() {
        var next = ProcessInfo.processInfo.systemUptime
        while true {
            let (chunk, ios, speed): (Data, [SpeechAudioIO], Double) = locked {
                let ios = Array(targets.values)
                guard !ios.isEmpty else { return (Data(), [], rate) }
                let end = min(position + Self.block, queue.count)
                var chunk = Data(queue[position..<end])
                position = end
                if chunk.count < Self.block {
                    chunk.append(Data(count: Self.block - chunk.count))
                }
                return (chunk, ios, rate)
            }
            if !chunk.isEmpty, let buffer = SpeechAudioIO.buffers(from: chunk).first {
                for io in ios {
                    io.capture(buffer)
                }
            }
            next += 0.1 / speed
            let wait = next - ProcessInfo.processInfo.systemUptime
            if wait > 0 {
                Thread.sleep(forTimeInterval: wait)
            } else if wait < -1 {
                next = ProcessInfo.processInfo.systemUptime
            }
        }
    }
}

final class SpeechAudioIO: @unchecked Sendable {
    static let captureFormat = RealSpeechAudioIO.captureFormat
    static let playbackFormat = RealSpeechAudioIO.playbackFormat

    static func data(of buffer: AVAudioPCMBuffer) -> Data {
        RealSpeechAudioIO.data(of: buffer)
    }

    static func level(of buffer: AVAudioPCMBuffer) -> Float {
        RealSpeechAudioIO.level(of: buffer)
    }

    static func buffers(from data: Data) -> [AVAudioPCMBuffer] {
        var result: [AVAudioPCMBuffer] = []
        var offset = data.startIndex
        while offset < data.endIndex {
            let end = min(offset + 3200, data.endIndex)
            let frames = (end - offset) / 2
            guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: captureFormat, frameCapacity: AVAudioFrameCount(frames)), let target = buffer.int16ChannelData else { break }
            data[offset..<offset + frames * 2].withUnsafeBytes { raw in
                if let base = raw.baseAddress {
                    memcpy(target[0], base, frames * 2)
                }
            }
            buffer.frameLength = AVAudioFrameCount(frames)
            result.append(buffer)
            offset = end
        }
        return result
    }

    let voiceProcessing: Bool
    let playback: Bool
    var onLevel: ((Float, Double) -> Void)?
    var onOutputLevel: ((Float) -> Void)?
    var onFailure: ((Error) -> Void)?
    var onRestart: (() -> Void)?

    private let lock = NSLock()
    private var consumer: ((AVAudioPCMBuffer) -> Void)?
    private var preroll: [AVAudioPCMBuffer] = []
    private var generation = 0
    private var until = 0.0
    private(set) var isRunning = false

    var isEngineRunning: Bool {
        isRunning
    }

    init(voiceProcessing: Bool, playback: Bool) {
        self.voiceProcessing = voiceProcessing
        self.playback = playback
    }

    private func locked<T>(_ body: () -> T) -> T {
        lock.lock()
        defer { lock.unlock() }
        return body()
    }

    func start() throws {
        guard !isRunning else { return }
        isRunning = true
        GolosMic.shared.connect(self)
    }

    func restart() {}

    func stop() {
        GolosMic.shared.disconnect(self)
        isRunning = false
        locked {
            consumer = nil
            preroll = []
            generation += 1
            until = 0
        }
    }

    func attach(_ consumer: @escaping (AVAudioPCMBuffer) -> Void, preroll includePreroll: Bool) {
        locked {
            if includePreroll {
                for buffer in preroll {
                    consumer(buffer)
                }
            }
            self.consumer = consumer
        }
    }

    func detach() {
        locked {
            consumer = nil
        }
    }

    func capture(_ buffer: AVAudioPCMBuffer) {
        let consumer: ((AVAudioPCMBuffer) -> Void)? = locked {
            preroll.append(buffer)
            while preroll.count > 10 {
                preroll.removeFirst()
            }
            return self.consumer
        }
        onLevel?(Self.level(of: buffer), 0.1)
        consumer?(buffer)
    }

    func play(_ buffer: AVAudioPCMBuffer, completion: @escaping () -> Void) {
        let length = Double(buffer.frameLength) / max(buffer.format.sampleRate, 1)
        let (delay, current): (Double, Int) = locked {
            let now = ProcessInfo.processInfo.systemUptime
            until = max(until, now) + length
            return (until - now, generation)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.locked({ self.generation == current }) else { return }
            completion()
        }
    }

    func stopPlayback() {
        locked {
            generation += 1
            until = 0
        }
    }
}
