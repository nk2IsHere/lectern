import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/session/frame_ends.dart';

void main() {
  testWidgets('a removed frame end no longer runs', (t) async {
    final runs = <String>[];
    void a(Duration _) => runs.add('a');
    void b(Duration _) => runs.add('b');
    FrameEnds.add(a);
    FrameEnds.add(b);
    await t.pumpWidget(const SizedBox());
    expect(runs, ['a', 'b']);
    FrameEnds.remove(a);
    runs.clear();
    await t.pumpWidget(const SizedBox(width: 1));
    expect(runs, ['b']);
    FrameEnds.remove(b);
    runs.clear();
    await t.pumpWidget(const SizedBox(width: 2));
    expect(runs, isEmpty);
  });

  testWidgets('a frame end that removes itself leaves the others', (t) async {
    final runs = <String>[];
    late void Function(Duration) once;
    once = (_) {
      runs.add('once');
      FrameEnds.remove(once);
    };
    void after(Duration _) => runs.add('after');
    FrameEnds.add(once);
    FrameEnds.add(after);
    await t.pumpWidget(const SizedBox());
    await t.pumpWidget(const SizedBox(width: 1));
    expect(runs, ['once', 'after', 'after']);
    FrameEnds.remove(after);
  });
}
