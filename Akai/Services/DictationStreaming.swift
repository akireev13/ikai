import Foundation
import AVFoundation

enum StreamingDictationError: LocalizedError {
    case server(String)
    case replaced
    case closed

    var errorDescription: String? {
        switch self {
        case .server(let code):
            switch code {
            case "busy":
                return String(localized: "The server is busy recognising other speech.")
            case "timeout":
                return String(localized: "The server stopped waiting for audio.")
            default:
                return String(localized: "The server could not recognise speech.")
            }
        case .replaced:
            return String(localized: "Dictation started on another device.")
        case .closed:
            return String(localized: "Lost connection to the server.")
        }
    }
}

struct DictationSegment {
    let index: Int
    let text: String
    let isFinal: Bool
    let start: Double?
}

final class ServerStreamingDictation: DictationEngine, @unchecked Sendable {
    static let chunkBytes = 3200
    static let bytesPerSecond = 32000
    static let keptSeconds = 60
    static let session: URLSession = {
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = 300
        configuration.waitsForConnectivity = false
        return URLSession(configuration: configuration)
    }()

    let kind = DictationEngineKind.serverStreaming
    var onPartial: ((String) -> Void)?
    var onEnded: ((Result<String, Error>) -> Void)?
    var onSpeech: ((Bool, Double?) -> Void)?
    var onSegment: ((DictationSegment) -> Void)?
    var onReady: (() -> Void)?

    private let client: HubClient
    private let pause: Int
    private let watched: Bool
    private let lock = SpeechLock()
    private var socket: URLSessionWebSocketTask?
    private var socketID = 0
    private var pending = Data()
    private var recent = Data()
    private var recentStart: Double = 0
    private var streamOffset: Double = 0
    private var appendedBytes = 0
    private var finals: [Int: String] = [:]
    private var draft: DictationSegment?
    private var segmentBase = 0
    private var highestSegment = -1
    private var reopenings = 0
    private var opening = true
    private var received = 0
    private var progress = Date()
    private var stopping = false
    private var outcome: Result<String, Error>?
    private var waiter: CheckedContinuation<String, Error>?
    private var muted = false

    init(client: HubClient, pause: Int = 600, watched: Bool = false) {
        self.client = client
        self.pause = pause
        self.watched = watched
    }

    var isMuted: Bool {
        get { lock.run { muted } }
        set { lock.run { muted = newValue } }
    }

    var nextSegment: Int {
        lock.run { highestSegment + 1 }
    }

    var audioTime: Double {
        lock.run { Double(appendedBytes) / Double(Self.bytesPerSecond) }
    }

    var unrecognised: Data {
        lock.run { Data(recent) }
    }

    func forget(before time: Double = .infinity) {
        lock.run {
            dropRecent(until: time)
        }
    }

    private func dropRecent(until time: Double) {
        let bytes = (time - recentStart) * Double(Self.bytesPerSecond)
        guard bytes >= 2 else { return }
        let drop = bytes >= Double(recent.count) ? recent.count : Int(bytes) & ~1
        recent = Data(recent.dropFirst(drop))
        recentStart += Double(drop) / Double(Self.bytesPerSecond)
    }

    func start() throws {
        start(replay: Data())
    }

    func start(replay: Data) {
        let resend: Data = lock.run {
            recent = replay + recent
            appendedBytes += replay.count
            pending = Data()
            return Data(recent)
        }
        open(resend: resend)
    }

    private static func streamRequest(_ client: HubClient) -> URLRequest? {
        var request = client.request("GET", "/x/transcribe/stream", timeout: 300)
        guard let url = request.url, var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        components.scheme = components.scheme == "http" ? "ws" : "wss"
        request.url = components.url
        request.setValue(nil, forHTTPHeaderField: "Accept")
        return request
    }

    private static func startMessage(pause: Int) -> String {
        "{\"type\":\"start\",\"encoding\":\"pcm_s16le\",\"sample_rate\":16000,\"pause_ms\":\(pause),\"partials\":true}"
    }

    private func open(resend: Data) {
        guard let request = Self.streamRequest(client) else {
            resolve(.failure(StreamingDictationError.closed))
            return
        }
        let socket = Self.session.webSocketTask(with: request)
        let id: Int = lock.run {
            socketID += 1
            self.socket = socket
            return socketID
        }
        socket.resume()
        socket.send(.string(Self.startMessage(pause: pause))) { _ in }
        var offset = resend.startIndex
        while offset < resend.endIndex {
            let end = min(offset + 64_000, resend.endIndex)
            socket.send(.data(Data(resend[offset..<end]))) { _ in }
            offset = end
        }
        lock.run {
            if socketID == id {
                opening = false
            }
        }
        receive(socket, id: id)
        if watched {
            watch(socket, id: id)
        }
    }

    private func isLive(_ id: Int) -> Bool {
        lock.run { socketID == id && outcome == nil && !stopping }
    }

    private func watch(_ socket: URLSessionWebSocketTask, id: Int) {
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, self.isLive(id) else { return }
            let before = self.lock.run { self.received }
            socket.sendPing { [weak self] error in
                guard error == nil, let self else { return }
                self.lock.run {
                    self.received += 1
                }
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 8) { [weak self] in
                guard let self, self.isLive(id) else { return }
                if self.lock.run({ self.received }) == before {
                    self.resolve(.failure(StreamingDictationError.closed))
                    self.closeSocket()
                } else {
                    self.watch(socket, id: id)
                }
            }
        }
    }

    private func receive(_ socket: URLSessionWebSocketTask, id: Int) {
        socket.receive { [weak self] result in
            guard let self, self.lock.run({ self.socketID == id }) else { return }
            switch result {
            case .success(let message):
                if case .string(let text) = message {
                    self.handle(text)
                }
                if self.lock.run({ self.socketID == id && self.outcome == nil }) {
                    self.receive(socket, id: id)
                }
            case .failure:
                self.closed(socket, id: id)
            }
        }
    }

    private func handle(_ text: String) {
        guard let data = text.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["type"] as? String else { return }
        lock.run {
            received += 1
            progress = Date()
        }
        switch type {
        case "ready":
            lock.run {
                reopenings = 0
            }
            DispatchQueue.main.async { [weak self] in
                self?.onReady?()
            }
        case "speech":
            let active = object["active"] as? Bool ?? false
            let at = (object["at"] as? NSNumber)?.doubleValue
            let global = lock.run { at.map { streamOffset + $0 } }
            DispatchQueue.main.async { [weak self] in
                self?.onSpeech?(active, global)
            }
        case "partial", "final":
            let local = (object["segment"] as? NSNumber)?.intValue ?? 0
            let words = (object["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let isFinal = type == "final"
            let end = (object["end"] as? NSNumber)?.doubleValue
            let start = (object["start"] as? NSNumber)?.doubleValue
            let (segment, composed): (DictationSegment, String) = lock.run {
                let index = segmentBase + local
                highestSegment = max(highestSegment, index)
                let segment = DictationSegment(index: index, text: words, isFinal: isFinal, start: start.map { streamOffset + $0 })
                if isFinal {
                    finals[index] = words
                    if draft?.index == index {
                        draft = nil
                    }
                    if let end {
                        dropRecent(until: streamOffset + end)
                    }
                } else {
                    draft = segment
                }
                return (segment, composedText(includeDraft: true))
            }
            DispatchQueue.main.async { [weak self] in
                self?.onSegment?(segment)
                self?.onPartial?(composed)
            }
        case "done":
            let (isStopping, composed) = lock.run { (stopping, composedText(includeDraft: false)) }
            if isStopping {
                let joined = (object["text"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                resolve(.success(composed.isEmpty ? joined : composed))
                closeSocket()
            } else {
                reopen()
            }
        case "error":
            let code = object["code"] as? String ?? "recognition_failed"
            resolve(.failure(StreamingDictationError.server(code)))
            closeSocket()
        default:
            break
        }
    }

    private func composedText(includeDraft: Bool) -> String {
        var parts = finals.keys.sorted().compactMap { key -> String? in
            let text = finals[key] ?? ""
            return text.isEmpty ? nil : text
        }
        if includeDraft, let draft, !draft.text.isEmpty, finals[draft.index] == nil {
            parts.append(draft.text)
        }
        return parts.joined(separator: " ")
    }

    private func closed(_ socket: URLSessionWebSocketTask, id: Int) {
        let code = socket.closeCode.rawValue
        if code == 1012 {
            reopen()
        } else if code == 4000 {
            resolve(.failure(StreamingDictationError.replaced))
        } else {
            resolve(.failure(StreamingDictationError.closed))
        }
    }

    private func reopen() {
        let (allowed, resend, isStopping, old): (Bool, Data, Bool, URLSessionWebSocketTask?) = lock.run {
            guard outcome == nil, reopenings < 3 else { return (false, Data(), false, nil) }
            reopenings += 1
            socketID += 1
            let old = socket
            socket = nil
            segmentBase = highestSegment + 1
            draft = nil
            streamOffset = recentStart
            pending = Data()
            opening = true
            return (true, Data(recent), stopping, old)
        }
        guard allowed else {
            resolve(.failure(StreamingDictationError.closed))
            return
        }
        old?.cancel(with: .goingAway, reason: nil)
        open(resend: resend)
        if isStopping {
            sendStop()
        }
    }

    func append(_ buffer: AVAudioPCMBuffer) {
        var chunk = SpeechAudioIO.data(of: buffer)
        guard !chunk.isEmpty else { return }
        let (socket, chunks): (URLSessionWebSocketTask?, [Data]) = lock.run {
            guard !stopping else { return (nil, []) }
            if muted {
                chunk = Data(count: chunk.count)
            }
            recent.append(chunk)
            let limit = Self.bytesPerSecond * Self.keptSeconds
            if recent.count > limit {
                let drop = (recent.count - limit) & ~1
                recent.removeFirst(drop)
                recentStart += Double(drop) / Double(Self.bytesPerSecond)
            }
            guard outcome == nil else { return (nil, []) }
            appendedBytes += chunk.count
            pending.append(chunk)
            guard !opening else { return (nil, []) }
            var chunks: [Data] = []
            while pending.count >= Self.chunkBytes {
                chunks.append(Data(pending.prefix(Self.chunkBytes)))
                pending = Data(pending.dropFirst(Self.chunkBytes))
            }
            return (self.socket, chunks)
        }
        for piece in chunks {
            socket?.send(.data(piece)) { _ in }
        }
    }

    private func sendStop() {
        let (socket, rest): (URLSessionWebSocketTask?, Data) = lock.run {
            let rest = pending
            pending = Data()
            return (self.socket, rest)
        }
        if !rest.isEmpty {
            socket?.send(.data(rest)) { _ in }
        }
        socket?.send(.string("{\"type\":\"stop\"}")) { _ in }
    }

    private func resolve(_ result: Result<String, Error>) {
        let (waiter, notify): (CheckedContinuation<String, Error>?, Bool) = lock.run {
            guard outcome == nil else { return (nil, false) }
            outcome = result
            let waiter = self.waiter
            self.waiter = nil
            return (waiter, !stopping)
        }
        if let waiter {
            waiter.resume(with: result)
        } else if notify {
            DispatchQueue.main.async { [weak self] in
                self?.onEnded?(result)
            }
        }
    }

    private func closeSocket() {
        let socket = lock.run { self.socket }
        socket?.cancel(with: .normalClosure, reason: nil)
    }

    func finish() async throws -> String {
        let done: Result<String, Error>? = lock.run {
            stopping = true
            progress = Date()
            return outcome
        }
        if let done {
            return try done.get()
        }
        sendStop()
        let timeout = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 500_000_000)
                guard let self, !Task.isCancelled else { return }
                guard self.lock.run({ Date().timeIntervalSince(self.progress) }) >= 8 else { continue }
                self.resolve(.failure(StreamingDictationError.closed))
                self.closeSocket()
                return
            }
        }
        defer {
            timeout.cancel()
        }
        return try await withTaskCancellationHandler {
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
    }

    func cancel() {
        let socket: URLSessionWebSocketTask? = lock.run {
            stopping = true
            return self.socket
        }
        socket?.send(.string("{\"type\":\"cancel\"}")) { _ in
            socket?.cancel(with: .normalClosure, reason: nil)
        }
        resolve(.failure(CancellationError()))
    }
}
