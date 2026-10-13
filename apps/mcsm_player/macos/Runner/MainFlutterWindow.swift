import Cocoa
import FlutterMacOS

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // "mcsm/cursor" warp(x, y): the game's cursor warps (the exe's
    // SetCursorPos; the reticle re-centres every frame) move the OS pointer.
    // (x, y) are Flutter logical coordinates, top-left origin of the view.
    CGEventSource(stateID: .combinedSessionState)?.localEventsSuppressionInterval = 0
    let cursor = FlutterMethodChannel(
      name: "mcsm/cursor", binaryMessenger: flutterViewController.engine.binaryMessenger)
    cursor.setMethodCallHandler { [weak self] call, result in
      guard call.method == "warp", let a = call.arguments as? [Double], a.count == 2,
        let window = self
      else {
        result(nil)
        return
      }
      let view = flutterViewController.view
      let inView = NSPoint(x: a[0], y: view.isFlipped ? a[1] : view.bounds.height - a[1])
      let onScreen = window.convertPoint(toScreen: view.convert(inView, to: nil))
      let top = NSScreen.screens.first?.frame.height ?? 0
      CGWarpMouseCursorPosition(CGPoint(x: onScreen.x, y: top - onScreen.y))
      CGAssociateMouseAndMouseCursorPosition(1)
      result(nil)
    }

    // Capture runs render offscreen: the window stays on screen (so frames
    // keep being scheduled) but is fully transparent, passes the mouse
    // through and never activates (no Dock icon, no focus taken).
    if CommandLine.arguments.contains(where: { $0.hasPrefix("--capture=") }) {
      NSApp.setActivationPolicy(.accessory)
      self.alphaValue = 0
      self.ignoresMouseEvents = true
      self.hasShadow = false
    }

    super.awakeFromNib()
  }
}
