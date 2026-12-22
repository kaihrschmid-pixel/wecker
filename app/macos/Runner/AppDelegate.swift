import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  private var klingelt = false
  private var aktivitaet: NSObjectProtocol?

  override func applicationDidFinishLaunching(_ notification: Notification) {
    // App Nap würde den Sekundentakt im Hintergrund ausbremsen
    aktivitaet = ProcessInfo.processInfo.beginActivity(
      options: .userInitiatedAllowingIdleSystemSleep, reason: "Wecker")
    super.applicationDidFinishLaunching(notification)
  }

  func kanalAnmelden(_ messenger: FlutterBinaryMessenger) {
    FlutterMethodChannel(name: "wecker/geraet", binaryMessenger: messenger).setMethodCallHandler { [weak self] ruf, antwort in
      guard ruf.method == "klingelt" else { return antwort(FlutterMethodNotImplemented) }
      self?.klingelt = ruf.arguments as? Bool ?? false
      antwort(nil)
    }
  }

  /// Während es klingelt, hilft auch ⌘Q nicht.
  override func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    klingelt ? .terminateCancel : super.applicationShouldTerminate(sender)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }

  override func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    mainFlutterWindow?.deminiaturize(nil)
    mainFlutterWindow?.makeKeyAndOrderFront(nil)
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool { true }
}
