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
    // setHidden(bool): the game area hides the OS cursor (the game draws
    // S1's own). Flutter's "none" cursor is only a blank image, which
    // macOS's shake-to-locate still enlarges; a hidden cursor has nothing to
    // enlarge. CursorHider keeps NSCursor's hide/unhide paired and shows the
    // cursor while the app is inactive.
    let hider = cursorHider
    cursor.setMethodCallHandler { [weak self] call, result in
      if call.method == "setHidden" {
        hider.wanted = (call.arguments as? Bool) ?? false
        result(nil)
        return
      }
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
    } else if CommandLine.arguments.contains("--background=on")
      || (ProcessInfo.processInfo.environment["MCSM_BACKGROUND"] == "1"
        && !CommandLine.arguments.contains("--background=off"))
    {
      // Unattended real-time runs (tool/run.sh: profiles, checks; any start
      // from a shell with tools/toolchain/env.sh's MCSM_BACKGROUND=1, e.g.
      // integration tests) must not
      // need or disturb the user: the app never activates or takes keyboard
      // focus (so the game's pointer warps never fire), the window is
      // practically transparent and passes clicks through, and it floats (an
      // occluded window goes "hidden" and Flutter stops scheduling frames).
      NSApp.setActivationPolicy(.accessory)
      background = true
      // No App Nap or timer throttling for a window nobody looks at (fully
      // transparent windows saw 0.5–1.7 s frame stalls).
      activity = ProcessInfo.processInfo.beginActivity(
        options: [.userInitiated, .latencyCritical], reason: "unattended mcsm run")
      self.isRestorable = false
      // Nearly, not fully, transparent: a 0-alpha window can count as
      // not visible, and an invisible window's frames get throttled.
      self.alphaValue = 0.01
      self.hasShadow = false
      self.ignoresMouseEvents = true
      self.level = .floating
      self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    let center = NotificationCenter.default
    center.addObserver(
      forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
    ) { _ in hider.active = false }
    center.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { _ in hider.active = true }
    center.addObserver(
      forName: NSApplication.willTerminateNotification, object: nil, queue: .main
    ) { _ in hider.wanted = false }

    super.awakeFromNib()
    if background {
      // Small, in a corner, after setup (restoration and the nib's own
      // frame would otherwise win).
      // --window=WxH (points): an unattended run at a play size, to profile
      // what the GPU does at the user's resolution (default 480×270).
      var size = NSSize(width: 480, height: 270)
      if let arg = CommandLine.arguments.first(where: { $0.hasPrefix("--window=") }) {
        let parts = arg.dropFirst("--window=".count).split(separator: "x")
        if parts.count == 2, let w = Double(parts[0]), let h = Double(parts[1]) {
          size = NSSize(width: w, height: h)
        }
      }
      let place = { [weak self] in
        guard let self = self, let screen = NSScreen.main else { return }
        let v = screen.visibleFrame
        self.setFrame(
          NSRect(x: v.maxX - size.width - 12, y: v.minY + 12, width: size.width, height: size.height),
          display: true)
      }
      place()
      DispatchQueue.main.async(execute: place)
    }
  }

  /// The OS cursor's hiding over the game area ("mcsm/cursor" setHidden).
  let cursorHider = CursorHider()

  /// Unattended runs never become the key window (no keyboard focus).
  private var background = false
  private var activity: NSObjectProtocol?
  override var canBecomeKey: Bool { background ? false : super.canBecomeKey }
  override var canBecomeMain: Bool { background ? false : super.canBecomeMain }
}

/// Hides the OS cursor while the game asks for it and the app is active,
/// keeping NSCursor's counted hide/unhide calls paired: `hidden` is true
/// exactly while one hide is outstanding.
final class CursorHider {
  init(hide: @escaping () -> Void = { NSCursor.hide() },
       unhide: @escaping () -> Void = { NSCursor.unhide() }) {
    self.hide = hide
    self.unhide = unhide
  }

  private let hide: () -> Void
  private let unhide: () -> Void

  /// One NSCursor.hide() is outstanding.
  private(set) var hidden = false

  /// The game area asks for no OS cursor (the pointer is over it).
  var wanted = false { didSet { apply() } }

  /// The app is active (an inactive app's hidden cursor would stay hidden
  /// over other apps' windows on some systems; show it meanwhile).
  var active = true { didSet { apply() } }

  private func apply() {
    let want = wanted && active
    if want && !hidden {
      hide()
      hidden = true
    } else if !want && hidden {
      unhide()
      hidden = false
    }
  }
}
