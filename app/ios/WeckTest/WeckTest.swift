import XCTest

/// Spielt im Simulator nach, ob sich der Wecker austricksen lässt: App schließen, Alarm abwarten, wegdrücken, wieder geweckt werden.
/// Läuft nur in der CI, siehe tool/ios_wecktest.rb.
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

  func testNichtAustricksbar() throws {
    continueAfterFailure = false
    app.launch()
    let probe = knopf("Probealarm in", in: app)
    XCTAssertTrue(knopf("Wecker an", in: app).waitForExistence(timeout: 60), "Startseite erscheint")
    bild("1-startseite")
    for _ in 0..<8 where !(probe.exists && probe.isHittable) { app.swipeUp() }
    bild("2-einstellungen")
    probe.tap()
    // iOS fragt beim ersten Mal, ob die App Wecker stellen darf
    let erlauben = system.alerts.buttons.matching(NSPredicate(format: "label IN %@", ["Allow", "Erlauben"])).firstMatch
    if erlauben.waitForExistence(timeout: 10) {
      bild("3-erlaubnis")
      erlauben.tap()
    }
    XCUIDevice.shared.press(.home)
    app.terminate()  // selbst mit beendeter App muss es klingeln

    let loesen = knopf("Aufgabe lösen", in: system)
    let da = loesen.waitForExistence(timeout: 60)
    bild("4-alarm")
    if !da { print(system.debugDescription) }
    XCTAssertTrue(da, "Der Systemwecker klingelt bei beendeter App")
    // Der Startbildschirm des Simulators stürzt mit offenem Alarm manchmal ab. Dann zählt der nächste Nachweck-Alarm.
    var offen = false
    for _ in 0..<3 where !offen {
      guard system.wait(for: .runningForeground, timeout: 60), loesen.waitForExistence(timeout: 150) else { continue }
      sleep(1)
      guard system.state == .runningForeground, loesen.exists else { continue }
      loesen.tap()
      offen = app.wait(for: .runningForeground, timeout: 30)
    }
    XCTAssertTrue(offen, "Der Alarm öffnet die App")
    XCTAssertTrue(knopf("Probealarm abbrechen", in: app).waitForExistence(timeout: 30), "Die Aufgabe steht an")
    bild("5-aufgabe")

    // Drücken wir uns: App beenden, ohne die Aufgabe zu lösen
    XCUIDevice.shared.press(.home)
    app.terminate()
    let wieder = loesen.waitForExistence(timeout: 200)
    bild("6-nachwecken")
    XCTAssertTrue(wieder, "Ohne gelöste Aufgabe klingelt es wieder")
  }
}
