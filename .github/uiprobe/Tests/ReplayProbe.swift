import XCTest

final class ReplayProbe: ProbeCase {
    private let chat = "ses_replay"
    private let sibling = "ses_replay_other1"

    func testOpenDirectly() throws {
        try resetFake()
        launchHub(appearance: .dark, arguments: ["-AkaiOpenChat", chat])
        let alive = stays(alive: 12)
        note("open directly: alive=\(alive) state=\(app.state.rawValue)")
        if alive {
            shot("opened")
        }
        XCTAssertTrue(alive, "The app quit after opening the replayed chat directly")
    }

    func testOpenFromSidebar() throws {
        try resetFake()
        launchHub(appearance: .dark, arguments: ["-AkaiOpenChat", sibling])
        pause(4)
        openChat(chat)
        let alive = stays(alive: 12)
        note("open from sidebar: alive=\(alive) state=\(app.state.rawValue)")
        if alive {
            shot("opened")
        }
        XCTAssertTrue(alive, "The app quit after opening the replayed chat from the sidebar")
    }

    private func stays(alive seconds: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while Date() < deadline {
            if app.state != .runningForeground {
                return false
            }
            pause(0.5)
        }
        return app.state == .runningForeground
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
        note("row exists=\(row(session).exists) hittable=\(row(session).isHittable)")
        if row(session).exists {
            row(session).tap()
        }
    }

    private func resetFake() throws {
        let state = fake("POST", "/fake/reset", ["scenario": "replay"])
        try require(state["scenario"] as? String == "replay", "Fake hub did not reset to replay: \(state)")
    }
}
