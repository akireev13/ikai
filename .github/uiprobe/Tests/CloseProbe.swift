import XCTest

final class CloseProbe: ProbeCase {
    private let shop = "prj_shop0000000000000000000"
    private let mark = "Новая строка"

    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(hubURL == nil, "PROBE_HUB is not set")
        continueAfterFailure = true
        let state = fake("POST", "/fake/reset", ["scenario": "projects-shots"])
        try require(state["scenario"] as? String == "projects-shots", "Fake hub did not reset: \(state)")
    }

    func testInstructions() throws {
        launchHub(arguments: ["-AkaiOpenProject", shop])
        try cycle("instructions", open: "project.instructions", field: "project.instructions.editor")
        try tapID("project.instructions")
        try fill("project.instructions.editor")
        try tapID("project.instructions.save")
        XCTAssertTrue(waitGone(byID("project.instructions.editor")), "Save did not close the editor")
        XCTAssertFalse(drop.exists, "Save asked a question")
        XCTAssertTrue(waitFor(10) { (project()["instructions"] as? String ?? "").contains(mark) }, "Save did not reach the server")
    }

    func testSkill() throws {
        launchHub(arguments: ["-AkaiOpenProject", shop])
        try cycle("skill", open: "project.skill", field: "skill.description")
    }

    func testNewSkill() throws {
        launchHub(arguments: ["-AkaiOpenProject", shop])
        try cycle("new-skill", open: "project.skills.add", field: "skill.description")
    }

    func testNewProject() throws {
        launchHub(arguments: ["-AkaiShowSidebar", "1"])
        try cycle("new-project", open: "sidebar.projects.new", field: "project.create.name")
    }

    func testVoiceSettings() throws {
        launchHub()
        let settingsButton = button("Настройки", exact: true)
        if !(settingsButton.exists && settingsButton.isHittable) {
            tap(button("Чаты", exact: true))
            _ = waitFor(5) { settingsButton.exists && settingsButton.isHittable }
        }
        tap(settingsButton)
        pause(1.5)
        let link = button("Открыть Настройки", exact: true)
        for _ in 0..<12 where !(link.exists && link.isHittable) {
            swipe(.up, speed: 500)
            pause(0.6)
        }
        try require(link.exists && link.isHittable, "No «Открыть Настройки» in the Speech section")
        shot("voice-row")
        link.tap()
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        let opened = settings.wait(for: .runningForeground, timeout: 15)
        pause(2)
        shot("voice-settings")
        note("system settings opened: \(opened)")
        XCTAssertTrue(opened, "The button did not open the system Settings")
        settings.terminate()
        app.activate()
    }

    func testVoiceNames() throws {
        let settings = XCUIApplication(bundleIdentifier: "com.apple.Preferences")
        settings.launchArguments = ["-AppleLanguages", "(ru)", "-AppleLocale", "ru_RU"]
        settings.launch()
        pause(3)
        let access = settings.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Универсальный доступ")).firstMatch
        for _ in 0..<5 where !(access.exists && access.isHittable) {
            settings.swipeUp(velocity: 600)
            pause(0.6)
        }
        shot("settings-root")
        if access.exists, access.isHittable {
            access.tap()
            pause(2)
            shot("settings-access")
            settings.swipeUp(velocity: 600)
            pause(1)
            shot("settings-access-below")
            note(settings.staticTexts.allElementsBoundByIndex.prefix(60).map(\.label).joined(separator: " | "))
        }
        settings.terminate()
    }

    private var drop: XCUIElement {
        button("Не сохранять", exact: true)
    }

    private var keep: XCUIElement {
        button("Продолжить", exact: true)
    }

    private func cycle(_ label: String, open: String, field: String) throws {
        let before = NSDictionary(dictionary: fake("GET", "/fake/projects")["projects"].map { ["projects": $0] } ?? [:])
        try tapID(open)
        try require(byID(field).waitForExistence(timeout: 10), "\(label): no \(field)")
        try cancel()
        XCTAssertTrue(waitGone(byID(field)), "\(label): Cancel without changes did not close the sheet")
        XCTAssertFalse(drop.exists, "\(label): Cancel without changes asked a question")
        pause(1)
        try tapID(open)
        try fill(field)
        try cancel()
        try require(drop.waitForExistence(timeout: 5), "\(label): Cancel did not ask")
        XCTAssertTrue(keep.exists && keep.isHittable, "\(label): no «Продолжить»")
        shot("\(label)-question")
        keep.tap()
        pause(1)
        XCTAssertFalse(drop.exists, "\(label): the question stayed")
        XCTAssertTrue((byID(field).value as? String ?? "").contains(mark), "\(label): the text is lost after «Продолжить»")
        let bar = self.button("Отменить", exact: true).frame
        drag(screen.midX, bar.midY, to: screen.midX, screen.height * 0.95, speed: 2500, press: 0.05)
        pause(1.2)
        shot("\(label)-after-swipe")
        XCTAssertTrue(byID(field).exists, "\(label): a swipe closed the sheet with unsaved text")
        try cancel()
        try require(drop.waitForExistence(timeout: 5), "\(label): the second Cancel did not ask")
        drop.tap()
        XCTAssertTrue(waitGone(byID(field)), "\(label): «Не сохранять» did not close the sheet")
        shot("\(label)-closed")
        let after = NSDictionary(dictionary: fake("GET", "/fake/projects")["projects"].map { ["projects": $0] } ?? [:])
        XCTAssertEqual(before, after, "\(label): something reached the server")
        pause(1)
    }

    private func cancel() throws {
        let button = self.button("Отменить", exact: true)
        try require(button.waitForExistence(timeout: 5), "No «Отмена»")
        button.tap()
    }

    private func byID(_ id: String) -> XCUIElement {
        let query = app.descendants(matching: .any).matching(identifier: id)
        return query.allElementsBoundByIndex.first { $0.exists && $0.isHittable } ?? query.firstMatch
    }

    private func tapID(_ id: String) throws {
        let target = byID(id)
        try require(target.waitForExistence(timeout: 20), "Not found: \(id)")
        for _ in 0..<5 where !byID(id).isHittable || byID(id).frame.maxY > screen.height * 0.75 {
            drag(screen.midX, screen.height * 0.6, to: screen.midX, screen.height * 0.35, speed: 500)
            pause(0.8)
        }
        byID(id).tap()
        pause(1)
    }

    private func fill(_ id: String) throws {
        try require(byID(id).waitForExistence(timeout: 10), "Not found: \(id)")
        byID(id).tap()
        pause(0.6)
        byID(id).typeText(mark)
        pause(0.6)
    }

    private func project() -> [String: Any] {
        (fake("GET", "/fake/projects")["projects"] as? [[String: Any]] ?? []).first { $0["id"] as? String == shop } ?? [:]
    }
}
