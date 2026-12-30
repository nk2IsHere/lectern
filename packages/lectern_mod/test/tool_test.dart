// The panel of a mod's tool goes to Lectern whole, and each input comes back to
// the field that it belongs to.
import 'dart:convert';

import 'package:lectern_mod/host.dart';
import 'package:test/test.dart';

const _folders = ModFolders(own: 'own', data: 'data', cache: 'cache');

/// A mod with a tool that has a part of each kind.
final class _Mod extends Player {
  _Mod({this.twice = false});
  final bool twice;
  final seen = <String>[];
  ToolView? last;

  ToolValue _about(String label, {String? locked}) => ToolValue(
    label,
    help: 'About $label',
    edited: label == 'Slider',
    locked: locked,
    onBegin: () => seen.add('$label begins'),
    onReset: () => seen.add('$label resets'),
  );

  @override
  String get toolTitle => 'Tool';

  @override
  ToolPanel? tool(ToolView view) {
    last = view;
    if (view.scene == 'nothing') return null;
    void Function(Object?) to(String of) =>
        (v) => seen.add('$of $v');
    return ToolPanel(
      'Tool',
      note: view.scene ?? '',
      buttons: [
        ToolButton(
          'undo',
          'Undo',
          icon: ToolIcon.undo,
          lit: true,
          onPressed: () => seen.add('undo'),
        ),
        const ToolButton('grey', 'Grey'),
      ],
      fields: [
        ToolSlider(
          'slider',
          _about('Slider'),
          value: 0.25,
          text: '25 %',
          onChanged: to('slider'),
        ),
        ToolColour(
          'colour',
          _about('Colour', locked: 'Not here'),
          inset: true,
          colour: const [0, 0.5, 3],
          most: 4,
          onChanged: to('colour'),
        ),
        ToolSwitch(
          'switch',
          _about('Switch'),
          on: true,
          onChanged: to('switch'),
        ),
        ToolChoice(
          'choice',
          _about('Choice'),
          values: const ['a', 'b'],
          index: 1,
          onChanged: to('choice'),
        ),
        ToolClock('clock', _about('Clock'), hour: 13.5, onChanged: to('clock')),
        ToolPad(
          'pad',
          _about('Pad'),
          height: 30,
          turn: -90,
          text: 'Height 30',
          sun: const [1, 1, 1],
          above: const [0, 0, 1],
          horizon: const [1, 0, 0],
          onChanged: (h, t) => seen.add('pad $h $t'),
        ),
        const ToolText('text', 'A line', warns: true),
        ToolChips(
          'chips',
          values: const ['x', 'y'],
          groups: true,
          onChosen: to('chips'),
        ),
        ToolSegments(
          'segments',
          values: const [
            (label: 'One', help: 'The first', enabled: true),
            (label: 'Two', help: '', enabled: false),
          ],
          index: 0,
          onChosen: to('segments'),
        ),
        ToolHeading(
          'heading',
          'Title',
          note: '1 change',
          open: true,
          action: 'Close',
          onPressed: () => seen.add('heading'),
        ),
        ToolAction(
          'action',
          'Copy',
          onPressed: () {
            copyText('the text');
            refreshLook();
            wakeAfter(const Duration(milliseconds: 60));
          },
        ),
      ],
      footer: [
        ToolButton(
          twice ? 'undo' : 'before',
          'Before',
          onHeld: (down) => seen.add('before $down'),
        ),
      ],
    );
  }

  @override
  void toolClosed() => seen.add('closed');
  @override
  void woken() => seen.add('woken');
}

final class _Lectern implements PlayerOrders {
  final got = <String>[];
  @override
  void toolChanged() => got.add('changed');
  @override
  void copyText(String text) => got.add('copy $text');
  @override
  void refreshLook() => got.add('look');
  @override
  void wakeAfter(Duration delay) => got.add('wake ${delay.inMilliseconds}');
  @override
  dynamic noSuchMethod(Invocation i) => null;
}

void main() {
  late _Mod mod;
  late _Lectern lectern;
  late List<String> log;
  PlayerHost host({bool twice = false}) => PlayerHost.direct(
    () => mod = _Mod(twice: twice),
    lectern,
    folders: _folders,
    log: log.add,
  );
  setUp(() {
    lectern = _Lectern();
    log = [];
  });

  test('a panel with a part of each kind arrives whole', () {
    final h = host();
    expect(h.toolTitle, 'Tool');
    const view = ToolView(
      scene: 'adv_a',
      shot: (camera: 'cam', at: [1, 2, 3], toward: [0, 0, 1]),
      entry: 'adv_a/night',
      displayValues: true,
    );
    final got = h.tool(view)!;
    expect(jsonEncode(mod.last!.toJson()), jsonEncode(view.toJson()));
    expect(jsonEncode(got.toJson()), jsonEncode(mod.tool(view)!.toJson()));
    expect(got.fields.map((f) => f.runtimeType).toSet(), hasLength(11));
    expect(h.tool(const ToolView(scene: 'nothing')), isNull);
    expect(log, isEmpty);
  });

  test('each input reaches its part, and the orders reach Lectern', () {
    final h = host(), panel = h.tool(const ToolView(scene: 'adv_a'))!;
    T field<T extends ToolField>() => panel.fields.whereType<T>().single;
    panel.buttons.first.onPressed!();
    expect(panel.buttons.last.onPressed, isNull);
    final slider = field<ToolSlider>();
    slider.about.onBegin!();
    slider.onChanged(0.5);
    slider.about.onReset!();
    field<ToolColour>().onChanged([1, 0.25, 0]);
    field<ToolSwitch>().onChanged(false);
    field<ToolChoice>().onChanged(0);
    field<ToolClock>().onChanged(7);
    field<ToolPad>().onChanged(45, 10);
    field<ToolChips>().onChosen(1);
    field<ToolSegments>().onChosen(0);
    field<ToolHeading>().onPressed();
    panel.footer.single.onHeld!(true);
    expect(mod.seen, [
      'undo', 'Slider begins', 'slider 0.5', 'Slider resets', //
      'colour [1.0, 0.25, 0.0]', 'switch false', 'choice 0', 'clock 7.0', //
      'pad 45.0 10.0', 'chips 1', 'segments 0', 'heading', 'before true', //
    ]);
    expect(lectern.got.toSet(), {'changed'});
    lectern.got.clear();
    field<ToolAction>().onPressed();
    expect(lectern.got, ['copy the text', 'look', 'wake 60', 'changed']);
    h
      ..woken()
      ..toolClosed();
    expect(mod.seen.skip(13), ['woken', 'closed']);
    // An input of a panel that is gone has no part any more.
    slider.onChanged(1);
    expect(log.single, contains('no part slider'));
  });

  test('two parts with one id are a mistake of the mod', () {
    expect(host(twice: true).tool(const ToolView(scene: 'a')), isNull);
    expect(log.single, contains('two parts with the id undo'));
  });
}
