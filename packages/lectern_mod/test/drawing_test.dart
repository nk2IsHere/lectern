// The drawing of a mod's screen between the mod and Lectern.
import 'package:lectern_mod/host.dart';
import 'package:test/test.dart';

/// A mod that draws what the test asks for.
final class _Mod extends Player {
  void Function(ScreenValues v, Drawing to) draws = (_, _) {};
  final drawn = <String>[];

  @override
  List<String> get screens => const ['one', 'two'];

  @override
  List<String> get pictures => const ['ahead'];

  @override
  Map<String, String> get replaces => const {'prompt': 'two'};

  @override
  void drawScreen(String name, ScreenValues values, Drawing to) {
    drawn.add(name);
    draws(values, to);
  }
}

final class _Orders implements PlayerOrders {
  @override
  void noSuchMethod(Invocation invocation) {}
}

/// The values of a screen, of which a test changes some.
final class _Source implements ScreenSource {
  final items = <String, Map<String, Object>>{};
  final changed = <String>{};
  bool whole = true;
  int _version = -1;

  void set(String item, Map<String, Object> values) {
    items[item] = values;
    changed.add(item);
  }

  @override
  void write(ValuesWriter to, int version) {
    final all = whole || version != _version;
    if (all) to.whole();
    for (final item in all ? items.keys : changed) {
      to.item(item);
      for (final MapEntry(:key, :value) in items[item]!.entries) {
        switch (value) {
          case final double d:
            to.number(key, d);
          case final bool b:
            to.flag(key, value: b);
          default:
            to.text(key, '$value');
        }
      }
    }
    changed.clear();
    whole = false;
    _version = version;
  }
}

void main() {
  late _Mod mod;
  late PlayerHost host;
  final log = <String>[];
  final list = DrawnList(), source = _Source();
  setUp(() {
    log.clear();
    host = PlayerHost.direct(
      () => mod = _Mod(),
      _Orders(),
      folders: const ModFolders(own: '', data: '', cache: ''),
      log: log.add,
    );
    source
      ..items.clear()
      ..whole = true;
  });

  void draw([int screen = 0]) => host.draw(
    screen,
    list,
    source,
    width: 1280,
    height: 720,
    pad: true,
    time: 3,
  );

  /// The orders of the drawing with their values.
  List<List<num>> orders() => [
    for (var at = 1; at < list.length; at = DrawnList.after(list.words, at))
      [
        for (var i = at; i <= at + DrawOp.counts[list.words[at].toInt()]; i++)
          list.words[i],
      ],
  ];

  test('the mod says which screens and pictures it has', () {
    expect(host.screens, ['one', 'two']);
    expect(host.pictures, ['ahead']);
    expect(host.replaces, {'prompt': 'two'});
    draw(1);
    expect(mod.drawn, ['two']);
    expect(list.count, 1);
  });

  test('a mod reads the values and gets their changes alone', () {
    source
      ..set('a', {'n': 0.5, 'on': true, 'text': 'Übung …'})
      ..set('b', {'n': 2.0});
    late List<Object?> seen;
    mod.draws = (v, to) => seen = [
      v.number('a', 'n'), v.flag('a', 'on'), v.text('a', 'text'), //
      v.number('b', 'n', -1), v.has('b', 'n'), v.number('a', 'text', 9),
      to.width, to.pad, to.time,
    ];
    draw();
    expect(seen, [0.5, true, 'Übung …', 2.0, true, 9.0, 1920.0, true, 3.0]);
    // Another value, and a key that is gone.
    source.set('a', {'n': 0.75});
    draw();
    expect(seen.take(5), [0.75, false, null, 2.0, true]);
    // An item that is gone.
    source.items.remove('b');
    source.whole = true;
    draw();
    expect(seen.skip(3).take(2), [-1.0, false]);
  });

  test('a text and a shape go over once', () {
    final shape = Shape()..rect(0, 0, 1, 2);
    final ring = Shape.without(Shape()..rect(-1, -1, 2, 3), shape);
    mod.draws = (_, to) => to
      ..shape(ring)
      ..shape(shape, smooth: false)
      ..picture('stone', 0, 0, 5, 5)
      ..picture('stone', 5, 0, 9, 5, missing: 0x80202020);
    draw();
    expect(host.names.texts, ['stone']);
    expect(host.names.shapes.map((s) => s.without), [-1, 0]);
    expect(host.names.shapes[1].words, [DrawOp.box, -1, -1, 2, 3]);
    final first = list.length;
    draw();
    expect(list.length, lessThan(first));
    expect(host.names.shapes, hasLength(2));
    expect(orders().first, [DrawOp.shape, 1, 1]);
    expect(orders().last.last, 0x80202020);
  });

  test('texts and buttons part the shapes, with the colour before them', () {
    mod.draws = (_, to) => to
      ..colour(0xFF336699)
      ..rect(0, 0, 1, 1)
      ..text('Hello', 10, 20, ax: 1)
      ..shade(0xFFFFFF, 0.25)
      ..inPixels = true
      ..button(InputDevice.pad, 14, 1, 2, fight: true)
      ..line(0, 0, 1, 1, 2)
      ..inPixels = false;
    draw();
    expect(
      [for (var i = 0; i < list.count; i++) list[i].isWidget],
      [false, true, false, true, false],
    );
    expect(list[1].colour, [0x33 / 255, 0x66 / 255, 0x99 / 255, 1]);
    expect(list[4].colour[3], 0.25);
    expect((list[2].inPixels, list[4].inPixels), (false, true));
  });

  test('a drawing with a mistake is not drawn and the next one is whole', () {
    mod.draws = (_, to) => to
      ..text('First', 0, 0)
      ..push();
    draw();
    expect(list.count, 0);
    expect(log.single, contains('without its pop'));
    mod.draws = (_, to) => to.fill();
    draw();
    expect(log.last, contains('begins with begin'));
    source.set('a', {'n': 1.0});
    late double seen;
    mod.draws = (v, to) {
      seen = v.number('a', 'n');
      to.text('First', 0, 0);
    };
    draw();
    expect((list.count, seen, host.names.texts.first), (3, 1.0, 'First'));
  });

  test('a mod with new texts in each frame does not fill the memory', () {
    var n = 0;
    mod.draws = (_, to) => to.text('text ${n++}', 0, 0);
    for (var i = 0; i < 5000; i++) {
      draw();
      final w = list[1];
      expect(host.names.texts[list.words[w.from + 1].toInt()], 'text ${n - 1}');
    }
    expect(host.names.texts.length, lessThan(2100));
  });

  test('a picture that the look lacks, and the next frame', () {
    var lacks = false;
    mod.draws = (_, to) {
      lacks = to.lacks('stone');
      to
        ..picture('stone', 0, 0, 1, 1)
        ..again();
    };
    draw();
    expect((lacks, list.again), (false, true));
    host.missing('stone');
    draw();
    expect(lacks, isTrue);
    host.picturesChanged();
    draw();
    expect(lacks, isFalse);
  });

  test('a mod that was left draws nothing', () {
    draw();
    host.leave();
    draw();
    expect(list.count, 0);
  });

  test('the items of a list', () {
    final got = <String>[];
    mod.draws = (v, _) {
      got.clear();
      v.each('prompts', got.add);
    };
    source
      ..set('prompts#2', {'kind': 'press'})
      ..set('prompts#10', {'kind': 'mash'})
      ..set('prompts', {'kind': 'none'})
      ..set('other#1', {'kind': 'none'});
    draw();
    expect(got, ['prompts#2', 'prompts#10']);
    source.set('prompts#2', const {});
    draw();
    expect(got, ['prompts#10']);
  });

  test('a drawing without a shape paints nothing', () {
    mod.draws = (_, to) => to.colour(0xFFFFFFFF);
    draw();
    expect(list.paints, isFalse);
    mod.draws = (_, to) => to.rect(1, 2, 3, 4);
    draw();
    expect(list.paints, isTrue);
  });
}
