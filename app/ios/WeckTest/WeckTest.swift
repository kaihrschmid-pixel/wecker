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

  func testNichtAustricksbar() throws {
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

    let loesen = knopf("Aufgabe lösen", in: system)
    // Auf langsamen CI-Rechnern verstreicht der erste Alarm, bevor die App beendet ist. Dann zählt der nächste nach zwei Minuten.
    let da = loesen.waitForExistence(timeout: 200)
    if !da { bild("2-kein-alarm") }
    XCTAssertTrue(da, "Der Systemwecker klingelt bei beendeter App")
    bild("2-alarm")

    // Nichts tun. Zwei Minuten später muss es von selbst wieder klingeln.
    sleep(90)
    XCTAssertTrue(loesen.waitForExistence(timeout: 150), "Ohne gelöste Aufgabe klingelt es wieder")

    // Antippen nur zur Information: Sobald der Weckton anläuft, stürzt der Startbildschirm im Simulator ab
    // (Fehler in Apples ToneLibrary, iOS 26.5). Deshalb zählt das Ergebnis nicht.
    let lose = XCTExpectedFailure.Options()
    lose.isStrict = false
    XCTExpectFailure("Simulator stürzt beim Weckton ab", options: lose) {
      loesen.tap()
      let offen = app.wait(for: .runningForeground, timeout: 20) && knopf("Probealarm abbrechen", in: app).waitForExistence(timeout: 20)
      print("Aufgabe nach dem Antippen offen: \(offen)")
      bild("3-nach-antippen")
    }
  }
}
