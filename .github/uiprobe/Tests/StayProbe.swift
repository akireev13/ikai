import XCTest

final class StayProbe: ProbeCase {
    private let chat = "ses_scroll_a"

    func testFinishedAnswerStays() throws {
        try open()
        try send("Расскажи подробно, по шагам")
        try require(waitFor(60) { !texts("Абзац Д1.2").isEmpty }, "The answer did not start streaming")
        let done = waitFor(120) { !texts("Абзац Д1.14").isEmpty }
        XCTAssertTrue(done, "The answer did not reach its last paragraph")
        mark("last paragraph")
        let ended = waitFor(90) { fake("GET", "/fake/state")["running"] as? Int == 0 }
        mark("run ended")
        XCTAssertTrue(ended, "The run did not end")
        let before = texts("Абзац Д1.")
        mark("first look")
        pause(6)
        let after = texts("Абзац Д1.")
        mark("finished")
        let shifts = moved(before, after)
        note("shifts after the end \(shifts)")
        shot("finished")
        XCTAssertFalse(shifts.isEmpty, "The answer left the screen when it finished")
        XCTAssertTrue(shifts.allSatisfy { abs($0 - shifts[0]) <= 1 }, "The paragraphs moved apart when the answer finished: \(shifts)")
    }

    func testApprovalKeepsPlace() throws {
        try open()
        try send("Разреши выкладку, но не спеши")
        pause(4)
        for _ in 1...3 {
            drag(200, 300, to: 200, 560, speed: 900, press: 0.03)
            pause(0.4)
        }
        pause(2)
        let allow = button("Разрешить", exact: true)
        XCTAssertFalse(allow.exists && allow.isHittable, "The request came before the chat was scrolled up")
        let before = texts("Абзац ")
        mark("scrolled up")
        shot("before")
        try require(!before.isEmpty, "No paragraphs on screen after scrolling up")
        let waiting = waitFor(60) {
            let state = fake("GET", "/fake/state")
            return (state["waiting"] as? Int ?? 0) > 0
        }
        XCTAssertTrue(waiting, "The request for permission did not come")
        pause(3)
        let after = texts("Абзац ")
        mark("request came")
        shot("after")
        let shifts = moved(before, after)
        note("shifts after the request \(shifts)")
        XCTAssertFalse(shifts.isEmpty, "The chat went away from the place being read")
        XCTAssertTrue(shifts.allSatisfy { abs($0) <= 2 }, "The chat moved when the request came: \(shifts)")
        let jump = app.buttons.matching(identifier: "chat.scrollToBottom").firstMatch
        try require(jump.waitForExistence(timeout: 5), "No scroll-to-bottom button")
        jump.tap()
        try require(waitFor(8) { allow.exists && allow.isHittable }, "The request is not at the end of the chat")
        shot("card")
        allow.tap()
        XCTAssertTrue(waitFor(30) { !texts("Готово: сборка").isEmpty }, "The answer did not go on after the permission")
        shot("allowed")
    }

    func testApprovalShowsAtTheEnd() throws {
        try open()
        try send("Разреши выкладку сейчас")
        let allow = button("Разрешить", exact: true)
        XCTAssertTrue(waitFor(40) { allow.exists && allow.isHittable }, "The request is not visible at the end of the chat")
        pause(1)
        shot("card")
        XCTAssertLessThan(allow.frame.maxY, composer.frame.minY, "The request is under the composer")
    }

    private func open() throws {
        let state = fake("POST", "/fake/reset", ["scenario": "scroll"])
        try require(state["scenario"] as? String == "scroll", "Fake hub did not reset: \(state)")
        mark("launch \(testName)")
        launchHub(arguments: ["-AkaiOpenChat", chat, "-AkaiScrollLog", "YES"])
        try require(waitFor(40) { !texts("Абзац А16.3").isEmpty }, "The chat did not open at its last paragraph")
        pause(1.5)
    }

    private func texts(_ prefix: String) -> [String: CGFloat] {
        guard let root = try? app.snapshot() else { return [:] }
        var found: [String: CGFloat] = [:]
        func visit(_ node: XCUIElementSnapshot) {
            if node.label.hasPrefix(prefix), node.frame.height > 0, node.frame.maxY > 110, node.frame.minY < 760 {
                let key = String(node.label.prefix(14))
                found[key] = found[key] ?? node.frame.minY
            }
            node.children.forEach(visit)
        }
        visit(root)
        return found
    }

    private func moved(_ before: [String: CGFloat], _ after: [String: CGFloat]) -> [CGFloat] {
        before.keys.sorted().compactMap { key in after[key].map { ($0 - before[key]!).rounded() } }
    }

    private var composer: XCUIElement {
        let placeholder = NSPredicate(format: "placeholderValue CONTAINS %@ OR placeholderValue CONTAINS %@", "Нерон", "Neron")
        let view = app.textViews.matching(placeholder).firstMatch
        return view.exists ? view : app.textFields.matching(placeholder).firstMatch
    }

    private func send(_ text: String) throws {
        let field = composer
        try require(field.waitForExistence(timeout: 15), "No composer text field")
        field.tap()
        pause(0.6)
        field.typeText(text)
        pause(0.8)
        let send = button("Отправить", exact: true)
        try require(send.waitForExistence(timeout: 5), "No «Отправить» button after typing")
        mark("send")
        send.tap()
    }

    private func mark(_ text: String) {
        note(String(format: "%.3f ", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 100000)) + text)
    }
}
