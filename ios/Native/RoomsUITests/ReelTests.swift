import XCTest

/// 2.1.0's four, with a real finger: the reel stops on something you can start, the year card
/// opens the year and goes, a cover in search opens the log sheet, and the room's offer goes.
final class ReelTests: XCTestCase {
    private var app: XCUIApplication!

    private func launch(_ screen: String) {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-screen", screen]
        app.launch()
    }
    private func any(_ id: String) -> XCUIElement { app.descendants(matching: .any).matching(identifier: id).firstMatch }

    func testAFlickStopsOnSomethingYouCanStart() {
        launch("spin")
        let reel = any("reel")
        XCTAssertTrue(reel.waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Flick to spin."].exists)
        sleep(1)
        reel.swipeLeft()
        let landed = app.staticTexts["Tonight, then."]
        XCTAssertTrue(landed.waitForExistence(timeout: 12), "it comes to rest")
        let first = reel.label
        XCTAssertTrue(first.hasPrefix("Stopped on "), first)
        // again, the other way: never the same one twice running
        reel.swipeRight()
        XCTAssertTrue(app.staticTexts["Flick to spin."].waitForExistence(timeout: 3))
        XCTAssertTrue(landed.waitForExistence(timeout: 12))
        XCTAssertNotEqual(reel.label, first)
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Start '")).allElementsBoundByIndex.last { $0.isHittable }?.tap()
        XCTAssertTrue(reel.waitForNonExistence(timeout: 8), "starting it closes the reel")
    }

    func testTheYearCardOpensTheYearAndGoes() {
        launch("yearcard")
        let card = any("yearcard")
        guard card.waitForExistence(timeout: 20) else {
            // out of season there's no card, and there shouldn't be
            let month = Calendar.current.component(.month, from: Date())
            XCTAssertFalse([1, 12].contains(month), "it's on Home in December and January")
            return
        }
        card.tap()
        let close = app.buttons["Close"]
        XCTAssertTrue(close.waitForExistence(timeout: 8), "the year opens")
        close.tap()
        XCTAssertTrue(card.waitForNonExistence(timeout: 8), "and the card's done its job")
    }

    func testACoverInSearchOpensTheLogSheet() {
        launch("seenany")
        let cover = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'seen:'")).firstMatch
        XCTAssertTrue(cover.waitForExistence(timeout: 20))
        XCTAssertEqual(app.keyboards.count, 0, "the keyboard waits")
        sleep(1)
        cover.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(format: "label == 'Rating'")).firstMatch.waitForExistence(timeout: 8))
    }

    func testTheRoomsOfferGoesWhenYouCloseIt() {
        launch("hear")
        let offer = app.staticTexts["Hear from The Pit"]
        XCTAssertTrue(offer.waitForExistence(timeout: 20))
        app.buttons["Don't show this"].firstMatch.tap()
        XCTAssertTrue(offer.waitForNonExistence(timeout: 5))
    }
}
