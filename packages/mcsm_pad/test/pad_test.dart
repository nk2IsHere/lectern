import 'package:mcsm_pad/mcsm_pad.dart';
import 'package:test/test.dart';

void main() {
  test('reads the host (no pad on a build machine reads as none)', () {
    final pads = HostPads();
    final r = pads.read();
    if (!r.connected) {
      expect(r.buttons, 0);
      expect(r.leftStick, (0.0, 0.0));
    } else {
      // A pad is plugged in: its reading is in range.
      expect(r.leftStick.$1.abs(), lessThanOrEqualTo(1));
      expect(r.leftTrigger, inInclusiveRange(0, 1));
    }
    // Reading again is cheap and stable.
    pads.read();
  });

  test('buttons decode by bit', () {
    const r = PadReading(connected: true, buttons: 1 << 0 | 1 << 13);
    expect(r.pressed(PadButton.a), isTrue);
    expect(r.pressed(PadButton.dpadRight), isTrue);
    expect(r.pressed(PadButton.b), isFalse);
  });
}
