import Cocoa
import FlutterMacOS

/// The Dart VM's new-generation size (MB) the player runs with on an engine
/// that takes GC flags in release builds (the mcsm6 engine's feature bit 4,
/// prismarine's third_party/flutter_engine patch 0007). Every scavenge stops
/// the whole isolate group (sim, workers, UI); a larger new generation means
/// fewer.
/// 64 MB (2026-10-22, M2 Pro, five big scenes, --verbose_gc): scavenges
/// ~38/s → ~10/s and their pauses ~41 → ~19 ms per second against the VM's
/// 16 MB, each ~2 ms instead of ~1.1. The linux and windows runners use the
/// same default.
let mcsmDefaultNewGenMB = 64

/// Sets the engine's Dart flags for this run before the engine starts:
/// `--new_gen_semi_max_size` from `--new-gen=<MB>` (0: the VM's default),
/// else [mcsmDefaultNewGenMB], plus MCSM_DART_FLAGS (comma-separated, e.g.
/// `--verbose_gc`). Only on the mcsm6 engine (Flutter's engine and mcsm5
/// have no features export, InternalFlutterGpu_PrismarineFeatures since
/// prismarine1; their release builds ignore the environment's switches, and a
/// stock profile build would refuse the flag).
/// FLUTTER_ENGINE_SWITCHES already set (tools/profiler/bin/profile_player.dart) wins.
func mcsmApplyDartFlags() {
  let env = ProcessInfo.processInfo.environment
  if env["FLUTTER_ENGINE_SWITCHES"] != nil { return }
  // RTLD_DEFAULT: every image loaded (FlutterMacOS is, at launch).
  guard let sym = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "InternalFlutterGpu_PrismarineFeatures")
  else { return }
  typealias Features = @convention(c) () -> Int64
  if unsafeBitCast(sym, to: Features.self)() & 4 == 0 { return }
  var mb = mcsmDefaultNewGenMB
  if let a = CommandLine.arguments.first(where: { $0.hasPrefix("--new-gen=") }),
    let v = Int(a.dropFirst("--new-gen=".count))
  {
    mb = v
  }
  var flags: [String] = mb > 0 ? ["--new_gen_semi_max_size=\(mb)"] : []
  if let extra = env["MCSM_DART_FLAGS"], !extra.isEmpty { flags.append(extra) }
  if flags.isEmpty { return }
  setenv("FLUTTER_ENGINE_SWITCHES", "1", 1)
  setenv("FLUTTER_ENGINE_SWITCH_1", "dart-flags=" + flags.joined(separator: ","), 1)
}

class MainFlutterWindow: NSWindow {
  override func awakeFromNib() {
    mcsmApplyDartFlags()
    let flutterViewController = FlutterViewController()
    let windowFrame = self.frame
    self.contentViewController = flutterViewController
    self.setFrame(windowFrame, display: true)

    RegisterGeneratedPlugins(registry: flutterViewController)

    // "mcsm/cursor" warp(x, y): the game's cursor warps (the exe's
    // SetCursorPos, where the cursor shows) move the OS pointer. (x, y) are
    // Flutter logical coordinates, top-left origin of the view. Mouse-look
    // holds the pointer instead (MouseLook).
    let cursor = FlutterMethodChannel(
      name: "mcsm/cursor", binaryMessenger: flutterViewController.engine.binaryMessenger)
    // setHidden(bool): the game area hides the OS cursor (the game draws
    // S1's own). Flutter's "none" cursor is only a blank image, which
    // macOS's shake-to-locate still enlarges; a hidden cursor has nothing to
    // enlarge. CursorHider keeps NSCursor's hide/unhide paired and shows the
    // cursor while the app is inactive.
    let hider = cursorHider
    // An unattended or capture run never moves or hides the user's pointer,
    // whatever the game thinks of its focus (a replayed route carries the
    // recorded "focus", so free walk's reticle warps used to grab the user's
    // mouse during agents' runs, 2026-10-24).
    let unattended = Self.unattended
    cursor.setMethodCallHandler { [weak self] call, result in
      if unattended {
        result(nil)
        return
      }
      if call.method == "setHidden" {
        hider.wanted = (call.arguments as? Bool) ?? false
        result(nil)
        return
      }
      guard call.method == "warp", let a = call.arguments as? [Double], a.count == 2,
        !MouseLook.held, let window = self
      else {
        result(nil)
        return
      }
      let view = flutterViewController.view
      // The answer says when the pointer jumped and from where, so the
      // player can tell events made before the warp (they arrive after it
      // with the old position) from those after: [µs, x, y], the time on
      // NSEvent.timestamp's clock (seconds since startup, which Flutter's
      // pointer events carry as µs), the place in the view's coordinates.
      let from = view.convert(window.convertPoint(fromScreen: NSEvent.mouseLocation), from: nil)
      let at = ProcessInfo.processInfo.systemUptime
      CGWarpMouseCursorPosition(warpPoint(view: view, window: window, x: a[0], y: a[1]))
      // Cuts short the suppression of mouse events a warp starts [INF]; it
      // does not end it, hence the hold for mouse-look.
      CGAssociateMouseAndMouseCursorPosition(1)
      result([
        at * 1_000_000, Double(from.x),
        Double(view.isFlipped ? from.y : view.bounds.height - from.y),
      ])
    }

    // Capture runs render offscreen: the window stays on screen (so frames
    // keep being scheduled) but is fully transparent, passes the mouse
    // through and never activates (no Dock icon, no focus taken).
    if CommandLine.arguments.contains(where: { $0.hasPrefix("--capture=") }) {
      NSApp.setActivationPolicy(.accessory)
      self.alphaValue = 0
      self.ignoresMouseEvents = true
      self.hasShadow = false
      // On every Space, so opening it never switches the user's Space (out
      // of a full-screen app, onto the desktop).
      self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    } else if CommandLine.arguments.contains("--background=on")
      || (ProcessInfo.processInfo.environment["MCSM_BACKGROUND"] == "1"
        && !CommandLine.arguments.contains("--background=off"))
    {
      // Unattended real-time runs (--background=on: profiles, checks; any start
      // from a shell with MCSM_BACKGROUND=1, which the gate sets, e.g.
      // integration tests) must not need or disturb the user: the app never
      // activates or takes keyboard focus (so the game's pointer warps never
      // fire), the window passes clicks through, and it can't show anything
      // over what the user looks at. It floats (a covered window goes
      // "hidden" and Flutter stops scheduling frames) at 1 % opacity (a
      // 0-alpha window counts as not visible), and sits off the screen but
      // for one point at the right edge (placed below), so whatever its
      // frames hold, the user sees at most one dim point. Until 2026-11-01
      // it sat in the bottom-right corner at its full size; at play size
      // (--window) that overlay covered the user's screen, and its
      // composites, corrupted under GPU load (metal_frames.dart), showed
      // there as white streaked triangles and garbled text over the user's
      // game and other apps. (A window under every app's windows instead
      // went "hidden" behind the user's full-screen game and drew no frames:
      // the gate's realtime_isolate_test hung.)
      NSApp.setActivationPolicy(.accessory)
      background = true
      // No App Nap or timer throttling for a window nobody looks at (fully
      // transparent windows saw 0.5–1.7 s frame stalls).
      activity = ProcessInfo.processInfo.beginActivity(
        options: [.userInitiated, .latencyCritical], reason: "unattended mcsm run")
      self.isRestorable = false
      self.alphaValue = 0.01
      self.hasShadow = false
      self.ignoresMouseEvents = true
      self.level = .floating
      self.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
    }

    // "mcsm/window": the key window, which the game's focus follows (the
    // exe's input gate and the pointer warps). A panel of another process
    // (Spotlight, a screenshot's overlay) takes the key window while the app
    // stays active, which Flutter's lifecycle doesn't report. key(bool) on
    // each change, isKey answered; unattended runs never become key and
    // report nothing (the player keeps them focused).
    let windowChannel = FlutterMethodChannel(
      name: "mcsm/window", binaryMessenger: flutterViewController.engine.binaryMessenger)
    windowChannel.setMethodCallHandler { [weak self] call, result in
      guard call.method == "isKey", !unattended, let window = self else {
        result(nil)
        return
      }
      result(window.isKeyWindow)
    }
    displayBridge = DisplayBridge(window: self, controller: flutterViewController)
    let center = NotificationCenter.default
    if !unattended {
      MouseLook.install(window: self, view: flutterViewController.view, hider: hider)
      for (name, key) in [
        (NSWindow.didBecomeKeyNotification, true), (NSWindow.didResignKeyNotification, false),
      ] {
        center.addObserver(forName: name, object: self, queue: .main) { _ in
          // The user's pointer is free the moment the window loses the
          // keyboard, whatever the player's frame is doing.
          if !key { MouseLook.release() }
          windowChannel.invokeMethod("key", arguments: key)
        }
      }
    }
    center.addObserver(
      forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
    ) { _ in
      MouseLook.release()
      hider.active = false
    }
    center.addObserver(
      forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { _ in hider.active = true }
    center.addObserver(
      forName: NSApplication.willTerminateNotification, object: nil, queue: .main
    ) { _ in
      MouseLook.release()
      hider.wanted = false
    }

    super.awakeFromNib()
    if background {
      // After setup (restoration and the nib's own frame would otherwise
      // win).
      // --window=WxH (points): an unattended run at a play size, to profile
      // what the GPU does at the user's resolution (default 480×270; with
      // --shot-at 1920×1080, the screenshot's full size).
      var size =
        CommandLine.arguments.contains(where: { $0.hasPrefix("--shot-at=") })
        ? NSSize(width: 1920, height: 1080) : NSSize(width: 480, height: 270)
      if let arg = CommandLine.arguments.first(where: { $0.hasPrefix("--window=") }) {
        let parts = arg.dropFirst("--window=".count).split(separator: "x")
        if parts.count == 2, let w = Double(parts[0]), let h = Double(parts[1]) {
          size = NSSize(width: w, height: h)
        }
      }
      // Off the screen but for its top-left point, at the middle of the
      // right edge (clear of the menu bar and a bottom Dock): the window
      // keeps a screen and stays visible to the OS, so it renders at the
      // display's rate, and shows the user one point at 1 % opacity.
      let place = { [weak self] in
        guard let self = self, let screen = NSScreen.main else { return }
        let f = screen.frame
        self.setFrame(
          NSRect(
            x: f.maxX - 1, y: f.midY - size.height + 1, width: size.width,
            height: size.height),
          display: true)
      }
      place()
      DispatchQueue.main.async(execute: place)
    }
  }

  /// The OS cursor's hiding over the game area ("mcsm/cursor" setHidden).
  let cursorHider = CursorHider()

  /// The display's dynamic range for the build-time mods ("mcsm/display").
  private var displayBridge: DisplayBridge?

  /// Unattended runs never become the key window (no keyboard focus).
  private var background = false

  /// Captures, --background=on, or MCSM_BACKGROUND=1 (unless
  /// --background=off): the runs nobody watches.
  static var unattended: Bool {
    let args = CommandLine.arguments
    return args.contains(where: { $0.hasPrefix("--capture=") })
      || args.contains("--background=on")
      || (ProcessInfo.processInfo.environment["MCSM_BACKGROUND"] == "1"
        && !args.contains("--background=off"))
  }
  private var activity: NSObjectProtocol?
  // An unattended window may sit off the screen (AppKit would pull it back).
  override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect {
    background ? frameRect : super.constrainFrameRect(frameRect, to: screen)
  }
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

  /// Mouse-look holds the pointer (MouseLook): no cursor wherever the
  /// pointer was left.
  var held = false { didSet { apply() } }

  /// The app is active (an inactive app's hidden cursor would stay hidden
  /// over other apps' windows on some systems; show it meanwhile).
  var active = true { didSet { apply() } }

  private func apply() {
    let want = (wanted || held) && active
    if want && !hidden {
      hide()
      hidden = true
    } else if !want && hidden {
      unhide()
      hidden = false
    }
  }
}

/// A point in the view (Flutter logical coordinates, top-left origin) in
/// CoreGraphics' global display coordinates (points, top-left origin of the
/// main display), where CGWarpMouseCursorPosition puts the pointer.
func warpPoint(view: NSView, window: NSWindow, x: Double, y: Double) -> CGPoint {
  let inView = NSPoint(x: x, y: view.isFlipped ? y : view.bounds.height - y)
  let onScreen = window.convertPoint(toScreen: view.convert(inView, to: nil))
  let top = NSScreen.screens.first?.frame.height ?? 0
  return CGPoint(x: onScreen.x, y: top - onScreen.y)
}

/// Mouse-look without warps. While the game hides its cursor and re-centres
/// it every frame (S2's reticle; the exe's SetCursorPos and GetCursorPos),
/// the player holds the pointer: it is dissociated from the mouse where the
/// game set it, and the game reads the mouse's own movement, summed here.
/// A warp every frame fought the hand (the pointer stood still for frames
/// mid-motion and the events around each warp disagreed with its place).
///
/// The player calls it through the Objective-C runtime on the main thread
/// (Flutter's merged platform and UI threads): +totalX, +totalY, and
/// +holdAtX:y: and +letGoAtX:y: with view coordinates. Unattended runs never
/// install it, so a hold is refused and the pointer is never touched.
@objc(McsmMouseLook) final class MouseLook: NSObject {
  /// The mouse's movement summed since launch, in points, y down: every
  /// move and drag event's delta, which keeps coming while the pointer is
  /// dissociated and carries the system's pointer acceleration, as the
  /// pointer's own travel does. Only grows; readers take differences.
  private static var sumX = 0.0
  private static var sumY = 0.0
  private static var monitor: Any?
  private static weak var window: NSWindow?
  private static weak var view: NSView?
  private static var hider: CursorHider?

  /// The pointer is dissociated from the mouse.
  private(set) static var held = false

  static func install(window: NSWindow, view: NSView, hider: CursorHider) {
    self.window = window
    self.view = view
    self.hider = hider
    // Moves reach the key window wherever the held pointer stands, not
    // only through the view's tracking area.
    window.acceptsMouseMovedEvents = true
    if monitor != nil { return }
    monitor = NSEvent.addLocalMonitorForEvents(matching: [
      .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged,
    ]) { e in
      sumX += Double(e.deltaX)
      sumY += Double(e.deltaY)
      return e
    }
  }

  @objc static func totalX() -> Double { sumX }
  @objc static func totalY() -> Double { sumY }

  /// Holds the pointer at (x, y) in the view: one warp there, then the
  /// pointer stays while the mouse moves. Refused (false) unattended or
  /// without the key window of the active app.
  @objc(holdAtX:y:) static func hold(atX x: Double, y: Double) -> Bool {
    guard monitor != nil, let w = window, let v = view, w.isKeyWindow, NSApp.isActive
    else { return false }
    if held { return true }
    CGWarpMouseCursorPosition(warpPoint(view: v, window: w, x: x, y: y))
    CGAssociateMouseAndMouseCursorPosition(0)
    held = true
    hider?.held = true
    return true
  }

  /// Lets the pointer go at (x, y) in the view, where the game's cursor is.
  /// Nothing when not held (the runner may have let go already: focus).
  @objc(letGoAtX:y:) static func letGo(atX x: Double, y: Double) {
    guard held else { return }
    if let w = window, let v = view {
      CGWarpMouseCursorPosition(warpPoint(view: v, window: w, x: x, y: y))
    }
    release()
  }

  /// Re-associates the pointer where it is (focus lost, quit).
  static func release() {
    guard held else { return }
    CGAssociateMouseAndMouseCursorPosition(1)
    held = false
    hider?.held = false
  }
}

/// The channel "mcsm/display" with the dynamic range of the window's display
/// for the build-time mods and the switch of the view's surfaces.
///
/// `samples` answers, at each point [x, y] of a list, each content
/// surface's width, bytes a pixel and RGBA there, for checks of what reaches
/// the compositor.
/// `range` answers `supported`, `potential` and `current`, the display's
/// potential and current headroom over SDR white from NSScreen's EDR values.
/// `setRange` with `hdr` and `headroom` gives the view's surfaces that
/// headroom through the engine's `setPrismarineHeadroom:`, or 0 for SDR, and
/// answers 1 for HDR surfaces and 0 for SDR ones. Once a second, and when
/// the window moves to another display, `changed` sends the range again when
/// a value moved by more than 2 %.
final class DisplayBridge {
  init(window: NSWindow, controller: FlutterViewController) {
    self.window = window
    self.controller = controller
    channel = FlutterMethodChannel(
      name: "mcsm/display", binaryMessenger: controller.engine.binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(nil)
        return
      }
      switch call.method {
      case "range":
        result(self.range())
      case "samples":
        let points = call.arguments as? [[Double]] ?? []
        result(points.map { self.sample(x: $0.first ?? 0, y: $0.last ?? 0) })
      case "setRange":
        let a = call.arguments as? [String: Any] ?? [:]
        let hdr = a["hdr"] as? Bool ?? false
        result(self.set(headroom: hdr ? (a["headroom"] as? Double ?? 0) : 0))
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    NotificationCenter.default.addObserver(
      forName: NSWindow.didChangeScreenNotification, object: window, queue: .main
    ) { [weak self] _ in self?.send(force: true) }
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      self?.send(force: false)
    }
  }

  private weak var window: NSWindow?
  private weak var controller: FlutterViewController?
  private let channel: FlutterMethodChannel
  private var timer: Timer?
  private var sent: (Double, Double) = (1, 1)

  private func range() -> [String: Any] {
    let screen = window?.screen ?? NSScreen.main
    let potential = Double(screen?.maximumPotentialExtendedDynamicRangeColorComponentValue ?? 1)
    let current = Double(screen?.maximumExtendedDynamicRangeColorComponentValue ?? 1)
    sent = (potential, current)
    return ["supported": potential > 1, "potential": potential, "current": current]
  }

  private func send(force: Bool) {
    let was = sent
    let now = range()
    let moved = { (a: Double, b: Double) in abs(a - b) > 0.02 * max(a, b) }
    if force || moved(was.0, sent.0) || moved(was.1, sent.1) {
      channel.invokeMethod("changed", arguments: now)
    } else {
      sent = was
    }
  }

  /// Each content surface's width, bytes a pixel and RGBA at (x, y) in the
  /// view's points from its top left, as the compositor receives them:
  /// extended sRGB in half floats on HDR surfaces, 8-bit values over 255 on
  /// SDR ones.
  private func sample(x: Double, y: Double) -> [Double] {
    guard let root = controller?.view.layer else { return [] }
    var out: [Double] = []
    func walk(_ l: CALayer, _ origin: CGPoint) {
      let o = CGPoint(x: origin.x + l.frame.origin.x, y: origin.y + l.frame.origin.y)
      if let c = l.contents, CFGetTypeID(c as CFTypeRef) == IOSurfaceGetTypeID(),
        l.frame.width > 0
      {
        let surface = c as! IOSurfaceRef
        let scale = Double(IOSurfaceGetWidth(surface)) / Double(l.frame.width)
        let px = Int((x - o.x) * scale), py = Int((y - o.y) * scale)
        if px >= 0, py >= 0, px < IOSurfaceGetWidth(surface), py < IOSurfaceGetHeight(surface) {
          out += [Double(IOSurfaceGetWidth(surface)), Double(IOSurfaceGetBytesPerElement(surface))]
          out += read(surface, px, py)
        }
      }
      for s in l.sublayers ?? [] { walk(s, o) }
    }
    walk(root, .zero)
    return out
  }

  private func read(_ surface: IOSurfaceRef, _ px: Int, _ py: Int) -> [Double] {
    IOSurfaceLock(surface, .readOnly, nil)
    defer { IOSurfaceUnlock(surface, .readOnly, nil) }
    let row = IOSurfaceGetBaseAddress(surface) + py * IOSurfaceGetBytesPerRow(surface)
    if IOSurfaceGetBytesPerElement(surface) == 8 {
      let p = (row + px * 8).assumingMemoryBound(to: UInt16.self)
      return (0..<4).map { halfValue(p[$0]) }
    }
    let p = (row + px * 4).assumingMemoryBound(to: UInt8.self)
    // BGRA as macOS's 8-bit surfaces hold it.
    return [p[2], p[1], p[0], p[3]].map { Double($0) / 255 }
  }

  private func set(headroom: Double) -> Int {
    // The engine's call, on engines that have it (feature bit 65536).
    let sel = Selector(("setPrismarineHeadroom:"))
    guard let c = controller, c.responds(to: sel) else { return 0 }
    typealias SetHeadroom = @convention(c) (AnyObject, Selector, CGFloat) -> Void
    let f = unsafeBitCast(c.method(for: sel), to: SetHeadroom.self)
    f(c, sel, CGFloat(headroom))
    return headroom > 0 ? 1 : 0
  }
}

/// The value of the half float bits [h]; Float16 is missing on x86_64.
func halfValue(_ h: UInt16) -> Double {
  let sign: Double = h & 0x8000 != 0 ? -1 : 1
  let exp = Int((h >> 10) & 0x1f), mant = Double(h & 0x3ff)
  if exp == 0 { return sign * mant / 1024 / 16384 }
  if exp == 0x1f { return mant == 0 ? sign * .infinity : .nan }
  return sign * (1 + mant / 1024) * pow(2, Double(exp - 15))
}
