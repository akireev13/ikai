import XCTest

final class WidgetProbe: ProbeCase {
    private let home = XCUIApplication(bundleIdentifier: "com.apple.springboard")

    private func dump(_ label: String) {
        write(Data(home.debugDescription.utf8), to: "\(probeName)/home-\(label).txt")
        shot(label)
    }

    private func find(_ labels: [String], _ queries: [XCUIElementQuery], timeout: TimeInterval = 8) -> XCUIElement? {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            for query in queries {
                for label in labels {
                    let found = query.matching(NSPredicate(format: "label == %@", label)).firstMatch
                    if found.exists, found.isHittable {
                        return found
                    }
                }
            }
            pause(0.4)
        } while Date() < deadline
        return nil
    }

    private func neronIcon() -> XCUIElement? {
        for _ in 0..<5 {
            let found = home.icons.matching(NSPredicate(format: "label == %@", "Neron")).firstMatch
            if found.exists, found.isHittable {
                return found
            }
            home.swipeLeft()
            pause(1)
        }
        return nil
    }

    private func add(_ swipes: Int) -> Bool {
        guard let edit = find(["Edit"], [home.buttons], timeout: 6) else { dump("no-edit"); return false }
        edit.tap()
        pause(1)
        guard let gallery = find(["Add Widget", "Add Widgets"], [home.buttons, home.menuItems, home.descendants(matching: .any)]) else { dump("no-add"); return false }
        gallery.tap()
        pause(3)
        dump("gallery")
        let field = home.searchFields.firstMatch
        guard field.waitForExistence(timeout: 10) else { dump("no-search"); return false }
        field.tap()
        pause(1)
        field.typeText("Neron")
        pause(4)
        dump("search")
        let row = home.descendants(matching: .any).matching(NSPredicate(format: "label BEGINSWITH %@ AND NOT (elementType == %lu)", "Neron", XCUIElement.ElementType.searchField.rawValue))
        let rows = row.allElementsBoundByIndex.filter { $0.isHittable && $0.frame.minY > 120 && $0.elementType != .searchField }
        note("rows " + rows.map { "\($0.elementType.rawValue) \($0.label) \($0.frame)" }.joined(separator: " | "))
        guard let target = rows.first else { return false }
        target.tap()
        pause(3)
        dump("sizes")
        for _ in 0..<swipes {
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.5)).press(forDuration: 0.05, thenDragTo: home.coordinate(withNormalizedOffset: CGVector(dx: 0.2, dy: 0.5)))
            pause(2)
        }
        let choices = home.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Add Widget"))
        guard let button = choices.allElementsBoundByIndex.last(where: { $0.isHittable }) else { dump("no-button"); return false }
        button.tap()
        pause(3)
        dump("added")
        return true
    }

    func testWidget() throws {
        continueAfterFailure = true
        launch("new")
        XCUIDevice.shared.press(.home)
        pause(2)
        dump("home")
        guard let icon = neronIcon() else { dump("no-icon"); XCTFail("no icon"); return }
        icon.press(forDuration: 1.3)
        pause(1.5)
        dump("menu")
        if let edit = find(["Edit Home Screen"], [home.buttons, home.menuItems, home.descendants(matching: .any)], timeout: 4) {
            edit.tap()
        } else {
            home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.8)).press(forDuration: 2)
        }
        pause(2)
        dump("jiggle")
        let small = add(0)
        let medium = add(1)
        note("small \(small) medium \(medium)")
        find(["Done"], [home.buttons], timeout: 4)?.tap()
        pause(2)
        dump("placed")
        for look in [Appearance.light, .dark] {
            host("stop")
            setAppearance(look)
            app.activate()
            pause(2)
            XCUIDevice.shared.press(.home)
            pause(2)
            host("record", "WidgetProbe/vidzhet-\(look.rawValue)")
            pause(28)
            shot(look.rawValue)
        }
        dump("last")
    }
}
