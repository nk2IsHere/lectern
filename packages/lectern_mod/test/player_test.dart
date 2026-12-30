// The calls between Lectern and the part of a mod beside the game.
import 'dart:typed_data';

import 'package:lectern_mod/host.dart';
import 'package:lectern_mod/lectern_mod.dart' show Options;
import 'package:test/test.dart';

/// A mod that keeps what Lectern gives it.
final class _Mod extends Player {
  final seen = <String>[];
  final _values = Float32List(4);
  late final _bytes = _values.buffer.asUint8List();
  bool _draws = false;

  Options get given => options;

  @override
  void optionsChanged() {
    seen.add('options ${options['a']} ${options['b']}');
    _draws = options['draw'] == '1';
    if (options['fail'] == '1') {
      options.set('lost', '1');
      throw StateError('the mod fails');
    }
  }

  @override
  void displayChanged() {
    if (display.canShowHdr) {
      showRange(
        DisplayRange(
          hdr: true,
          headroom: display.headroom,
          paperWhite: 203,
          peak: 0,
        ),
      );
    }
  }

  @override
  List<SettingRow> settings(String tab) => [
    if (tab == 'display') ...[
      ChoiceRow(
        'choice',
        'A choice',
        values: const ['One', 'Two'],
        index: 1,
        defaultIndex: 0,
        onChanged: (i) => options.set('choice', '$i'),
      ),
      SliderRow(
        'slider',
        'A slider',
        value: 0.25,
        text: preparing == null ? '25 %' : '${preparing!.done} of 9',
        defaultValue: 0.5,
        onChanged: (v) => options.set('slider', v == 0 ? null : '$v'),
      ),
      ButtonRow(
        'button',
        'A button',
        action: 'Go',
        onPressed: () => openPage('page'),
      ),
    ],
  ];

  @override
  Map<String, Map<String, Object>> page(String name) => {
    'it': {'name': name, 'count': seen.length, 'on': true},
  };

  @override
  void pageInput(String name, PageInput input) {
    seen.add('$name ${input.item} ${input.action} ${input.value}');
    if (input.action == PageInput.back) closePage();
  }

  @override
  bool get drawsLast => true;

  @override
  PipelineStates? get pipelineStates => switch (options['look']) {
    null => null,
    final v => PipelineStates('states.json', off: {v}, reflections: 2),
  };

  @override
  LastPass? get lastPass => _draws
      ? const LastPass(program: 'a/b.frag', block: 'B', look: {'x': '1'})
      : null;

  @override
  Uint8List? drawFrame(Frame frame) {
    if (!_draws || frame.renderer == 9) return null;
    _values
      ..[0] = frame.renderer.toDouble()
      ..[1] = frame.displayValues ? 1 : 0
      ..[2] = frame.brightness
      ..[3] = frame.seconds;
    return _bytes;
  }

  @override
  void rendererClosed(int renderer) => seen.add('closed $renderer');
}

final class _Lectern implements PlayerOrders {
  @override
  void ended(String reason) => ends.add(reason);
  @override
  void toolChanged() {}
  @override
  void copyText(String text) {}
  @override
  void refreshLook() {}
  @override
  void wakeAfter(Duration delay) {}

  final ends = <String>[];

  final did = <String>[];
  @override
  void setOption(String name, String? value) => did.add('set $name $value');
  @override
  void showRange(DisplayRange range) => did.add('range ${range.headroom}');
  @override
  void openPage(String name) => did.add('open $name');
  @override
  void closePage() => did.add('close');
  @override
  void lastPassChanged() => did.add('pass');
  @override
  void pipelineStatesChanged() => did.add('states');
}

void main() {
  late _Mod mod;
  late _Lectern lectern;
  late PlayerHost host;
  final log = <String>[];
  setUp(() {
    log.clear();
    lectern = _Lectern();
    host = PlayerHost.direct(
      () => mod = _Mod(),
      lectern,
      folders: const ModFolders(own: '/own', data: '/data', cache: '/cache'),
      log: log.add,
    );
  });
  tearDown(() => host.leave());

  test('a row goes to Lectern as data and its change back to the mod', () {
    expect(host.settings('graphics'), isEmpty);
    final [choice as ChoiceRow, slider as SliderRow, button as ButtonRow] = host
        .settings('display');
    expect(choice.label, 'A choice');
    expect(choice.values, ['One', 'Two']);
    expect(choice.index, 1);
    expect((slider.value, slider.step, slider.text), (0.25, 0.1, '25 %'));
    expect(button.action, 'Go');
    expect((choice.defaultIndex, slider.defaultValue), (0, 0.5));
    final later = host.settings('display', preparing: (done: 3, all: 9));
    expect((later[1] as SliderRow).text, '3 of 9');
    choice.onChanged(0);
    slider.onChanged(0.3);
    slider.onChanged(0);
    button.onPressed();
    expect(lectern.did, [
      'set choice 0',
      'set slider 0.3',
      'set slider null',
      'open page',
    ]);
  });

  test('the options and the display arrive with their changes', () {
    host.options({'a': '1'});
    host.options({'b': 'ü'});
    expect(mod.seen, ['options 1 null', 'options null ü']);
    host.display(const Display(canShowHdr: true, headroom: 2.5));
    expect(mod.display.headroom, 2.5);
    expect(lectern.did, ['range 2.5']);
  });

  test('the mod knows its folders and says what it does', () {
    expect((mod.folders.own, mod.folders.data), ('/own', '/data'));
    expect(mod.folders.cache, '/cache');
    expect(host.drawsLast, isTrue);
  });

  test('the wish for pipeline states comes with its changes', () {
    expect(host.pipelineStates, isNull);
    host.options({'look': 'a'});
    host.options({'look': 'a', 'a': '1'});
    final wish = host.pipelineStates!;
    expect((wish.file, wish.reflections), ('states.json', 2));
    expect(wish.off, {'a'});
    host.options({'look': 'b'});
    host.options({});
    expect(host.pipelineStates, isNull);
    expect(lectern.did, ['states', 'states', 'states']);
  });

  test('a page gives its values and takes its inputs', () {
    expect(host.page('one'), {
      'it': {'name': 'one', 'count': 0, 'on': true},
    });
    host
      ..pageInput('one', const PageInput('slider', 'slide', 0.5))
      ..pageInput('one', const PageInput('', PageInput.back));
    expect(mod.seen, ['one slider slide 0.5', 'one  back null']);
    expect(lectern.did, ['close']);
  });

  test('the last pass comes, draws and goes', () {
    int draw(int renderer) => host.drawFrame(
      renderer,
      displayValues: true,
      brightness: 1.5,
      seconds: 0.25,
    );
    expect(host.lastPass, isNull);
    expect(draw(1), 0);
    host.options({'draw': '1'});
    expect(host.lastPass!.program, 'a/b.frag');
    expect(host.lastPass!.look, {'x': '1'});
    expect(draw(3), 16);
    expect(Float32List.sublistView(host.frameValues, 0, 16), [3, 1, 1.5, 0.25]);
    expect(draw(9), 0);
    host.options({'draw': '1', 'a': '2'});
    host.options({});
    expect(host.lastPass, isNull);
    expect(lectern.did, ['pass', 'pass']);
    host.rendererClosed(3);
    expect(mod.seen.last, 'closed 3');
  });

  test('a call that throws carries out nothing and the next one works', () {
    host.options({'fail': '1'});
    expect(log.single, contains('the mod fails'));
    expect(lectern.did, isEmpty);
    host.options({'a': '1'});
    expect(mod.seen.last, 'options 1 null');
    expect(lectern.did, isEmpty);
    expect(host.isEnded, isFalse);
  });

  test('a mod that ended has no last pass and no rows', () {
    host.options({'draw': '1'});
    for (var i = 0; i < 3; i++) {
      host.options({'fail': '1', 'draw': '1'});
    }
    expect(host.isEnded, isTrue);
    expect(host.endReason, contains('3 calls in a row'));
    expect(host.lastPass, isNull);
    expect(lectern.did, ['pass', 'pass']);
    expect(host.settings('display'), isEmpty);
    expect(host.page('one'), isEmpty);
    host.options({});
    expect(lectern.ends.single, contains('3 calls in a row'));
  });

  test('a page may be larger than the first memory', () {
    final big = {for (var i = 0; i < 3000; i++) 'option $i': 'x' * 20};
    host.options(big);
    expect(mod.given['option 2999'], 'x' * 20);
  });
}
