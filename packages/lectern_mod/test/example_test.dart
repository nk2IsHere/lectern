// The example of a mod that draws a screen, mods/examples/play_clock.
import 'package:lectern_mod/host.dart';
import 'package:test/test.dart';

// ignore: avoid_relative_lib_imports
import '../../../mods/examples/play_clock/program/lib/main.dart';

final class _Orders implements PlayerOrders {
  @override
  void noSuchMethod(Invocation invocation) {}
}

final class _Title implements ScreenSource {
  @override
  void write(ValuesWriter to, int version) => to
    ..whole()
    ..item('clock')
    ..text('title', 'Playing');
}

void main() {
  test('the clock draws its face, its hand and the minutes', () {
    final host = PlayerHost.direct(
      PlayClock.new,
      _Orders(),
      folders: const ModFolders(own: '', data: '', cache: ''),
      log: fail,
    );
    final list = DrawnList();
    void draw(double time) => host.draw(
      0,
      list,
      _Title(),
      width: 1920,
      height: 1080,
      pad: false,
      time: time,
    );
    expect(host.screens, ['clock']);
    draw(125);
    expect(list.again, isTrue);
    expect(host.names.texts.first, 'Playing 2 min');
    expect(host.names.shapes, hasLength(2));
    final length = list.length;
    draw(126);
    expect(list.length, lessThan(length));
    expect(list.count, 3);
    // A scene without a clock.
    draw(double.nan);
    expect((list.count, list.again), (1, true));
  });
}
