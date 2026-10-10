import Cocoa
import FlutterMacOS

@main
class AppDelegate: FlutterAppDelegate {
  override func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    return true
  }

  override func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
    return true
  }

  // Spike 2f: SPIKE_HIDDEN=1 runs without a visible window or Dock icon, to
  // check that offscreen Scene.render + Picture.toImage still work.
  override func applicationDidFinishLaunching(_ notification: Notification) {
    super.applicationDidFinishLaunching(notification)
    if ProcessInfo.processInfo.environment["SPIKE_HIDDEN"] == "1" {
      NSApp.setActivationPolicy(.accessory)
      mainFlutterWindow?.orderOut(nil)
    }
  }
}
