import XCTest

/// Ranked, dragged with a finger: the row lands where it's let go, the rest close up around it,
/// and the page moves when the finger reaches its edge.
final class RankDragTests: XCTestCase {
    private var app: XCUIApplication!

    override func setUp() {
        continueAfterFailure = false
        app = XCUIApplication()
        app.launchArguments = ["-demo", "-screen", "ranked"]
        app.launch()
        XCTAssertTrue(rows.firstMatch.waitForExistence(timeout: 20), "Ranked has rows")
        // the order's seeded and the page has come to rest
        sleep(3)
    }

    private var rows: XCUIElementQuery {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'rank:'"))
    }
    /// the ids on screen, top to bottom
    private func ids() -> [String] {
        rows.allElementsBoundByIndex.map { ($0.identifier, $0.frame.minY) }.sorted { $0.1 < $1.1 }.map { $0.0 }
    }
    private func row(_ id: String) -> XCUIElement { rows.matching(identifier: id).firstMatch }
    /// the number a row says it is
    private func number(_ id: String) -> Int { Int(row(id).label.prefix { $0.isNumber }) ?? 0 }

    func testHoldingARowAndDraggingItPutsItThere() {
        let was = ids()
        XCTAssertGreaterThanOrEqual(was.count, 3)
        let from = row(was[2]).coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        let to = row(was[0]).coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5))
        from.press(forDuration: 0.7, thenDragTo: to, withVelocity: .slow, thenHoldForDuration: 0.4)
        sleep(2)
        let now = ids()
        XCTAssertEqual(Array(now.prefix(3)), [was[2], was[0], was[1]], "third goes first, the others move down one")
        XCTAssertEqual(Array(now.prefix(3)).map(number), [1, 2, 3], "and they're renumbered")
        // still there after it's saved and the page has loaded again
        sleep(2)
        XCTAssertEqual(Array(ids().prefix(3)), [was[2], was[0], was[1]])
    }

    func testTheGripTakesItToTheEndPastTheEdgeOfTheScreen() {
        let first = ids()[0]
        let from = row(first).coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.5))
        let edge = app.windows.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.94, dy: 0.88))
        from.press(forDuration: 0.1, thenDragTo: edge, withVelocity: .default, thenHoldForDuration: 3)
        sleep(2)
        XCTAssertGreaterThanOrEqual(number(first), 6, "number one was carried down past what was on screen")
    }
}
