import XCTest

final class GolosProbe: ProbeCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(hubURL == nil, "PROBE_HUB is not set")
        continueAfterFailure = true
    }

    private func clean() {
        fake("POST", "/fake/reset", ["scenario": "probe"])
    }

    private func scenarios(_ names: [String], limit: TimeInterval) {
        clean()
        let set = names.joined(separator: ",")
        launchHub(arguments: ["-AkaiOpenChat", "ses_three", "-GolosRun", set])
        let began = Date()
        var done: [[String: Any]] = []
        while Date().timeIntervalSince(began) < limit {
            pause(2)
            let reports = fake("GET", "/fake/voice")["reports"] as? [[String: Any]] ?? []
            done = reports.filter { names.contains($0["scenario"] as? String ?? "") }
            if reports.contains(where: { $0["scenario"] as? String == "end" && $0["set"] as? String == set }) {
                break
            }
        }
        for name in names {
            let row = done.last { $0["scenario"] as? String == name }
            let good = row?["ok"] as? Bool ?? false
            note("\(good ? "OK" : "FAIL") \(name) \(row.map { "\($0)" } ?? "no report")")
            XCTAssertTrue(good, "\(name): \(row.map { "\($0)" } ?? "no report")")
        }
    }

    func testP_pauses() {
        scenarios(["d-pause-drop", "d-pause-lag", "d-pause-mid"], limit: 120)
    }

    func testA_dictation() {
        scenarios(["d-plain", "d-stop-drop", "d-lag-drop", "d-mid-drop", "d-no-done", "d-refused", "d-restart", "d-retry", "d-call", "d-limit", "d-limit-drop"], limit: 400)
    }

    func testB_voice() {
        scenarios(["v-plain", "v-drop", "v-silent", "v-restart", "v-refused", "v-replaced"], limit: 400)
    }

    func testC_voice() {
        scenarios(["v-carried", "v-quiet-drop", "v-speaking-drop", "v-unplugged", "v-call", "v-mute"], limit: 400)
    }

    func testD_reading() {
        scenarios(["p-queue", "p-restart", "r-plain", "r-cut", "r-empty", "r-headphones", "r-call", "r-unplugged"], limit: 300)
    }

    private func dictate(appearance: Appearance, language: String, labels: [String]) throws {
        clean()
        fake("POST", "/fake/voice/plan", ["plans": [["drop_on_stop": true]], "batch": [["fail": true, "wait": 0], ["fail": true, "wait": 0]]])
        launchHub(appearance: appearance, language: language, arguments: ["-AkaiOpenChat", "ses_three", "-GolosSay", "1-6", "-colorScheme", appearance.rawValue])
        let mark = "\(appearance.rawValue)-\(language)"
        let mic = button(labels[0], exact: true)
        try require(mic.waitForExistence(timeout: 20), "No microphone button")
        pause(1)
        mic.tap()
        pause(4.5)
        shot("recording-\(mark)")
        button(labels[1], exact: true).tap()
        let again = app.alerts.buttons[labels[2]]
        try require(again.waitForExistence(timeout: 10), "No message about the failure")
        pause(0.6)
        shot("failure-\(mark)")
        note("message: \(app.alerts.firstMatch.staticTexts.allElementsBoundByIndex.map(\.label))")
        again.tap()
        pause(1.5)
        try require(again.waitForExistence(timeout: 10), "No message after the second failure")
        pause(0.6)
        shot("failure-again-\(mark)")
        again.tap()
        let words = app.descendants(matching: .any).matching(NSPredicate(format: "value CONTAINS %@", "слово1 слово2 слово3 слово4 слово5 слово6")).firstMatch
        XCTAssertTrue(words.waitForExistence(timeout: 10), "The words did not reach the field")
        pause(0.6)
        shot("words-\(mark)")
        XCTAssertFalse(app.alerts.firstMatch.exists, "The message is still on the screen")
    }

    func testE_retryLight() throws {
        try dictate(appearance: .light, language: "ru", labels: ["Диктовать", "Остановить диктовку", "Попробовать снова"])
    }

    func testF_retryDark() throws {
        try dictate(appearance: .dark, language: "en", labels: ["Dictate", "Stop dictation", "Try again"])
    }

    func testG_reconnecting() {
        for (appearance, language, size) in [(Appearance.light, "ru", "1"), (.dark, "en", "1"), (.light, "ru", "1.5"), (.dark, "en", "1.5")] {
            launch("voice-reconnecting", appearance: appearance, language: language, arguments: ["-colorScheme", appearance.rawValue, "-textScale", size])
            pause(2.5)
            shot("reconnecting-\(appearance.rawValue)-\(language)-\(size)")
            app.terminate()
        }
    }
}
