import XCTest

/// Spielt im Simulator nach, ob sich der Wecker austricksen lässt: App beenden, Alarm abwarten, ignorieren, wieder geweckt werden.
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

  /// Teil 1: Probealarm stellen und die App beenden. Danach beobachtet tool/ios_wecktest.sh den Simulator von außen.
  func test1Stellen() throws {
    continueAfterFailure = false
    app.launch()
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
    app.terminate()
  }

  /// Teil 2: Ein Nachweck-Alarm steht auf dem Bildschirm. Antippen muss die App mit der Aufgabe öffnen.
  func test2Oeffnen() throws {
    continueAfterFailure = false
    let loesen = knopf("Aufgabe lösen", in: system)
    XCTAssertTrue(loesen.waitForExistence(timeout: 150), "Nachweck-Alarm steht an")
    loesen.tap()
    XCTAssertTrue(app.wait(for: .runningForeground, timeout: 30), "Der Alarm öffnet die App")
    XCTAssertTrue(knopf("Probealarm abbrechen", in: app).waitForExistence(timeout: 30), "Die Aufgabe steht an")
    bild("5-aufgabe")
  }
}
