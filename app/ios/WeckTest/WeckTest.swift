import XCTest

/// Stellt im Simulator einen Probealarm und beendet die App. Ob es danach klingelt, beobachtet tool/wecktest_beobachten.py von außen:
/// Beim Weckton stürzt der Startbildschirm des Simulators ab (Fehler in Apples ToneLibrary, iOS 26.5), und XCTest verliert die Verbindung.
/// Läuft nur in der CI, siehe tool/ios_wecktest.sh.
final class WeckTest: XCTestCase {
  let app = XCUIApplication()
  let system = XCUIApplication(bundleIdentifier: "com.apple.springboard")

  func bild(_ name: String) {
    let a = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
    a.name = name
    a.lifetime = .keepAlways
    add(a)
  }

  func knopf(_ enthaelt: String, in a: XCUIApplication) -> XCUIElement {
    a.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS[c] %@", enthaelt)).firstMatch
  }

  func testStellen() throws {
    continueAfterFailure = false
    app.launch()
    // Rest eines früheren Versuchs: der Probealarm läuft noch
    let rest = knopf("Probealarm abbrechen", in: app)
    if rest.waitForExistence(timeout: 20) { rest.tap() }
    let probe = knopf("Probealarm in", in: app)
    XCTAssertTrue(knopf("Wecker an", in: app).waitForExistence(timeout: 60), "Startseite erscheint")
    bild("1-startseite")
    for _ in 0..<8 where !(probe.exists && probe.isHittable) { app.swipeUp() }
    probe.tap()
    // iOS fragt beim ersten Mal, ob die App Wecker stellen darf
    let erlauben = system.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "Erlauben"])).firstMatch
    if erlauben.waitForExistence(timeout: 10) { erlauben.tap() }
    sleep(2)
    XCUIDevice.shared.press(.home)
    app.terminate()  // selbst mit beendeter App muss es klingeln
  }
}
