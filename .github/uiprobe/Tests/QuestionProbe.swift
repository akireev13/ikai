import XCTest

final class QuestionProbe: ProbeCase {
    private let chat = "ses_scroll_a"

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(hubURL == nil, "PROBE_HUB is not set")
        continueAfterFailure = true
        let state = fake("POST", "/fake/reset", ["scenario": "scroll", "join": true])
        try require(state["scenario"] as? String == "scroll", "Fake hub did not reset: \(state)")
    }

    func testTapChoice() throws {
        try open("Задай вопрос про формат")
        try choose("Короткий текст", label: "choice")
    }

    func testTapLongChoice() throws {
        try open("Задай вопрос, дай варианты")
        try choose("Починить потом, отдельной мелочью, и не задерживать из-за этого выпуск, который уже готов", label: "long")
    }

    func testTicks() throws {
        try open("Задай вопрос с галочками")
        let first = button("Письмо", exact: true), second = button("Таблица", exact: true)
        try require(first.waitForExistence(timeout: 60), "No ticks on the card")
        pause(3)
        XCTAssertGreaterThanOrEqual(first.frame.height, 43.5, "The tick row is too low for a finger")
        first.tap()
        pause(0.5)
        second.tap()
        pause(0.8)
        shot("ticks-chosen")
        tap(card("Отправить"))
        try expect("[\"Письмо\", \"Таблица\"]", label: "ticks")
    }

    func testOwnAnswer() throws {
        try open("Задай вопрос про формат")
        let field = answerField()
        try require(field.waitForExistence(timeout: 60), "No answer field on the card")
        pause(3)
        field.tap()
        pause(1)
        app.typeText("Первая")
        app.typeText("\n")
        app.typeText("Вторая")
        pause(1)
        shot("own-typed")
        XCTAssertTrue(answers().isEmpty, "Return sent the answer: \(answers())")
        tap(card("Отправить"))
        try expect("Первая\nВторая", label: "own")
    }

    func testAskedWhileOpen() throws {
        launchHub(arguments: ["-AkaiOpenChat", chat])
        try write("Задай вопрос про формат")
        try choose("Таблица", label: "live")
    }

    func testAskedWhileAway() throws {
        launchHub(arguments: ["-AkaiOpenChat", chat])
        try write("Задай вопрос про формат")
        XCUIDevice.shared.press(.home)
        pause(20)
        app.activate()
        try choose("Презентация", label: "away")
    }

    func testAnswerInComposer() throws {
        try open("Задай вопрос про формат")
        try require(button("Таблица", exact: true).waitForExistence(timeout: 60), "No card")
        pause(3)
        try write("Давай таблицу")
        let gone = waitFor(20) { !button("Таблица", exact: true).exists }
        let done = waitFor(40) { finished() }
        pause(2)
        shot("composer-answer")
        note("card gone \(gone), finished \(done), pending \(runs().map { $0["pending"] ?? "-" })")
        XCTAssertTrue(gone, "The card stayed after a message from the composer")
        XCTAssertTrue(done, "Claude kept waiting after a message from the composer")
    }

    private func open(_ text: String) throws {
        let run = fake("POST", "/fake/send", ["session_id": chat, "text": text])
        try require(run["run_id"] is String, "Fake hub did not start the question: \(run)")
        launchHub(arguments: ["-AkaiOpenChat", chat])
    }

    private func choose(_ title: String, label: String) throws {
        let choice = button(title, exact: true)
        try require(choice.waitForExistence(timeout: 60), "\(label): no button «\(title)»")
        pause(3)
        shot("\(label)-card")
        try require(choice.isHittable, "\(label): the button is off the screen at \(choice.frame)")
        note("\(label): button \(choice.frame)")
        XCTAssertGreaterThanOrEqual(choice.frame.height, 43.5, "\(label): the button is too low for a finger")
        choice.tap()
        try expect(title, label: label, prefix: true)
        XCTAssertFalse(choice.exists, "\(label): the card stayed open")
    }

    private func expect(_ value: String, label: String, prefix: Bool = false) throws {
        let got = waitFor(15) { !answers().isEmpty }
        let list = answers()
        note("\(label): the server got \(list)")
        XCTAssertTrue(got && list.count == 1, "\(label): expected one answer, got \(list)")
        let same = prefix ? list.first?.hasPrefix(value) == true : normal(list.first) == normal(value)
        XCTAssertTrue(same, "\(label): the server got \(list), wanted «\(value)»")
        let done = waitFor(40) { finished() }
        pause(1.5)
        shot("\(label)-after")
        XCTAssertTrue(done, "\(label): Claude did not go on after the answer")
    }

    private func normal(_ text: String?) -> String {
        (text ?? "-").replacingOccurrences(of: "\", \"", with: "\",\"")
    }

    private func card(_ title: String) -> XCUIElement {
        let query = app.buttons.matching(NSPredicate(format: "label == %@", title))
        return query.allElementsBoundByIndex.min { $0.frame.minY < $1.frame.minY } ?? query.firstMatch
    }

    private func write(_ text: String) throws {
        let holder = NSPredicate(format: "placeholderValue CONTAINS %@ OR placeholderValue CONTAINS %@", "Нерон", "Neron")
        let view = app.textViews.matching(holder).firstMatch
        let field = view.waitForExistence(timeout: 20) ? view : app.textFields.matching(holder).firstMatch
        try require(field.exists, "No composer")
        field.tap()
        pause(0.8)
        app.typeText(text)
        pause(0.8)
        let query = app.buttons.matching(NSPredicate(format: "label == %@", "Отправить"))
        let send = query.allElementsBoundByIndex.max { $0.frame.minY < $1.frame.minY }
        try require(send != nil, "No send button")
        send?.tap()
        pause(0.5)
    }

    private func answerField() -> XCUIElement {
        let empty = NSPredicate(format: "placeholderValue == %@", "Ваш ответ")
        let view = app.textViews.matching(empty).firstMatch
        return view.waitForExistence(timeout: 30) ? view : app.textFields.matching(empty).firstMatch
    }

    private func answers() -> [String] {
        fake("GET", "/fake/state")["answers"] as? [String] ?? []
    }

    private func finished() -> Bool {
        let all = runs()
        return !all.isEmpty && all.allSatisfy { ($0["status"] as? String) == "completed" }
    }

    private func runs() -> [[String: Any]] {
        fake("GET", "/fake/state")["runs"] as? [[String: Any]] ?? []
    }
}
