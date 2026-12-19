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

    func testReopenFromCache() throws {
        try resetFake()
        launchHub(appearance: .dark, arguments: ["-AkaiOpenChat", chat])
        var alive = stays(alive: 8)
        note("first open: alive=\(alive)")
        try require(alive, "The app quit on the first open")
        openChat(sibling)
        alive = stays(alive: 5)
        note("sibling: alive=\(alive)")
        try require(alive, "The app quit after opening the sibling chat")
        openChat(chat)
        alive = stays(alive: 10)
        note("back to the chat from the sidebar: alive=\(alive)")
        try require(alive, "The app quit after coming back to the replayed chat")
        shot("back")
        app.terminate()
        pause(1)
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "IKAI did not come back")
        alive = stays(alive: 12)
        note("relaunch with the cache: alive=\(alive)")
        XCTAssertTrue(alive, "The app quit after a relaunch into the cached chat")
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
        if !row(session).exists {
            let toggles = app.buttons.matching(identifier: "sidebar.project.expand")
            note("project toggles=\(toggles.count)")
            for index in 0..<toggles.count {
                let toggle = toggles.element(boundBy: index)
                if toggle.exists, (toggle.value as? String ?? "").hasPrefix("Свёрнут") || !(toggle.value as? String ?? "").hasPrefix("Развёрнут") {
                    toggle.tap()
                    pause(0.8)
                }
            }
            _ = waitFor(5) { row(session).exists && row(session).isHittable }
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
