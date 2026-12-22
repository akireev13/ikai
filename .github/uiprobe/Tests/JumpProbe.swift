import XCTest

final class JumpProbe: ProbeCase {
    private let chat = "ses_scroll_c"
    private let other = "ses_scroll_a"
    private let third = "ses_scroll_b"

    func testSilentCommand() throws {
        let state = fake("POST", "/fake/reset", ["scenario": "scroll"])
        try require(state["scenario"] as? String == "scroll", "Fake hub did not reset: \(state)")
        note("background: \(fake("POST", "/fake/background", ["session_id": chat, "description": "Собираю пробную версию и снимаю видео", "ago": 120]))")
        note("other chat: \(fake("POST", "/fake/send", ["session_id": other, "text": "Посчитай долго"]))")
        launchHub(appearance: .dark, arguments: ["-AkaiOpenChat", chat, "-AkaiScrollLog", "YES", "-pushNotifications", "<false/>"])
        try require(waitFor(30) { composer.exists }, "The chat did not open")
        pause(3)
        shot("opened")
        try enter("Сделай тихо видео заставки")
        try tapSend()
        try require(waitFor(30) { element("Рисую видео").exists }, "The silent command did not start")
        pause(2)
        shot("silent")
        let before = scrollLog("start").split(separator: "\n").count
        note("quiet starts after log line \(before)")
        for index in 1...30 {
            pause(5)
            if index == 10 || index == 20 {
                note("third chat at \(index): \(fake("POST", "/fake/send", ["session_id": third, "text": "Коротко: который час?"]))")
            }
            host("shot", "\(probeName)/quiet-\(String(format: "%02d", index))")
        }
        let lines = scrollLog("quiet").split(separator: "\n").map(String.init)
        let quiet = Array(lines.dropFirst(before))
        let kinds = ["store load start", "store person", "store event", "store attach", "store reload", "store follow error", "stack ", "row disappear", "row appear", "pin ", "stick ", "count ", "geo ", "geometry:", "last "]
        let counts = kinds.map { kind in "\(kind.trimmingCharacters(in: .whitespaces))=\(quiet.filter { $0.contains(kind) }.count)" }
        note("quiet lines \(quiet.count): \(counts.joined(separator: ", "))")
        note("quiet disappear: \(quiet.filter { $0.contains("row disappear") }.suffix(12).joined(separator: " | "))")
        note("quiet geo: \(quiet.filter { $0.contains("geo o=") }.suffix(20).joined(separator: " | "))")
        note("release: \(fake("POST", "/fake/release", ["session_id": chat]))")
        _ = waitFor(30) { element("Видео готово").exists }
        pause(2)
        shot("done")
        _ = scrollLog("done")
    }

    private var composer: XCUIElement {
        let placeholder = NSPredicate(format: "placeholderValue CONTAINS %@ OR placeholderValue CONTAINS %@", "Нерон", "Neron")
        let view = app.textViews.matching(placeholder).firstMatch
        if view.exists {
            return view
        }
        return app.textFields.matching(placeholder).firstMatch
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

    private func scrollLog(_ name: String) -> String {
        host("scrolllog", "\(probeName)/\(name)")
        guard let folder = ProcessInfo.processInfo.environment["PROBE_OUT"] else { return "" }
        return (try? String(contentsOfFile: "\(folder)/\(probeName)/\(name).txt", encoding: .utf8)) ?? ""
    }
}
