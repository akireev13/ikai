import XCTest

final class ComfortProbe: ProbeCase {
    override func setUpWithError() throws {
        try super.setUpWithError()
        try XCTSkipIf(hubURL == nil, "PROBE_HUB is not set")
        continueAfterFailure = true
        fake("POST", "/fake/reset", ["scenario": "scroll"])
        fake("POST", "/fake/delay", ["connections_seconds": 0])
        fake("POST", "/fake/connections", ["connections": [
            ["name": "claude.ai Notion", "status": "connected"],
            ["name": "Calendar", "status": "needs_auth"],
        ]])
    }

    func testSwitchSurvivesReload() throws {
        try openConnections()
        let toggle = app.switches.firstMatch
        try require(toggle.waitForExistence(timeout: 20), "No switch")
        let before = value(toggle)
        fake("POST", "/fake/delay", ["connections_seconds": 6])
        tap(button("Проверить снова", exact: true))
        pause(1.5)
        at(toggle, 0.75, 0.5).tap()
        pause(1.5)
        let tapped = value(toggle)
        shot("tapped")
        pause(8)
        let after = value(toggle)
        shot("reloaded")
        let server = confirms()
        note("RESULT before \(before), tapped \(tapped), after the late list \(after), server \(server)")
        XCTAssertNotEqual(before, tapped, "The switch did not move")
        XCTAssertEqual(tapped, after, "The late list moved the switch back")
        fake("POST", "/fake/delay", ["connections_seconds": 0])
        tap(button("Проверить снова", exact: true))
        pause(4)
        XCTAssertEqual(value(toggle), after, "The next list disagrees with the switch")
    }

    func testFreshListWins() throws {
        try openConnections()
        let toggle = app.switches.firstMatch
        try require(toggle.waitForExistence(timeout: 20), "No switch")
        at(toggle, 0.75, 0.5).tap()
        pause(3)
        let own = value(toggle)
        fake("POST", "/fake/connections", ["connections": [["name": "claude.ai Notion", "status": "connected"]]])
        tap(button("Проверить снова", exact: true))
        pause(4)
        note("RESULT own \(own), after another device \(value(toggle))")
        XCTAssertNotEqual(value(toggle), own, "A change made elsewhere is not shown")
    }

    func testScanCancel() throws {
        try openConnections()
        let add = button("Добавить сервер", exact: true)
        let cancel = button("Отменить", exact: true)
        for (x, y) in offsets {
            if !cancel.exists {
                tap(add)
                try require(cancel.waitForExistence(timeout: 10), "No add sheet")
                pause(1.2)
            }
            let frame = cancel.frame
            tap(frame.midX + x, frame.midY + y)
            note("RESULT cancel \(Int(x)),\(Int(y)) of \(frame.size): \(waitGone(cancel, timeout: 2.5) ? "hit" : "miss")")
            pause(0.8)
        }
        shot("cancel")
    }

    func testScanClose() throws {
        try openConnections()
        let toggle = app.switches.firstMatch
        try require(toggle.waitForExistence(timeout: 20), "No switch")
        fake("POST", "/fake/connections", ["connections": [["name": "Nothing", "status": "connected"]]])
        let close = button("Закрыть", exact: true)
        for (x, y) in offsets {
            if !close.exists {
                at(toggle, 0.75, 0.5).tap()
                try require(close.waitForExistence(timeout: 10), "No failure card")
                pause(1)
                if x == 0, y == 0 {
                    shot("card")
                }
            }
            let frame = close.frame
            tap(frame.midX + x, frame.midY + y)
            note("RESULT close \(Int(x)),\(Int(y)) of \(frame.size): \(waitGone(close, timeout: 2.5) ? "hit" : "miss")")
            pause(0.8)
        }
    }

    private let offsets: [(CGFloat, CGFloat)] = [(0, 0), (0, 12), (0, 16), (0, 19), (0, -12), (0, -16), (0, -19), (-16, 0), (-19, 0), (16, 16), (-16, 16)]

    private func value(_ toggle: XCUIElement) -> String {
        "\(toggle.value ?? "nil")"
    }

    private func confirms() -> [String] {
        (fake("GET", "/fake/state")["connections"] as? [[String: Any]] ?? []).map { "\($0["name"] ?? "?"): \($0["confirm"] ?? "?")" }
    }

    private func openConnections() throws {
        if app.state != .runningForeground {
            launchHub()
        }
        openSettings()
        let connections = button("Подключения", exact: true)
        for _ in 0..<5 where !(connections.exists && connections.isHittable) {
            app.swipeUp()
            pause(0.5)
        }
        tap(connections)
        try require(element("Notion").waitForExistence(timeout: 30), "No Notion row in Connections")
        pause(1.5)
    }

    private func openSettings() {
        if app.state != .runningForeground {
            launchHub()
        }
        let settings = button("Настройки", exact: true)
        if !(settings.exists && settings.isHittable) {
            let menu = button("Чаты", exact: true)
            if menu.waitForExistence(timeout: 5), menu.isHittable {
                menu.tap()
            }
            _ = waitFor(5) { settings.exists && settings.isHittable }
        }
        tap(settings)
        pause(1.5)
    }
}
