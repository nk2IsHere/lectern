import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  // An unattended or capture run never becomes the active app: the policy is
  // set while the main nib loads, before launching finishes, so macOS doesn't
  // activate it (and pull the user to its Space) before the window's own
  // setup runs.
  override func awakeFromNib() {
    super.awakeFromNib()
    if MainFlutterWindow.unattended {
      NSApp.setActivationPolicy(.accessory)
    }
    copyOldPreferences()
  }

  /// Copies the preferences of the player's old bundle id into this one's,
  /// once. A key this bundle already has keeps its value.
  private func copyOldPreferences() {
    let defaults = UserDefaults.standard
    let done = "lecternCopiedOldPreferences"
    if defaults.bool(forKey: done) { return }
    for (key, value) in defaults.persistentDomain(forName: "dev.mcsm.mcsmPlayer") ?? [:]
    where defaults.object(forKey: key) == nil {
      defaults.set(value, forKey: key)
    }
    defaults.set(true, forKey: done)
  }

  /// Set while Dart does its last work.
  private var quitting = false

  /// Asks Dart for its last work and then agrees to quit. Flutter's own answer
  /// is a refusal, after which it quits the app itself. A logout stops at a
  /// refusal.
  override func applicationShouldTerminate(_ sender: NSApplication)
    -> NSApplication.TerminateReply
  {
    if quitting { return .terminateLater }
    guard let controller = mainFlutterWindow?.contentViewController as? FlutterViewController
    else { return .terminateNow }
    quitting = true
    var answered = false
    let agree = {
      if answered { return }
      answered = true
      sender.reply(toApplicationShouldTerminate: true)
    }
    FlutterMethodChannel(name: "mcsm/quit", binaryMessenger: controller.engine.binaryMessenger)
      .invokeMethod("closed", arguments: nil) { _ in agree() }
    // A Dart that is busy or hangs does not hold the quit up.
    RunLoop.main.add(
      Timer(timeInterval: 2, repeats: false) { _ in agree() }, forMode: .common)
    return .terminateLater
  }

  /// Ends the process before the engine shuts Dart down at the same
  /// notification. Dart waits without end for the parts of the mods that are
  /// programs of their own.
  override func applicationWillTerminate(_ notification: Notification) {
    exit(0)
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
