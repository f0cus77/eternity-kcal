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

    /// Data ze skutečného úložiště stránky se musí objevit v nativní appce.
    @MainActor func testMigration() {
        let seed = launch(["-seedWeb", "-resetNative"])
        XCTAssertTrue(text(seed, "Ukázka uložená").waitForExistence(timeout: 90))
        seed.terminate()
        let app = launch(["-resetNative"])
        XCTAssertTrue(text(app, "jsou převedená").waitForExistence(timeout: 60))
        snap("t-migrace")
        app.tabBars.buttons["Váha"].firstMatch.tap()
        XCTAssertTrue(text(app, "trend váhy").waitForExistence(timeout: 10))
        app.terminate()
        // podruhé už se nic nepřevádí a data zůstala
        let again = launch([])
        again.tabBars.buttons["Váha"].firstMatch.tap()
        XCTAssertTrue(text(again, "trend váhy").waitForExistence(timeout: 30))
        XCTAssertFalse(text(again, "jsou převedená").exists)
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
