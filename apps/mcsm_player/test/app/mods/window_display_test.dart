// The window has one range for all mods.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lectern_mod/host.dart' show Display, DisplayRange;
import 'package:mcsm_player/src/app/mods/programs/window_display.dart';

void main() {
  testWidgets('the last range beyond white holds until its mod leaves', (
    tester,
  ) async {
    final asked = <(bool, double)>[];
    const channel = MethodChannel('mcsm/display');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'range') {
        return {'supported': true, 'potential': 4.0, 'peak': 900.0};
      }
      final to = call.arguments as Map;
      asked.add((to['hdr'] as bool, to['peak'] as double));
      return 1;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    final window = WindowDisplay(offscreen: false);
    final displays = <String, List<Display>>{'a': [], 'b': []};
    var shown = 0;
    for (final id in ['a', 'b']) {
      window.listen(id, onDisplay: displays[id]!.add, onShown: () => shown++);
    }
    window
      ..start()
      ..start();
    await tester.pump();
    expect(displays['a']!.single.canShowHdr, isTrue);
    expect(displays['b'], hasLength(1));

    DisplayRange range(double peak, {bool hdr = true}) =>
        DisplayRange(hdr: hdr, headroom: 4, paperWhite: 200, peak: peak);
    await window.show('a', range(500));
    // A mod that wants no more than white leaves the other one its range.
    await window.show('b', range(100, hdr: false));
    await window.show('b', range(800));
    expect(asked, [(true, 500), (true, 500), (true, 800)]);
    expect(shown, 6);
    window.leave('b');
    await tester.pump();
    expect(asked.last, (true, 500));
    window.leave('a');
    await tester.pump();
    expect(asked.last.$1, isFalse);
    expect(asked, hasLength(5));
  });
}
