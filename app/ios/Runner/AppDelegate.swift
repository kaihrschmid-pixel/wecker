import ActivityKit
import AlarmKit
import AppIntents
import AVFoundation
import Flutter
import SwiftUI
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private static var kanal: FlutterMethodChannel?

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    let kanal = FlutterMethodChannel(name: "wecker/geraet", binaryMessenger: engineBridge.applicationRegistrar.messenger())
    AppDelegate.kanal = kanal
    kanal.setMethodCallHandler { ruf, antwort in
      let a = ruf.arguments as? [String: Any] ?? [:]
      switch ruf.method {
      case "planen":
        guard #available(iOS 26.0, *) else { return antwort(0) }
        let zeiten = (a["zeiten"] as? [NSNumber] ?? []).map(\.int64Value)
        let klang = a["klang"] as? String ?? "", titel = a["titel"] as? String ?? "Guten Morgen!"
        Task { @MainActor in antwort(await Systemwecker.shared.planen(zeiten, klang: klang, titel: titel)) }
      case "hinweise":
        guard #available(iOS 26.0, *) else {
          return antwort([["id": "ios", "text": "Dieses Gerät braucht iOS oder iPadOS 26, damit es auch gesperrt klingelt. Bis dahin muss die App offen bleiben."]])
        }
        let fehlt = AlarmManager.shared.authorizationState == .denied
        antwort(fehlt ? [["id": "wecker", "text": "Der Wecker darf nicht klingeln. Tippe hier und erlaube „Wecker“."]] : [])
      case "oeffnen":
        if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
        antwort(nil)
      default:
        antwort(FlutterMethodNotImplemented)
      }
    }
  }

  static func alarmGeoeffnet() { kanal?.invokeMethod("alarm", arguments: nil) }
}

@available(iOS 26.0, *)
struct WeckerDaten: AlarmMetadata {}

/// „Stopp“ und „Aufgabe lösen“ öffnen beide die App. Die Nachweck-Alarme bleiben gestellt, bis dort die Aufgabe gelöst ist.
@available(iOS 26.0, *)
struct AufgabeOeffnen: LiveActivityIntent {
  static let title: LocalizedStringResource = "Aufgabe lösen"
  static let openAppWhenRun = true
  static let isDiscoverable = false

  func perform() async throws -> some IntentResult {
    await MainActor.run { AppDelegate.alarmGeoeffnet() }
    return .result()
  }
}

/// Stellt Wecker über AlarmKit. Die klingeln wie der eingebaute Wecker: gesperrt, stumm, im Fokus und bei beendeter App.
@available(iOS 26.0, *)
@MainActor
final class Systemwecker {
  static let shared = Systemwecker()
  private let manager = AlarmManager.shared
  private var laeuft: Task<Int, Never>?

  /// Nacheinander, damit sich zwei Planungen nicht in die Quere kommen.
  func planen(_ zeiten: [Int64], klang: String, titel: String) async -> Int {
    let vorher = laeuft
    let t = Task { @MainActor in
      _ = await vorher?.value
      return await self.stellen(zeiten, klang: klang, titel: titel)
    }
    laeuft = t
    return await t.value
  }

  /// Gleiche Zeit, gleiche Kennung: so bleibt stehen, was schon richtig gestellt ist.
  private func kennung(_ ms: Int64) -> UUID {
    UUID(uuidString: "77656368-6572-4000-8000-" + String(format: "%012llx", ms))!
  }

  private func stellen(_ zeiten: [Int64], klang: String, titel: String) async -> Int {
    if manager.authorizationState != .authorized {
      // Erst fragen, wenn es etwas zu stellen gibt
      guard !zeiten.isEmpty, (try? await manager.requestAuthorization()) == .authorized else { return 0 }
    }
    let ton = tonBereitstellen(klang)
    let art = "\(klang)|\(titel)", d = UserDefaults.standard
    let neueArt = d.string(forKey: "weckerArt") != art
    let gewollt = Dictionary(zeiten.map { (kennung($0), $0) }, uniquingKeysWith: { a, _ in a })

    var gestellt = Set<UUID>()
    for a in (try? manager.alarms) ?? [] {
      if a.state == .alerting {
        try? manager.stop(id: a.id)
        try? manager.cancel(id: a.id)
      } else if neueArt || gewollt[a.id] == nil {
        try? manager.cancel(id: a.id)
      } else {
        gestellt.insert(a.id)
      }
    }
    d.set(art, forKey: "weckerArt")

    for ms in zeiten.sorted() {
      let id = kennung(ms)
      if gestellt.contains(id) { continue }
      let wann = Date(timeIntervalSince1970: Double(ms) / 1000)
      if wann <= .now { continue }
      do {
        _ = try await manager.schedule(id: id, configuration: .alarm(
          schedule: .fixed(wann),
          attributes: AlarmAttributes<WeckerDaten>(presentation: AlarmPresentation(alert: anzeige(titel)), metadata: WeckerDaten(), tintColor: .orange),
          stopIntent: AufgabeOeffnen(),
          secondaryIntent: AufgabeOeffnen(),
          sound: ton))
        gestellt.insert(id)
      } catch {
        NSLog("Wecker: %@ nicht gestellt: %@", "\(wann)", "\(error)")
        break  // Obergrenze erreicht: die frühesten sind gestellt, der Rest folgt beim nächsten Öffnen
      }
    }
    return gestellt.count
  }

  private func anzeige(_ titel: String) -> AlarmPresentation.Alert {
    let t = LocalizedStringResource(stringLiteral: titel)
    let loesen = AlarmButton(text: "Aufgabe lösen", textColor: .white, systemImageName: "brain.head.profile")
    if #available(iOS 26.1, *) {
      return .init(title: t, secondaryButton: loesen, secondaryButtonBehavior: .custom)
    }
    return .init(
      title: t, stopButton: AlarmButton(text: "Stopp", textColor: .white, systemImageName: "stop.fill"),
      secondaryButton: loesen, secondaryButtonBehavior: .custom)
  }

  /// iOS sucht eigene Wecktöne in Library/Sounds.
  private func tonBereitstellen(_ klang: String) -> AlertConfiguration.AlertSound {
    let fm = FileManager.default
    let name = "\(klang).wav"
    guard let quelle = Bundle.main.path(forResource: FlutterDartProject.lookupKey(forAsset: "assets/klang/\(name)"), ofType: nil),
      let bib = fm.urls(for: .libraryDirectory, in: .userDomainMask).first
    else { return .default }
    let ordner = bib.appendingPathComponent("Sounds"), ziel = ordner.appendingPathComponent(name)
    if !fm.contentsEqual(atPath: quelle, andPath: ziel.path) {
      try? fm.createDirectory(at: ordner, withIntermediateDirectories: true)
      try? fm.removeItem(at: ziel)
      do { try fm.copyItem(atPath: quelle, toPath: ziel.path) } catch { return .default }
    }
    return .named(name)
  }
}
