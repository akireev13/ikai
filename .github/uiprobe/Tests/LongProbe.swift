import XCTest

final class LongProbe: ProbeCase {
    private let chat = "ses_long"
    private let other = "ses_scroll_a"
    private let variant = "mixed"

    override var records: Bool { false }

    func testOpenRunning1() throws {
        try openRunning()
    }

    func testOpenRunning2() throws {
        try openRunning()
    }

    func testOpenRunning3() throws {
        try openRunning()
    }

    private func openRunning() throws {
        try prepare(running: true)
        open()
        pause(4)
        snap("opened")
        peek("opened", times: 9)
        for index in 1...5 {
            mark("back \(index)")
            drag(200, 520, to: 200, 300, speed: 900, press: 0.02)
            pause(0.8)
        }
        snap("back")
    }

    func testFling() throws {
        try prepare(running: true)
        open()
        pause(4)
        for index in 1...10 {
            mark("fling up \(index)")
            drag(200, 260, to: 200, 560, speed: 2600, press: 0.01)
            pause(index % 3 == 0 ? 2 : 0.2)
            if index % 3 == 0 {
                snap("up-\(index)")
            }
        }
        for index in 1...10 {
            mark("fling down \(index)")
            drag(200, 560, to: 200, 260, speed: 2600, press: 0.01)
            pause(index % 3 == 0 ? 2 : 0.2)
            if index % 3 == 0 {
                snap("down-\(index)")
            }
        }
        pause(2)
        snap("end")
    }

    func testAnswerField() throws {
        try prepare(running: false)
        open()
        pause(4)
        try send("Задай вопрос")
        let field = answerField
        try require(waitFor(40) { field.exists }, "No answer field in the question card")
        pause(2)
        snap("card")
        note("card field \(field.frame) composer \(composer.frame)")
        field.tap()
        pause(2)
        snap("typing")
        note("typing field \(field.frame) composer \(composer.frame) keyboard \(app.keyboards.count)")
        XCTAssertLessThan(field.frame.maxY, composer.frame.minY, "The answer field is under the composer")
        XCTAssertGreaterThan(field.frame.minY, 90, "The answer field is above the screen")
        field.typeText("Свой вариант")
        pause(1)
        snap("typed")
        let typed = app.descendants(matching: .any).matching(NSPredicate(format: "value == %@", "Свой вариант")).firstMatch
        XCTAssertTrue(typed.exists, "The typed answer is not on the screen")
        XCTAssertLessThan(typed.frame.maxY, composer.frame.minY, "The answer field is under the composer after typing")
    }

    func testTopAndTurn() throws {
        try prepare(running: true)
        open()
        pause(4)
        mark("status bar")
        XCUIApplication(bundleIdentifier: "com.apple.springboard").coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.012)).tap()
        pause(4)
        snap("top")
        let first = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Вопрос Л-1:")).firstMatch
        note("first question exists \(first.exists) frame \(first.exists ? first.frame : .zero)")
        for index in 1...3 {
            mark("down \(index)")
            drag(200, 560, to: 200, 260, speed: 1500, press: 0.02)
            pause(0.8)
        }
        snap("down")
        mark("jump")
        let jump = app.buttons.matching(identifier: "chat.scrollToBottom").firstMatch
        try require(jump.waitForExistence(timeout: 5), "No scroll-to-bottom button far from the end")
        jump.tap()
        pause(2)
        snap("jumped")
        XCTAssertFalse(jump.exists, "The button stays after jumping to the end")
        mark("turn")
        XCUIDevice.shared.orientation = .landscapeLeft
        pause(3)
        snap("landscape")
        XCUIDevice.shared.orientation = .portrait
        pause(3)
        snap("portrait")
        XCTAssertFalse(jump.exists, "The chat left its end after turning the phone")
    }

    private var answerField: XCUIElement {
        let placeholder = NSPredicate(format: "placeholderValue CONTAINS %@", "Ваш ответ")
        let view = app.textViews.matching(placeholder).firstMatch
        return view.exists ? view : app.textFields.matching(placeholder).firstMatch
    }

    func testSendAndLeave() throws {
        try prepare(running: false)
        open()
        pause(5)
        snap("opened")
        try send("Сделай тихо видео заставки")
        pause(1)
        mark("home")
        XCUIDevice.shared.press(.home)
        pause(16)
        mark("activate")
        app.activate()
        pause(1)
        snap("back-1")
        pause(4)
        snap("back-5")
        peek("back")
    }

    func testSwitchChats() throws {
        try prepare(running: true)
        open()
        pause(6)
        for round in 1...2 {
            mark("switch \(round)")
            openChat(other)
            pause(1)
            openChat(chat)
            pause(4)
            snap("switched-\(round)")
            peek("switched-\(round)")
        }
    }

    private func prepare(running: Bool) throws {
        fake("POST", "/fake/health", ["ok": true])
        let state = fake("POST", "/fake/reset", ["scenario": "long"])
        try require(state["scenario"] as? String == "long", "Fake hub did not reset: \(state)")
        fake("POST", "/fake/background", ["session_id": chat, "description": "Собираю пробную версию и снимаю виджет", "ago": 120])
        fake("POST", "/fake/send", ["session_id": other, "text": "Посчитай долго"])
        if running {
            fake("POST", "/fake/send", ["session_id": chat, "text": "Сделай тихо видео заставки"])
            pause(12)
        }
    }

    private func open() {
        mark("launch \(testName)")
        launchHub(appearance: .dark, arguments: ["-AkaiOpenChat", chat, "-AkaiScrollLog", "YES", "-AkaiListVariant", variant, "-pushNotifications", "<false/>"])
    }

    private func peek(_ label: String, times: Int = 4) {
        for index in 1...times {
            mark("drag \(label) \(index)")
            drag(200, 300, to: 200, 480, speed: 700, press: 0.02)
            pause(0.8)
            snap("\(label)-rest-\(index)")
        }
    }

    private func mark(_ text: String) {
        note(String(format: "%.3f ", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 100000)) + text)
    }

    private func snap(_ label: String) {
        let image = XCUIScreen.main.screenshot().image
        mark("shot \(label)")
        let size = CGSize(width: image.size.width, height: image.size.height)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let reduced = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        guard let folder = ProcessInfo.processInfo.environment["PROBE_OUT"], let data = reduced.jpegData(compressionQuality: 0.7) else { return }
        shots += 1
        let url = URL(fileURLWithPath: folder).appendingPathComponent("\(probeName)/" + String(format: "%02d-", shots) + "\(label).jpg")
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url)
    }

    private var shots = 0

    private var composer: XCUIElement {
        let placeholder = NSPredicate(format: "placeholderValue CONTAINS %@ OR placeholderValue CONTAINS %@", "Нерон", "Neron")
        let view = app.textViews.matching(placeholder).firstMatch
        if view.exists {
            return view
        }
        return app.textFields.matching(placeholder).firstMatch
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

    private func row(_ session: String) -> XCUIElement {
        let found = app.buttons.matching(identifier: "chat-row-\(session)").firstMatch
        if found.exists {
            return found
        }
        return app.descendants(matching: .any).matching(identifier: "chat-row-\(session)").firstMatch
    }

    private func openChat(_ session: String) {
        if !(row(session).exists && row(session).isHittable) {
            let menu = button("Чаты", exact: true)
            if menu.waitForExistence(timeout: 5), menu.isHittable {
                menu.tap()
            }
            _ = waitFor(5) { row(session).exists && row(session).isHittable }
            pause(0.5)
        }
        for _ in 1...3 {
            tap(row(session))
            if waitFor(4, { !(row(session).exists && row(session).isHittable) }) {
                break
            }
        }
        pause(1)
    }
}
