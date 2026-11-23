import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show PadState;
import 'package:mcsm_player/src/app/platform/input_map.dart';
import 'package:prismarine_pad/prismarine_pad.dart' hide PadState;

void main() {
  test('no pad: nothing is sent, so the game never sees one', () {
    final f = PadFeed();
    expect(f.update(PadReading.none), isNull);
    expect(f.update(PadReading.none), isNull);
  });

  test('a pad: its state when it changes, the idle pad once when it goes', () {
    final f = PadFeed();
    const idle = PadReading(connected: true, name: 'DualSense');
    expect(f.update(idle), PadState.idle);
    expect(f.name, 'DualSense');
    expect(f.update(idle), isNull);
    const a = PadReading(connected: true, buttons: 1);
    expect(f.update(a)!.pressed(PadState.buttonA), isTrue);
    expect(f.update(PadReading.none), PadState.idle);
    expect(f.update(PadReading.none), isNull);
  });

  test('every pad is the Xbox layout by position; d-pad as the hat', () {
    final p = padStateOf(
      const PadReading(
        connected: true,
        xbox: false,
        buttons: 1 << 1 | 1 << 10 | 1 << 13,
        leftStick: (1, 1),
        leftTrigger: 1,
      ),
    );
    expect(p.pressed(PadState.buttonB), isTrue);
    expect(p.pov, 4500); // up + right
    expect(p.xbox, isTrue); // Xbox art is all the PC game has
    expect((p.lx, p.ly), (65535, 0)); // y down in DirectInput
    expect(p.z, 65535); // left trigger pushes the shared axis up
  });
}
