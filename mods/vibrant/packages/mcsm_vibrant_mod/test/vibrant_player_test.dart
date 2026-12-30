import 'package:lectern_mod/host.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';

/// The settings of a player on a screen of [lines].
class _Settings implements PlayerOrders {
  _Settings({int lines = 1080, bool mac = false}) {
    _host = PlayerHost.direct(
      () => VibrantPlayer(startsLow: mac),
      this,
      folders: const ModFolders(own: '../..', data: 'none', cache: 'none'),
      log: fail,
    )..display(Display(lines: lines));
  }
  late final PlayerHost _host;
  final prefs = <String, String>{};

  List<SettingRow> rows([String tab = 'graphics']) => _host.settings(tab);
  SettingRow row(String id) => rows().firstWhere((r) => r.id == id);
  ChoiceRow choice(String id) => row(id) as ChoiceRow;

  @override
  void setOption(String name, String? value) {
    value == null ? prefs.remove(name) : prefs[name] = value;
    _host.options(prefs);
  }

  @override
  dynamic noSuchMethod(Invocation i) => null;
}

void main() {
  test('the look is off by default and its options show while it is on', () {
    final settings = _Settings();
    expect(settings.rows('display'), isEmpty);
    final look = settings.rows().single as ChoiceRow;
    expect(look.index, 0);

    look.onChanged(1);
    expect(settings.prefs, {lookKey: vibrantId});
    final ids = [for (final r in settings.rows()) r.id];
    expect(ids.first, look.id);
    expect(ids, contains('vibrantBloom'));
    expect(ids.toSet(), hasLength(ids.length));

    settings.choice(look.id).onChanged(0);
    expect(settings.prefs, isEmpty);
  });

  test('an option at its default leaves no pref', () {
    final settings = _Settings()..setOption(lookKey, vibrantId);
    final on = {lookKey: vibrantId};
    for (final row in settings.rows().skip(1)) {
      switch (row) {
        case ChoiceRow(:final index, :final values, :final onChanged):
          expect(index, row.defaultIndex, reason: row.id);
          for (var i = 0; i < values.length; i++) {
            onChanged(i);
            expect(settings.choice(row.id).index, i, reason: row.id);
            expect(settings.prefs, i == index ? on : isNot(on), reason: row.id);
          }
          onChanged(index);
        case SliderRow(:final value, :final onChanged):
          expect(value, row.defaultValue, reason: row.id);
          onChanged(0.25);
          expect((settings.row(row.id) as SliderRow).value, 0.25);
          expect(settings.prefs, isNot(on), reason: row.id);
          onChanged(value);
        case _:
          fail('${row.id} is of a kind that this test does not know');
      }
      expect(settings.prefs, on, reason: row.id);
    }
  });

  test('a preset sets its options and a change of one makes it custom', () {
    final s = _Settings(lines: 2160)..setOption(lookKey, vibrantId);
    ChoiceRow preset() => s.choice('vibrantPreset');
    expect(preset().values, ['Low', 'Medium', 'High', 'Ultra']);
    preset().onChanged(VibrantPreset.ultra.index);
    expect(s.prefs[vibrantBounceKey], 'high');
    preset().onChanged(VibrantPreset.low.index);
    expect(s.prefs[renderScaleKey], '50');
    expect(s.choice('vibrantContact').index, 0);
    expect(s.choice('vibrantBounce').index, 0);

    s.choice('vibrantContact').onChanged(1);
    final custom = preset();
    expect(custom.values[custom.index], 'Custom');
    custom.onChanged(custom.index);
    expect(s.prefs[renderScaleKey], '50');
    preset().onChanged(VibrantPreset.high.index);
    expect(s.prefs, {lookKey: vibrantId, renderScaleKey: '85'});
  });

  test('a Mac starts with Low, unless the player has chosen before', () {
    Map<String, String> turnOn({bool mac = false, String? bounce}) {
      final s = _Settings(lines: 1964, mac: mac);
      if (bounce != null) s.setOption(vibrantBounceKey, bounce);
      (s.rows().single as ChoiceRow).onChanged(1);
      return s.prefs;
    }

    final mac = turnOn(mac: true);
    expect(VibrantPreset.of(mac, 1964), VibrantPreset.low);
    expect(turnOn(), {lookKey: vibrantId});
    expect(turnOn(mac: true, bounce: 'high'), {
      lookKey: vibrantId,
      vibrantBounceKey: 'high',
    });
  });

  test('the row shows how far the preparing is', () {
    final s = _Settings();
    expect(s.rows().single.description, contains('Off by default'));
    final now = s._host.settings('graphics', preparing: (done: 3, all: 4));
    expect(now.single.description, contains('Preparing 75 %'));
  });

  test('the look asks for the states of its options', () {
    final s = _Settings();
    expect(s._host.pipelineStates, isNull);
    s.setOption(lookKey, vibrantId);
    final wish = s._host.pipelineStates!;
    expect((wish.file, wish.reflections), ('look/states.json', 1));
    expect(wish.off, isEmpty);
    s
      ..setOption(vibrantReflectionsKey, 'off')
      ..setOption(vibrantShaftsKey, 'high')
      ..setOption(noVolumesKey, '1');
    final now = s._host.pipelineStates!;
    expect(now.reflections, 0);
    expect(now.off, {vibrantReflectionsKey, vibrantShaftsKey});
    s.setOption(lookKey, null);
    expect(s._host.pipelineStates, isNull);
  });

  test('a preset has about the same lines on every screen', () {
    int linesOf(VibrantPreset p, int screen) =>
        screen * int.parse(p.valueOf(renderScaleKey, screen) ?? '100') ~/ 100;
    for (final screen in [1964, 2160, 2880]) {
      expect(linesOf(VibrantPreset.low, screen), closeTo(1080, 400));
      expect(linesOf(VibrantPreset.medium, screen), closeTo(1440, 100));
      expect(linesOf(VibrantPreset.high, screen), closeTo(1800, 180));
      expect(linesOf(VibrantPreset.ultra, screen), screen);
    }
    for (final p in VibrantPreset.values) {
      expect(p.valueOf(renderScaleKey, 1080), isNull);
    }
  });

  test('the options write the values that the look reads', () {
    final s = _Settings()..setOption(lookKey, vibrantId);
    (s.row('vibrantBloom') as SliderRow).onChanged(0.25);
    s.choice('vibrantShafts').onChanged(2);
    s.choice('vibrantBlocks').onChanged(0);
    s.choice('vibrantAdaptation').onChanged(0);
    expect(s.prefs, {
      lookKey: vibrantId,
      vibrantBloomKey: '50',
      vibrantShaftsKey: 'high',
      vibrantBlocksKey: 'off',
      vibrantAdaptationKey: '0',
    });
  });
}
