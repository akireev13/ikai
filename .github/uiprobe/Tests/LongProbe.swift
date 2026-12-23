import XCTest

final class LongProbe: ProbeCase {
    private let chat = "ses_long"
    private let other = "ses_scroll_a"

    override var records: Bool { false }

    func testOpenRunning() throws {
        try prepare(running: true)
        open()
        pause(6)
        snap("opened")
        peek("opened")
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

    func testControlCenter() throws {
        try prepare(running: true)
        open()
        pause(6)
        snap("opened")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        for round in 1...2 {
            mark("control \(round)")
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.003)).press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.92, dy: 0.7)))
            pause(1.5)
            snap("control-open-\(round)")
            springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.97)).press(forDuration: 0.1, thenDragTo: springboard.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)))
            pause(1)
            snap("control-closed-\(round)")
            pause(4)
            snap("control-later-\(round)")
        }
        peek("control")
    }

    func testBanner() throws {
        try prepare(running: false)
        open()
        pause(5)
        try send("Сделай тихо видео заставки")
        pause(14)
        snap("silent")
        fake("POST", "/fake/health", ["ok": false])
        mark("health off")
        pause(24)
        snap("banner")
        peek("banner")
        fake("POST", "/fake/health", ["ok": true])
        mark("health on")
        pause(24)
        snap("no-banner")
        peek("no-banner")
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
        launchHub(appearance: .dark, arguments: ["-AkaiOpenChat", chat, "-AkaiScrollLog", "YES", "-pushNotifications", "<false/>"])
    }

    private func peek(_ label: String) {
        for index in 1...4 {
            mark("drag \(label) \(index)")
            drag(200, 300, to: 200, 480, speed: 700, press: 0.02)
            snap("\(label)-drag-\(index)")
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
