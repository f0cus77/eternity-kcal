import XCTest

final class FlowTests: XCTestCase {
    private func launch(_ args: [String]) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = args + ["-AppleLanguages", "(cs)", "-AppleLocale", "cs_CZ"]
        app.launch()
        return app
    }

    private func snap(_ name: String) {
        let folder = ProcessInfo.processInfo.environment["SHOTS"] ?? "/tmp/eternity-shots"
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "\(folder)/\(name).png"))
    }

    private func text(_ app: XCUIApplication, _ part: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", part)).firstMatch
    }

    /// Čistý začátek: zapsané jídlo musí vydržet vypnutí appky.
    @MainActor func testKeepsDataAfterRestart() {
        let app = launch(["-resetNative"])
        XCTAssertTrue(app.tabBars.buttons["Týden"].firstMatch.waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 5)
        // nová appka nemá co nabídnout rychle, jídlo se zapíše z Jídel
        app.tabBars.buttons["Jídla"].firstMatch.tap()
        let egg = app.buttons.matching(NSPredicate(format: "label CONTAINS 'Vejce M'")).firstMatch
        XCTAssertTrue(egg.waitForExistence(timeout: 10))
        // celé přejetí doprava zapíše jídlo rovnou
        let from = egg.coordinate(withNormalizedOffset: CGVector(dx: 0.02, dy: 0.5))
        from.press(forDuration: 0.05, thenDragTo: from.withOffset(CGVector(dx: 360, dy: 0)), withVelocity: .default, thenHoldForDuration: 0.1)
        XCTAssertTrue(app.buttons["Vrátit"].firstMatch.waitForExistence(timeout: 5))
        app.terminate()
        let again = launch([])
        XCTAssertTrue(again.tabBars.buttons["Týden"].firstMatch.waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 5)
        XCTAssertFalse(text(again, "Zatím nic zapsaného").exists)
        snap("t-po-restartu")
    }

    @MainActor func testScreens() {
        continueAfterFailure = true
        let app = launch(["-demo", "typical"])
        let mascot = app.buttons["Zapsat jídlo"].firstMatch
        XCTAssertTrue(mascot.waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 5)
        app.swipeUp(velocity: .slow)
        Thread.sleep(forTimeInterval: 1)
        snap("t-dnes-dole")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        snap("t-dnes-konec")
        for (tab, name) in [("Týden", "tyden"), ("Váha", "vaha"), ("Jídla", "jidla")] {
            app.tabBars.buttons[tab].firstMatch.tap()
            Thread.sleep(forTimeInterval: 1.5)
            app.swipeUp(velocity: .slow)
            Thread.sleep(forTimeInterval: 1)
            snap("t-\(name)-dole")
            app.swipeUp()
            Thread.sleep(forTimeInterval: 1)
            snap("t-\(name)-konec")
        }
    }

    /// Přepínač změní režim, volba vydrží restart a horní řádek odjede s obsahem.
    @MainActor func testThemeAndHeader() {
        let app = launch(["-demo", "typical"])
        let theme = app.descendants(matching: .any)["theme"].firstMatch
        XCTAssertTrue(theme.waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 5)
        if theme.value as? String == "Vypnutý" { theme.tap(); Thread.sleep(forTimeInterval: 2) }
        theme.tap()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(theme.value as? String, "Vypnutý")
        snap("t-svetly")
        app.swipeUp()
        Thread.sleep(forTimeInterval: 1.5)
        XCTAssertFalse(theme.exists && theme.isHittable, "horní řádek má odjet s obsahem")
        snap("t-svetly-dole")
        app.terminate()
        let again = launch(["-demo", "typical"])
        let same = again.descendants(matching: .any)["theme"].firstMatch
        XCTAssertTrue(same.waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 5)
        XCTAssertEqual(same.value as? String, "Vypnutý")
        same.tap()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertEqual(same.value as? String, "Zapnutý")
    }

    /// Klepnutí na maskota otevře zápis, zavření ho vrátí, smazání jde vrátit.
    @MainActor func testMascotAndUndo() {
        let app = launch(["-demo", "typical"])
        XCTAssertTrue(app.tabBars.buttons["Týden"].firstMatch.waitForExistence(timeout: 60))
        Thread.sleep(forTimeInterval: 5)
        let bar = app.tabBars.firstMatch.frame
        let spot = app.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: bar.midX, dy: app.frame.maxY - 74))
        spot.tap()
        let close = app.buttons["Zavřít"].firstMatch
        XCTAssertTrue(close.waitForExistence(timeout: 10), "maskot neotevřel zápis")
        Thread.sleep(forTimeInterval: 1)
        snap("t-maskot-zapis")
        close.tap()
        Thread.sleep(forTimeInterval: 2)
        XCTAssertFalse(close.exists)

        app.swipeUp()
        Thread.sleep(forTimeInterval: 1)
        let plus = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Zapsat ' AND label != 'Zapsat jídlo'")).firstMatch
        XCTAssertTrue(plus.waitForExistence(timeout: 5))
        plus.tap()
        let undo = app.buttons["Vrátit"].firstMatch
        XCTAssertTrue(undo.waitForExistence(timeout: 5), "chybí Vrátit")
        snap("t-vratit")
        undo.tap()
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(undo.exists)
    }
}
