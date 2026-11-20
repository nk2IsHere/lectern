import Cocoa
import FlutterMacOS
import XCTest

@testable import mcsm_player

class RunnerTests: XCTestCase {

  /// NSCursor's hide/unhide are counted: every hide needs one unhide. The
  /// hider must never hide twice or unhide without a hide, whatever order
  /// the game area's hover and the app's activation arrive in.
  func testCursorHiderStaysPaired() {
    var depth = 0
    let h = CursorHider(
      hide: { depth += 1; XCTAssertLessThanOrEqual(depth, 1) },
      unhide: { depth -= 1; XCTAssertGreaterThanOrEqual(depth, 0) })
    h.wanted = true
    XCTAssertEqual(depth, 1)
    h.wanted = true
    XCTAssertEqual(depth, 1)
    h.active = false
    XCTAssertEqual(depth, 0)
    h.wanted = false
    h.active = true
    XCTAssertEqual(depth, 0)
    var s: UInt32 = 12345
    for _ in 0..<400 {
      s = s &* 1103515245 &+ 12345
      switch (s >> 16) % 4 {
      case 0: h.wanted = true
      case 1: h.wanted = false
      case 2: h.active = true
      default: h.active = false
      }
      XCTAssertEqual(depth, h.hidden ? 1 : 0)
      XCTAssertEqual(h.hidden, h.wanted && h.active)
    }
    h.wanted = false
    XCTAssertEqual(depth, 0)
  }

  /// Mouse-look's hold hides the cursor wherever the pointer was left, and
  /// still shares the one outstanding hide with the game area's.
  func testCursorHiderHeld() {
    var depth = 0
    let h = CursorHider(hide: { depth += 1 }, unhide: { depth -= 1 })
    h.held = true
    XCTAssertEqual(depth, 1)
    h.wanted = true
    XCTAssertEqual(depth, 1)
    h.held = false
    XCTAssertEqual(depth, 1)
    h.wanted = false
    XCTAssertEqual(depth, 0)
    h.held = true
    h.active = false
    XCTAssertEqual(depth, 0)
    h.active = true
    XCTAssertEqual(depth, 1)
    h.held = false
    XCTAssertEqual(depth, 0)
  }
}
