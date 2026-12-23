import XCTest

final class ScrollProbe: ProbeCase {
    private let chatA = "ses_scroll_a"
    private let chatB = "ses_scroll_b"
    private let lastA = "Абзац А16.3"
    private let lastB = "Абзац Б12.6"
    private let chatC = "ses_scroll_c"
    private let chatD = "ses_scroll_d"
    private let live = "Живой ответ"

    private struct Paragraph {
        let label: String
        let frame: CGRect
    }

    func testMemoryAndButton() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenChat", chatA, "-AkaiScrollLog", "YES"])
        try require(waitFor(30) { visible(lastA) }, "Chat A did not open at its last paragraph")
        pause(1.5)
        note("opened: button=\(jump.exists) composer=\(composerFrame) top=\(viewTop)")
        shot("a-bottom")
        XCTAssertFalse(jump.exists, "The scroll-to-bottom button shows while the chat is at the bottom")

        scrollUp(times: 4)
        pause(1.5)
        let shown = jump.waitForExistence(timeout: 5)
        let before = paragraphs()
        note("scrolled: button=\(shown) frame=\(jump.exists ? jump.frame : .zero) composer=\(composerFrame) attach=\(attachFrame) gap to composer controls=\(gap())")
        note("before: \(describe(before))")
        shot("a-scrolled")
        try require(shown, "No scroll-to-bottom button after scrolling up")
        try require(!before.isEmpty, "No paragraphs on screen after scrolling up")
        XCTAssertFalse(visible(lastA), "The chat is still at the bottom after scrolling up")
        XCTAssertEqual(jump.frame.midX, screen.midX, accuracy: 2, "The button is not centred")
        XCTAssertGreaterThan(gap(), 0, "The button overlaps the composer")
        darkShot("a-scrolled-dark")

        openChat(chatB)
        let atBottom = waitFor(10) { visible(lastB) }
        note("chat B: last visible=\(atBottom) button=\(jump.exists)")
        shot("b")
        XCTAssertTrue(atBottom, "Chat B did not open at its last paragraph")
        XCTAssertFalse(jump.exists, "The button shows in chat B, which is at the bottom")

        openChat(chatA)
        pause(1)
        let after = paragraphs()
        note("after: \(describe(after))")
        shot("a-back")
        let shifts = before.compactMap { old in after.first { $0.label == old.label }.map { $0.frame.minY - old.frame.minY } }
        note("shifts: \(shifts.map { String(format: "%.1f", $0) })")
        XCTAssertFalse(shifts.isEmpty, "None of the paragraphs seen before switching are on screen after coming back")
        XCTAssertTrue(shifts.allSatisfy { abs($0) <= 2 }, "Chat A came back at another position: shifts \(shifts)")
        XCTAssertTrue(jump.waitForExistence(timeout: 3), "The button is gone after coming back to a scrolled chat")

        tap(jump)
        let latest = waitFor(5) { visible(lastA) && !jump.exists }
        note("jumped: last visible=\(visible(lastA)) button=\(jump.exists)")
        shot("a-latest")
        XCTAssertTrue(latest, "The button did not bring the chat to its last paragraph")

        openChat(chatB)
        openChat(chatA)
        let stays = waitFor(5) { visible(lastA) }
        note("left at the bottom, back: last visible=\(stays) button=\(jump.exists)")
        shot("a-bottom-again")
        XCTAssertTrue(stays, "A chat left at the bottom did not reopen at the bottom")
        XCTAssertFalse(jump.exists, "The button shows in a chat reopened at the bottom")
    }

    func testStreamingFollow() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenChat", chatA, "-AkaiScrollLog", "YES"])
        try require(waitFor(30) { visible(lastA) }, "Chat A did not open at its last paragraph")
        pause(1.5)
        try enter("Расскажи подробно, по шагам")
        try tapSend()
        try require(waitFor(15) { newestStreamed() != nil }, "The answer did not start streaming")

        var followed: [String] = []
        for index in 1...5 {
            pause(2)
            let newest = newestStreamed()
            let ok = newest.map { visible($0) } ?? false
            followed.append("\(newest ?? "-"):\(ok):\(jump.exists)")
            if index == 2 {
                shot("streaming-follows")
            }
            XCTAssertFalse(jump.exists, "The button shows while the chat follows the answer")
            XCTAssertTrue(ok, "The newest streamed paragraph \(newest ?? "-") is not on screen")
        }
        note("following: \(followed)")

        scrollUp(times: 2)
        pause(1)
        let shown = jump.waitForExistence(timeout: 4)
        let held = paragraphs()
        pause(4)
        let later = paragraphs()
        let shifts = held.compactMap { old in later.first { $0.label == old.label }.map { $0.frame.minY - old.frame.minY } }
        note("scrolled up while streaming: button=\(shown) newest=\(newestStreamed() ?? "-") shifts \(shifts.map { String(format: "%.1f", $0) })")
        shot("streaming-scrolled")
        XCTAssertTrue(shown, "No button after scrolling up during streaming")
        XCTAssertFalse(shifts.isEmpty, "The paragraphs on screen changed while the chat was scrolled up")
        XCTAssertTrue(shifts.allSatisfy { abs($0) <= 2 }, "The chat moved while scrolled up during streaming: \(shifts)")

        tap(jump)
        let caught = waitFor(5) { !jump.exists && (newestStreamed().map { visible($0) } ?? false) }
        note("after tap: newest=\(newestStreamed() ?? "-") visible=\(caught)")
        XCTAssertTrue(caught, "The button did not bring the streaming answer into view")
        let done = waitFor(120) { visible("Абзац Д1.14") }
        pause(2)
        note("finished: last visible=\(visible("Абзац Д1.14")) button=\(jump.exists)")
        shot("streaming-done")
        XCTAssertTrue(done, "The chat did not follow the answer to its end")
        XCTAssertFalse(jump.exists, "The button shows after following the answer to its end")
    }

    func testSendResponds() throws {
        try resetFake()
        launchHub(arguments: ["-AkaiOpenChat", chatA, "-AkaiScrollLog", "YES"])
        try require(waitFor(30) { !paragraphs().isEmpty }, "Chat A did not open")
        pause(1.5)
        try enter("Расскажи подробно, по шагам")
        try tapSend()
        try require(waitFor(15) { newestStreamed() != nil }, "The answer did not start streaming")
        var samples: [String] = []
        for _ in 1...6 {
            pause(3)
            let started = Date()
            let newest = newestStreamed()
            samples.append("\(newest ?? "-")/\(String(format: "%.1f", Date().timeIntervalSince(started)))s")
            try require(newest != nil, "The app stopped answering while the answer streamed: \(samples)")
        }
        note("streaming: \(samples)")
        let done = waitFor(120) { !nodes { $0.label.hasPrefix("Абзац Д1.14") }.isEmpty }
        note("finished: \(done)")
        XCTAssertTrue(done, "The answer did not reach its last paragraph")
    }

    func testOpenFromSidebar() throws {
        try resetFake()
        _ = fake("POST", "/fake/delay", ["messages_seconds": 0.5, "files_seconds": 0.3])
        launchHub(arguments: ["-AkaiOpenChat", chatA, "-AkaiScrollLog", "YES"])
        try require(waitFor(30) { visible(lastA) }, "Chat A did not open at its last paragraph")
        pause(1)
        var rounds: [String] = []
        var moves = 0
        var newest = 12
        for round in 1...4 {
            if round > 1 {
                newest = fake("POST", "/fake/photo")["number"] as? Int ?? newest
                pause(0.5)
            }
            openChat(chatC)
            pause(1.5)
            let atEnd = visible("Вопрос В\(newest):")
            shot("c-\(round)")
            let moved = motion(after: chatC, in: scrollLog("open-\(round)"))
            rounds.append("round \(round): newest В\(newest) at end \(atEnd), \(moved.text)")
            moves += max(0, moved.jumps)
            XCTAssertTrue(atEnd, "Chat C did not open at its newest answer В\(newest) in round \(round)")
            openChat(chatA)
        }
        note(rounds.joined(separator: "; "))
        XCTAssertEqual(moves, 0, "Chat C moved away from its end after reaching it: \(rounds)")
    }

    func testLiveChatOpened() throws {
        try resetFake("live")
        launchHub(appearance: .dark, arguments: ["-AkaiOpenChat", chatD, "-AkaiScrollLog", "YES"])
        try require(waitFor(120) { visible(live) }, "Chat D did not open at its running answer")
        pause(10)
        var faults = watch("cold", pulls: 6, flicks: 2)
        XCUIDevice.shared.press(.home)
        pause(3)
        app.activate()
        pause(2)
        faults += watch("reactivated", pulls: 3, flicks: 0)
        app.terminate()
        launchHub(appearance: .dark, arguments: ["-AkaiOpenChat", chatD, "-AkaiScrollLog", "YES"])
        try require(waitFor(120) { visible(live) }, "Chat D did not open again at its running answer")
        pause(2)
        faults += watch("cached", pulls: 4, flicks: 1)
        XCTAssertTrue(faults.isEmpty, "The list went blank or jumped: \(faults.joined(separator: "; "))")
    }

    func testLiveChatFromSidebar() throws {
        try resetFake("live")
        launchHub(appearance: .dark, arguments: ["-AkaiOpenChat", "ses_one", "-AkaiScrollLog", "YES"])
        pause(3)
        var faults: [String] = []
        for round in 1...2 {
            openChat(chatD)
            try require(waitFor(90) { visible(live) }, "Chat D did not open from the sidebar in round \(round)")
            pause(1)
            faults += watch("sidebar-\(round)", pulls: 3, flicks: 1)
            openChat("ses_two")
        }
        XCTAssertTrue(faults.isEmpty, "The list went blank or jumped: \(faults.joined(separator: "; "))")
    }

    func testLiveChatAfterSending() throws {
        try resetFake("live")
        launchHub(appearance: .dark, arguments: ["-AkaiOpenChat", chatD, "-AkaiScrollLog", "YES"])
        try require(waitFor(120) { visible(live) }, "Chat D did not open at its running answer")
        _ = fake("POST", "/fake/release", ["session_id": chatD])
        pause(5)
        let faults = try send(in: chatD, rounds: 2)
        XCTAssertTrue(faults.isEmpty, "The list went blank or jumped: \(faults.joined(separator: "; "))")
    }

    func testPhotoChatAfterSending() throws {
        try resetFake()
        _ = fake("POST", "/fake/background", ["session_id": chatC, "description": "Собираю пробную версию и снимаю экран", "ago": 120])
        _ = fake("POST", "/fake/send", ["session_id": chatA, "text": "Посчитай долго"])
        launchHub(appearance: .dark, arguments: ["-AkaiOpenChat", chatC, "-AkaiScrollLog", "YES"])
        try require(waitFor(120) { visible("Вопрос В12") }, "Chat C did not open at its last answer")
        let faults = try send(in: chatC, rounds: 1)
        XCTAssertTrue(faults.isEmpty, "The list went blank or jumped: \(faults.joined(separator: "; "))")
    }

    private func send(in chat: String, rounds: Int) throws -> [String] {
        var faults: [String] = []
        for round in 1...rounds {
            try enter("Сделай тихо видео заставки")
            try tapSend()
            try require(waitFor(120) { visible(live) }, "The silent command did not start in round \(round)")
            pause(8)
            shot("sent-\(round)-quiet")
            _ = fake("POST", "/fake/send", ["session_id": "ses_two", "text": "Коротко: который час?"])
            pause(17)
            faults += watch("sent-\(round)", pulls: 4, flicks: 1)
            if jump.exists {
                jump.tap()
                pause(1.5)
            }
            _ = fake("POST", "/fake/release", ["session_id": chat])
            pause(5)
        }
        return faults
    }

    private func watch(_ name: String, pulls: Int, flicks: Int) -> [String] {
        var faults: [String] = []
        shot("\(name)-rest")
        let opened = scrollLog("\(name)-open")
        faults += report("\(name) open", frames(in: opened))
        let before = opened.split(separator: "\n").count
        let x = screen.midX
        for index in 1...pulls {
            drag(x, screen.height * 0.35, to: x, screen.height * 0.68, speed: 700, press: 0.05)
            if index <= 3 {
                shot("\(name)-pull-\(index)")
            }
        }
        for _ in 0..<flicks {
            drag(x, screen.height * 0.3, to: x, screen.height * 0.7, speed: 2200, press: 0.02)
            pause(1.2)
        }
        shot("\(name)-scrolled")
        let scrolled = scrollLog("\(name)-scroll").split(separator: "\n").dropFirst(before).joined(separator: "\n")
        faults += report("\(name) scroll", frames(in: scrolled))
        let away = before + scrolled.split(separator: "\n").count
        for _ in 0..<(pulls + flicks * 3) {
            drag(x, screen.height * 0.68, to: x, screen.height * 0.32, speed: 2600, press: 0.02)
        }
        pause(2)
        shot("\(name)-returned")
        for index in 1...2 {
            drag(x, screen.height * 0.35, to: x, screen.height * 0.6, speed: 500, press: 0.05)
            shot("\(name)-again-\(index)")
        }
        for _ in 0..<3 {
            drag(x, screen.height * 0.68, to: x, screen.height * 0.32, speed: 2600, press: 0.02)
        }
        pause(1.5)
        let returned = scrollLog("\(name)-return").split(separator: "\n").dropFirst(away).joined(separator: "\n")
        faults += report("\(name) return", frames(in: returned))
        return faults
    }

    private struct Row {
        let id: String
        let first: Bool
        let last: Bool
        let top: Double
        let bottom: Double
    }

    private struct Frame {
        let time: Double
        let offset: Double
        let content: Double
        let top: Double
        let bottom: Double
        let rows: [Row]

        var blank: Double {
            let end = content - offset
            let bottom = content <= self.bottom - top || self.bottom - end <= 200 ? min(self.bottom, end) : self.bottom
            var edge = top
            var gap = 0.0
            for row in rows where row.bottom > top && row.top < bottom {
                if !(row.first && row.top > edge) {
                    gap = max(gap, row.top - edge)
                }
                edge = max(edge, row.bottom)
            }
            return max(gap, bottom - edge)
        }
    }

    private func frames(in log: String) -> [Frame] {
        var found: [Frame] = []
        for line in log.split(separator: "\n") {
            guard let split = line.range(of: " | ") else { continue }
            let head = line[..<split.lowerBound].split(separator: " ")
            guard head.count > 2, head[1] == "frame", let time = Double(head[0]) else { continue }
            var values: [String: Double] = [:]
            for item in head.dropFirst(2) {
                let pair = item.split(separator: "=")
                if pair.count == 2 {
                    values[String(pair[0])] = Double(pair[1])
                }
            }
            guard values["a"] != 0, let offset = values["o"], let content = values["c"], let top = values["t"], let bottom = values["b"] else { continue }
            let rows = line[split.upperBound...].split(separator: " ").compactMap { item -> Row? in
                let parts = item.split(separator: ":")
                guard parts.count == 3, let min = Double(parts[1]), let max = Double(parts[2]) else { return nil }
                return Row(id: parts[0].filter { $0 != "^" && $0 != "$" }, first: parts[0].contains("^"), last: parts[0].contains("$"), top: min, bottom: max)
            }
            found.append(Frame(time: time, offset: offset, content: content, top: top, bottom: bottom, rows: rows))
        }
        return found
    }

    private func report(_ name: String, _ frames: [Frame]) -> [String] {
        var blank = (count: 0, time: 0.0, worst: 0.0, first: 0.0)
        var jumps: [String] = []
        for (index, frame) in frames.enumerated() {
            let gap = frame.blank
            if gap > 80 {
                let lasts = index + 1 < frames.count ? frames[index + 1].time - frame.time : 0
                if blank.count == 0 {
                    blank.first = frame.time
                }
                blank = (blank.count + 1, blank.time + lasts, max(blank.worst, gap), blank.first)
            }
            guard index > 0 else { continue }
            let old = frames[index - 1]
            let shifts = old.rows.compactMap { row -> (id: String, screen: Double, content: Double)? in
                guard let new = frame.rows.first(where: { $0.id == row.id }) else { return nil }
                let shown = (row.bottom > old.top && row.top < old.bottom) || (new.bottom > frame.top && new.top < frame.bottom)
                guard shown else { return nil }
                return (row.id, new.top - row.top, new.top + frame.offset - row.top - old.offset)
            }
            if let worst = shifts.filter({ abs($0.screen) > 30 && abs($0.content) > 30 }).max(by: { abs($0.screen) < abs($1.screen) }) {
                jumps.append(String(format: "%.3f %@ %.0f pt (content %.0f -> %.0f)", frame.time, String(worst.id.suffix(6)), worst.screen, old.content, frame.content))
            }
        }
        note("\(name): \(frames.count) frames, blank \(blank.count) for \(String(format: "%.2f", blank.time)) s up to \(Int(blank.worst)) pt from \(blank.first), jumps \(jumps.count): \(jumps.prefix(12).joined(separator: "; "))")
        guard frames.isEmpty || blank.count > 0 || !jumps.isEmpty else { return [] }
        return ["\(name): \(frames.isEmpty ? "no frames" : "\(blank.count) blank frames, \(jumps.count) jumps")"]
    }

    private func scrollLog(_ name: String) -> String {
        host("scrolllog", "\(probeName)/\(name)")
        guard let folder = ProcessInfo.processInfo.environment["PROBE_OUT"] else { return "" }
        return (try? String(contentsOfFile: "\(folder)/\(probeName)/\(name).txt", encoding: .utf8)) ?? ""
    }

    private struct Motion {
        var jumps = 0
        var text = ""
    }

    private func motion(after chat: String, in log: String) -> Motion {
        let lines = log.split(separator: "\n").map(String.init)
        guard let start = lines.lastIndex(where: { $0.contains("position \(chat) ") }) else {
            return Motion(jumps: -1, text: "no position line in the scroll log (\(lines.count) lines)")
        }
        func value(_ key: String, _ line: String) -> Double? {
            guard let range = line.range(of: " \(key)=") else { return nil }
            return Double(line[range.upperBound...].prefix { $0 != " " })
        }
        var top: Double?
        var viewport: Double?
        var bottom: Double?
        var last: String?
        var samples: [(time: Double, id: String, place: Double)] = []
        for line in lines[start...] {
            let words = line.split(separator: " ")
            guard let time = Double(words.first ?? "") else { continue }
            if line.contains(" geo ") {
                top = value("t", line)
                viewport = value("v", line)
            } else if line.contains(" last "), words.count > 2 {
                last = String(words[2])
                bottom = value("max", line)
            } else {
                continue
            }
            guard let top, let viewport, let bottom, let last, viewport > 0 else { continue }
            let place = bottom - top - viewport
            if let previous = samples.last, previous.id == last, abs(previous.place - place) < 0.5 {
                continue
            }
            samples.append((time, last, place))
        }
        guard let final = samples.last else {
            return Motion(jumps: 1, text: "no samples")
        }
        var arrived: Int?
        for (index, sample) in samples.enumerated() where sample.id == final.id && abs(sample.place - final.place) <= 4 {
            if arrived == nil {
                arrived = index
            }
        }
        guard let first = arrived else {
            return Motion(jumps: 1, text: "never at its final place")
        }
        var jumps = 0
        var away: [String] = []
        for index in first..<samples.count {
            let sample = samples[index]
            let lasts = index + 1 < samples.count ? samples[index + 1].time - sample.time : 1
            guard abs(sample.place - final.place) > 40 || sample.id != final.id, lasts >= 0.016 else { continue }
            jumps += 1
            away.append(String(format: "+%.2fs %.0f pt for %.0f ms", sample.time - samples[first].time, sample.place - final.place, lasts * 1000))
        }
        let summary = "\(samples.count) samples over \(String(format: "%.2f", final.time - samples[0].time)) s, final place \(Int(final.place)), \(jumps) moves away after reaching it \(away.prefix(10))"
        return Motion(jumps: jumps, text: summary)
    }

    private var jump: XCUIElement {
        app.buttons.matching(identifier: "chat.scrollToBottom").firstMatch
    }

    private var composer: XCUIElement {
        let placeholder = NSPredicate(format: "placeholderValue CONTAINS %@ OR placeholderValue CONTAINS %@", "Нерон", "Neron")
        let view = app.textViews.matching(placeholder).firstMatch
        if view.exists {
            return view
        }
        let field = app.textFields.matching(placeholder).firstMatch
        if field.exists {
            return field
        }
        let views = app.textViews
        return views.count > 0 ? views.element(boundBy: views.count - 1) : app.textFields.element(boundBy: max(0, app.textFields.count - 1))
    }

    private var composerFrame: CGRect {
        composer.exists ? composer.frame : .zero
    }

    private var attachFrame: CGRect {
        let attach = button("Прикрепить", exact: true)
        return attach.exists ? attach.frame : .zero
    }

    private var viewTop: CGFloat {
        let menu = button("Чаты", exact: true)
        return menu.exists ? menu.frame.maxY + 4 : 110
    }

    private var viewBottom: CGFloat {
        let field = composerFrame
        return field.minY > 0 ? field.minY - 8 : screen.maxY - 120
    }

    private func gap() -> CGFloat {
        guard jump.exists else { return -1 }
        let field = composerFrame
        let attach = attachFrame
        let top = [field.minY, attach.minY].filter { $0 > 0 }.min() ?? screen.maxY
        return top - jump.frame.maxY
    }

    private func row(_ session: String) -> XCUIElement {
        let found = app.buttons.matching(identifier: "chat-row-\(session)").firstMatch
        if found.exists {
            return found
        }
        return app.descendants(matching: .any).matching(identifier: "chat-row-\(session)").firstMatch
    }

    private func openChat(_ session: String) {
        let target = row(session)
        if !(target.exists && target.isHittable) {
            let menu = button("Чаты", exact: true)
            if menu.waitForExistence(timeout: 5), menu.isHittable {
                menu.tap()
            }
            _ = waitFor(5) { row(session).exists && row(session).isHittable }
            pause(0.5)
        }
        for attempt in 1...3 {
            tap(row(session))
            if waitFor(4, { !(row(session).exists && row(session).isHittable) }) {
                break
            }
            note("chat \(session) did not open after tap \(attempt)")
        }
        pause(1.5)
    }

    private func scrollUp(times: Int) {
        let x = screen.midX
        for _ in 0..<times {
            drag(x, screen.height * 0.3, to: x, screen.height * 0.72, speed: 500, press: 0.05, hold: 0.4)
            pause(0.4)
        }
    }

    private func enter(_ text: String) throws {
        let field = composer
        try require(field.waitForExistence(timeout: 15), "No composer text field")
        field.tap()
        pause(0.6)
        field.typeText(text)
        pause(0.8)
    }

    private func tapSend() throws {
        let send = button("Отправить", exact: true)
        try require(send.waitForExistence(timeout: 5), "No «Отправить» button after typing")
        send.tap()
        pause(0.5)
    }

    private func resetFake(_ scenario: String = "scroll") throws {
        let state = fake("POST", "/fake/reset", ["scenario": scenario])
        try require(state["scenario"] as? String == scenario, "Fake hub did not reset: \(state)")
    }

    private func darkShot(_ label: String) {
        setAppearance(.dark)
        pause(1.5)
        shot(label)
        setAppearance(.light)
        pause(1)
    }

    private func nodes(_ match: (XCUIElementSnapshot) -> Bool) -> [XCUIElementSnapshot] {
        guard let root = try? app.snapshot() else { return [] }
        var found: [XCUIElementSnapshot] = []
        func visit(_ node: XCUIElementSnapshot) {
            if match(node) {
                found.append(node)
            }
            for child in node.children {
                visit(child)
            }
        }
        visit(root)
        return found
    }

    private func paragraphs() -> [Paragraph] {
        let top = viewTop
        let bottom = viewBottom
        var seen: [String: CGRect] = [:]
        for node in nodes({ $0.label.hasPrefix("Абзац ") || $0.label.hasPrefix("Вопрос ") }) {
            let frame = node.frame
            guard frame.height > 0, frame.minY >= top, frame.maxY <= bottom else { continue }
            let key = String(node.label.prefix(14))
            if seen[key] == nil {
                seen[key] = frame
            }
        }
        return seen.map { Paragraph(label: $0.key, frame: $0.value) }.sorted { $0.frame.minY < $1.frame.minY }
    }

    private func visible(_ prefix: String) -> Bool {
        let top = viewTop
        let bottom = viewBottom
        return nodes { $0.label.hasPrefix(prefix) }.contains { node in
            node.frame.height > 0 && node.frame.maxY > top && node.frame.minY < bottom
        }
    }

    private func newestStreamed() -> String? {
        let numbers = nodes { $0.label.hasPrefix("Абзац Д1.") }.compactMap { node -> Int? in
            let rest = node.label.dropFirst("Абзац Д1.".count)
            return Int(rest.prefix { $0.isNumber })
        }
        return numbers.max().map { "Абзац Д1.\($0):" }
    }

    private func describe(_ list: [Paragraph]) -> String {
        list.map { "\($0.label)@\(Int($0.frame.minY))" }.joined(separator: " ")
    }
}
