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

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
