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
  }

  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }
}
