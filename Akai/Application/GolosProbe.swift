#if DEBUG
import Foundation
import AVFoundation
import SwiftUI

@MainActor
enum GolosProbe {
    private static var base = ""
    private static let mic = GolosMic.shared
    private static let store = ConversationStore.shared

    static func begin() {
        let defaults = UserDefaults.standard
        guard let hub = defaults.string(forKey: "AkaiHubURL") else { return }
        base = hub
        if let say = defaults.string(forKey: "GolosSay") {
            let parts = say.split(separator: "-").compactMap { Int($0) }
            if parts.count == 2 {
                mic.say(parts[0]...parts[1])
            }
        }
        guard let list = defaults.string(forKey: "GolosRun") else { return }
        let names = list.split(separator: ",").map(String.init)
        Task {
            try? await Task.sleep(for: .seconds(4))
            for name in names {
                await run(name)
            }
            await report(["scenario": "end", "set": list, "ok": true])
        }
    }

    private static func run(_ name: String) async {
        mic.clear()
        mic.speed = 1
        switch name {
        case "d-plain": await dictate(name)
        case "d-stop-drop": await dictate(name, plans: [["drop_on_stop": true]])
        case "d-lag-drop": await dictate(name, plans: [["lag_from": 4.0, "drop_on_stop": true]])
        case "d-pause-drop": await dictate(name, plans: [["drop_on_stop": true]], group: 6)
        case "d-pause-lag": await dictate(name, plans: [["lag_from": 5.5, "no_done": true]], group: 6)
        case "d-pause-mid": await dictate(name, plans: [["drop_at": 6.0]], group: 6)
        case "d-mid-drop": await dictate(name, plans: [["drop_at": 3.0]], words: 14)
        case "d-no-done": await dictate(name, plans: [["no_done": true]])
        case "d-refused": await dictate(name, plans: [["refuse": true]])
        case "d-restart": await dictate(name, plans: [["drop_at": 3.0, "code": 1012]], words: 14)
        case "d-retry": await dictate(name, plans: [["drop_on_stop": true]], batch: [["fail": true, "wait": 0], ["fail": true, "wait": 0]], retries: 2)
        case "d-call": await dictate(name, words: 20, interruptAt: 5)
        case "d-limit": await dictate(name, words: 1300, speed: 40, group: 20)
        case "d-limit-drop": await dictate(name, plans: [["drop_on_stop": true]], words: 1300, speed: 40, group: 20)
        case "v-plain": await plain(name)
        case "v-drop": await phrase(name, plans: [["drop_at": 1.5]])
        case "v-silent": await phrase(name, plans: [["silent_from": 1.5]], words: 30)
        case "v-restart": await phrase(name, plans: [["drop_at": 1.5, "code": 1012]])
        case "v-refused": await phrase(name, plans: [["drop_at": 1.5]] + Array(repeating: ["refuse": true], count: 5))
        case "v-replaced": await phrase(name, plans: [["drop_at": 1.5, "code": 4000]])
        case "v-carried": await carried(name)
        case "v-quiet-drop": await quietDrop(name)
        case "v-speaking-drop": await speakingDrop(name)
        case "v-unplugged": await unplugged(name)
        case "v-call": await call(name)
        case "v-mute": await mute(name)
        case "r-plain": await read(name, says: [["seconds": 3]])
        case "r-cut": await read(name, says: [["seconds": 6, "cut": 1.5]], fails: true)
        case "r-empty": await read(name, text: "🙂 👍")
        case "r-headphones": await read(name, says: [["seconds": 4]], reopenAt: 2)
        case "r-call": await read(name, says: [["seconds": 6]], callAt: 1.5, longest: 2.6)
        case "r-unplugged": await read(name, says: [["seconds": 6]], unplugAt: 1.5, longest: 2.6)
        case "p-queue": await queue(name)
        case "p-restart": await restart(name)
        default: await report(["scenario": name, "ok": false, "problem": "unknown"])
        }
    }

    private static func post(_ path: String, _ body: [String: Any]) async {
        guard let url = URL(string: base + path) else { return }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        _ = try? await URLSession.shared.data(for: request)
    }

    private static func report(_ row: [String: Any]) async {
        await post("/fake/voice/report", row)
    }

    private static func plan(_ plans: [[String: Any]] = [], batch: [[String: Any]] = [], says: [[String: Any]] = []) async {
        await post("/fake/voice/plan", ["plans": plans, "batch": batch, "says": says])
    }

    private static func wait(_ seconds: Double, until done: () -> Bool) async -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if done() {
                return true
            }
            try? await Task.sleep(for: .milliseconds(30))
        }
        return done()
    }

    private static func numbers(_ text: String) -> [Int] {
        text.split(separator: " ").compactMap { Int($0.replacingOccurrences(of: "слово", with: "")) }
    }

    private static func short(_ text: String) -> String {
        text.count > 240 ? String(text.prefix(60)) + " … " + String(text.suffix(60)) : text
    }

    private static func post(_ name: Notification.Name, _ info: [String: Any]) {
        NotificationCenter.default.post(name: name, object: nil, userInfo: info)
    }

    private static func ring(_ type: AVAudioSession.InterruptionType) {
        post(AVAudioSession.interruptionNotification, [AVAudioSessionInterruptionTypeKey: type.rawValue])
    }

    private static func unplug() {
        post(AVAudioSession.routeChangeNotification, [AVAudioSessionRouteChangeReasonKey: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue])
    }

    private static func dictate(_ name: String, plans: [[String: Any]] = [], batch: [[String: Any]] = [], words: Int = 12, speed: Double = 1, group: Int = 0, retries: Int = 0, interruptAt: Double? = nil) async {
        await plan(plans, batch: batch)
        let recognizer = SpeechRecognizer()
        var shown = ""
        var updates = 0
        mic.speed = speed
        if group > 0 {
            var first = 1
            while first <= words {
                mic.say(first...min(first + group - 1, words), silence: 1)
                first += group
            }
        } else {
            mic.say(1...words)
        }
        let started = await recognizer.start { text in
            shown = text
            updates += 1
        }
        let began = Date()
        if let interruptAt {
            try? await Task.sleep(for: .seconds(interruptAt))
            ring(.began)
        } else {
            _ = await wait(120) { mic.left == 0 || recognizer.state != .recording }
            if recognizer.state == .recording {
                try? await Task.sleep(for: .milliseconds(150))
            }
            recognizer.stop()
        }
        let stopped = Date()
        let settled = await wait(60) { recognizer.state == .idle }
        var row: [String: Any] = ["scenario": name, "started": started, "recorded": stopped.timeIntervalSince(began), "waited": Date().timeIntervalSince(stopped), "settled": settled, "updates": updates]
        var failures = [recognizer.failure.map { "\($0.title) | \($0.message)" } ?? "-"]
        var texts = [short(shown)]
        for _ in 0..<retries {
            let again = recognizer.failure?.canRetry ?? false
            recognizer.failure = nil
            recognizer.retry()
            _ = await wait(30) { recognizer.state == .idle }
            failures.append("\(again) -> " + (recognizer.failure.map { "\($0.title) | \($0.message)" } ?? "-"))
            texts.append(short(shown))
        }
        let heard = numbers(shown)
        let expected: Int
        if interruptAt != nil {
            expected = Int((interruptAt ?? 0) / 0.6)
        } else if words > 1106 {
            expected = 1106
        } else {
            expected = words
        }
        let inOrder = heard.enumerated().allSatisfy { $0.element == ($0.offset + 1) % 300 }
        let tolerance = words > 1106 || interruptAt != nil ? 2 : 0
        row["heard"] = heard.count
        row["expected"] = expected
        row["inOrder"] = inOrder
        row["texts"] = texts
        row["failures"] = failures
        row["ok"] = settled && inOrder && abs(heard.count - expected) <= tolerance
        recognizer.cancel()
        await report(row)
    }

    @MainActor
    private final class Talk {
        let session: VoiceSession
        private let known: Set<String>
        private let began = Date()
        private var watcher: Task<Void, Never>?
        private(set) var trail: [String] = []
        private(set) var reconnecting = false

        init() {
            session = VoiceSession(conversations: store)
            known = Set(store.messages.map(\.id))
            watcher = Task { [weak self] in
                var last = ""
                while !Task.isCancelled {
                    guard let self else { return }
                    var now = "\(self.session.phase)"
                    if self.session.isReconnecting {
                        self.reconnecting = true
                        now += "+reconnecting"
                    }
                    if let message = self.session.errorMessage {
                        now += "+«\(message)»"
                    }
                    if now != last {
                        last = now
                        self.trail.append(String(format: "%.1f ", Date().timeIntervalSince(self.began)) + now)
                    }
                    try? await Task.sleep(for: .milliseconds(30))
                }
            }
        }

        var sent: [String] {
            store.messages.filter { $0.isUser && !known.contains($0.id) }.map(\.content)
        }

        func finish(_ name: String, expected: [[Int]], reconnects: Bool? = nil, extra: [String: Any] = [:], ok: Bool = true) async {
            try? await Task.sleep(for: .seconds(1))
            let sent = sent
            let transcript = session.transcript
            session.end()
            watcher?.cancel()
            store.stopAll()
            var row = extra
            row["scenario"] = name
            row["sent"] = sent
            row["expected"] = expected.map { $0.map { "слово\($0)" }.joined(separator: " ") }
            row["transcript"] = transcript
            row["trail"] = trail
            var good = ok && sent.map { numbers($0) } == expected
            if let reconnects {
                good = good && reconnects == reconnecting
            }
            row["ok"] = good
            await report(row)
            _ = await wait(10) { !store.isRunning }
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private static func plain(_ name: String) async {
        await plan()
        let talk = Talk()
        await talk.session.start()
        mic.say(1...5)
        _ = await wait(15) { talk.sent.count == 1 }
        let spoke = await wait(20) { talk.session.phase == .speaking }
        let back = await wait(20) { talk.session.phase == .listening }
        mic.say(6...8)
        _ = await wait(15) { talk.sent.count == 2 }
        await talk.finish(name, expected: [Array(1...5), Array(6...8)], reconnects: false, extra: ["spoke": spoke, "back": back], ok: spoke && back)
    }

    private static func phrase(_ name: String, plans: [[String: Any]], words: Int = 10) async {
        await plan(plans)
        let talk = Talk()
        await talk.session.start()
        mic.say(1...words)
        let began = Date()
        _ = await wait(45) { !talk.sent.isEmpty }
        await talk.finish(name, expected: [Array(1...words)], extra: ["seconds": Date().timeIntervalSince(began)])
    }

    private static func carried(_ name: String) async {
        await plan([["final_ms": 500, "quiet_ms": 1100, "drop_at": 3.8]])
        let talk = Talk()
        await talk.session.start()
        mic.say(1...3, silence: 0.5)
        mic.say(4...8)
        _ = await wait(30) { !talk.sent.isEmpty }
        await talk.finish(name, expected: [Array(1...8)], reconnects: true)
    }

    private static func quietDrop(_ name: String) async {
        await plan([["drop_at": 1.0]])
        let talk = Talk()
        await talk.session.start()
        try? await Task.sleep(for: .seconds(6))
        let empty = talk.sent.isEmpty
        mic.say(1...5)
        _ = await wait(20) { !talk.sent.isEmpty }
        await talk.finish(name, expected: [Array(1...5)], reconnects: true, ok: empty)
    }

    private static func speakingDrop(_ name: String) async {
        await plan([["drop_at": 5.0]])
        let talk = Talk()
        await talk.session.start()
        mic.say(1...3)
        _ = await wait(15) { talk.sent.count == 1 }
        _ = await wait(20) { talk.session.phase == .speaking }
        let began = Date()
        _ = await wait(20) { talk.session.phase == .listening }
        let spoke = Date().timeIntervalSince(began)
        try? await Task.sleep(for: .seconds(2))
        mic.say(4...6)
        _ = await wait(20) { talk.sent.count == 2 }
        await talk.finish(name, expected: [Array(1...3), Array(4...6)], extra: ["spokeSeconds": spoke], ok: spoke > 2.5)
    }

    private static func unplugged(_ name: String) async {
        await plan()
        let talk = Talk()
        await talk.session.start()
        mic.say(1...3)
        _ = await wait(15) { talk.sent.count == 1 }
        _ = await wait(20) { talk.session.phase == .speaking }
        try? await Task.sleep(for: .milliseconds(500))
        unplug()
        let quiet = await wait(0.5) { talk.session.phase == .listening }
        mic.say(4...6)
        _ = await wait(20) { talk.sent.count == 2 }
        await talk.finish(name, expected: [Array(1...3), Array(4...6)], extra: ["quiet": quiet], ok: quiet)
    }

    private static func call(_ name: String) async {
        await plan()
        let talk = Talk()
        await talk.session.start()
        try? await Task.sleep(for: .seconds(1))
        ring(.began)
        try? await Task.sleep(for: .seconds(2))
        ring(.ended)
        try? await Task.sleep(for: .seconds(1))
        mic.say(1...5)
        _ = await wait(20) { !talk.sent.isEmpty }
        await talk.finish(name, expected: [Array(1...5)], reconnects: false)
    }

    private static func mute(_ name: String) async {
        await plan([["drop_at": 1.5], ["refuse": true]])
        let talk = Talk()
        await talk.session.start()
        mic.say(1...4)
        _ = await wait(6) { mic.left == 0 }
        talk.session.toggleMute()
        try? await Task.sleep(for: .seconds(4))
        let empty = talk.sent.isEmpty
        talk.session.toggleMute()
        mic.say(5...8)
        _ = await wait(20) { !talk.sent.isEmpty }
        await talk.finish(name, expected: [Array(5...8)], ok: empty)
    }

    private static func read(_ name: String, text: String = "Проверка чтения вслух.", says: [[String: Any]] = [], reopenAt: Double? = nil, callAt: Double? = nil, unplugAt: Double? = nil, longest: Double? = nil, fails: Bool = false) async {
        await plan(says: says)
        let synthesizer = SpeechSynthesizer.shared
        var finished = 0
        let began = Date()
        await synthesizer.speak(text: text) {
            finished += 1
        }
        if let reopenAt {
            try? await Task.sleep(for: .seconds(reopenAt))
            NotificationCenter.default.post(name: .AVAudioEngineConfigurationChange, object: synthesizer.reader.engine)
        }
        if let callAt {
            try? await Task.sleep(for: .seconds(callAt))
            ring(.began)
        }
        if let unplugAt {
            try? await Task.sleep(for: .seconds(unplugAt))
            unplug()
        }
        let ended = await wait(15) { finished > 0 }
        let seconds = Date().timeIntervalSince(began)
        try? await Task.sleep(for: .seconds(1))
        var row: [String: Any] = ["scenario": name, "ended": ended, "finished": finished, "seconds": seconds, "speaking": synthesizer.isSpeaking]
        var ok = ended && finished == 1 && !synthesizer.isSpeaking
        row["failure"] = synthesizer.failure ?? "-"
        ok = ok && (synthesizer.failure != nil) == fails
        if let longest {
            ok = ok && seconds < longest
        } else if let length = says.first?["seconds"] as? Int, !fails {
            ok = ok && seconds > Double(length) - 0.2
        }
        row["ok"] = ok
        await synthesizer.stopSpeaking()
        await report(row)
    }

    private static func tone(_ seconds: Double, _ value: Float) -> AVAudioPCMBuffer {
        let format = RealSpeechAudioIO.playbackFormat
        let frames = AVAudioFrameCount(seconds * format.sampleRate)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames)!
        for index in 0..<Int(frames) {
            buffer.floatChannelData![0][index] = value + Float(index) / 10_000_000
        }
        buffer.frameLength = frames
        return buffer
    }

    private static func queue(_ name: String) async {
        var problems: [String] = []
        func check(_ what: String, _ good: Bool) {
            if !good {
                problems.append(what)
            }
        }
        var queue = SpeechPlaybackQueue()
        let first = queue.add(tone(1, 0.1), at: 10)
        let second = queue.add(tone(1, 0.2), at: 10.1)
        let third = queue.add(tone(0.04, 0.3), at: 10.2)
        check("first played", queue.played(first, at: 11) != nil)
        check("first twice", queue.played(first, at: 11) == nil)
        var rest = queue.resume(stoppedAt: 11.5, at: 12)
        check("two left", rest.map(\.id) == [second, third])
        check("trimmed to 0.8 s, got \(rest[0].buffer.frameLength)", abs(Int(rest[0].buffer.frameLength) - 19200) < 3)
        check("continues at 0.2 s", abs(rest[0].buffer.floatChannelData![0][0] - 0.2 - 0.00048) < 0.00002)
        rest = queue.resume(stoppedAt: 12.1, at: 13)
        check("short stop repeats nothing extra, got \(rest[0].buffer.frameLength)", abs(Int(rest[0].buffer.frameLength) - 19200) < 3)
        rest = queue.resume(stoppedAt: 20, at: 21)
        check("never empty, got \(rest[0].buffer.frameLength)", rest[0].buffer.frameLength >= 1200)
        check("second played", queue.played(second, at: 21.1) != nil)
        check("third played", queue.played(third, at: 21.2) != nil)
        check("empty", queue.isEmpty)
        let late = queue.add(tone(1, 0.4), at: nil)
        rest = queue.resume(stoppedAt: 30, at: 31)
        check("waiting buffer is whole", rest.map(\.id) == [late] && rest[0].buffer.frameLength == 24000)
        await report(["scenario": name, "ok": problems.isEmpty, "problems": problems])
    }

    private static func restart(_ name: String) async {
        RealSpeechAudioIO.deaf = true
        let io = RealSpeechAudioIO(voiceProcessing: false, playback: true)
        var order: [Int] = []
        var times: [Double] = []
        do {
            try io.start()
        } catch {
            await report(["scenario": name, "ok": false, "problem": "no sound output: \(error.localizedDescription)"])
            return
        }
        let began = Date()
        for index in 1...5 {
            io.play(tone(1, Float(index) / 20)) {
                order.append(index)
                times.append(Date().timeIntervalSince(began))
            }
        }
        try? await Task.sleep(for: .milliseconds(2400))
        io.restart()
        _ = await wait(12) { order.count >= 5 }
        try? await Task.sleep(for: .seconds(1))
        let first = order
        let length = times.last ?? 0
        order = []
        for index in 6...8 {
            io.play(tone(1, Float(index) / 20)) {
                order.append(index)
            }
        }
        try? await Task.sleep(for: .milliseconds(1500))
        io.stopPlayback()
        try? await Task.sleep(for: .seconds(3))
        let stopped = order
        io.stop()
        await report(["scenario": name, "order": first, "times": times, "length": length, "afterStop": stopped, "ok": first == [1, 2, 3, 4, 5] && length > 4.9 && length < 6.2 && stopped.count <= 1])
    }
}
#endif
