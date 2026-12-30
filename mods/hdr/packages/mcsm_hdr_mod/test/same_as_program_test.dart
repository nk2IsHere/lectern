// The mod's program (mods/hdr/program) gives the same rows, options, calls to
// the display and values of the last pass as the built-in mod.
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hdr_program/src/hdr.dart';
import 'package:lectern_mod/host.dart';
import 'package:mcsm_hdr_mod/mcsm_hdr_mod.dart';
import 'package:mcsm_look/mcsm_look.dart' show RenderPrefs;
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

const _channel = MethodChannel('mcsm/display');
const _tabs = ['display', 'graphics'];

/// The options that a run of the player could hold, with texts that are no
/// numbers and numbers past each end.
const _values = {
  hdrKey: [null, '1', '0', 'x'],
  hdrPeakKey: [null, '25', '60', '100', '7', '400', '1000', '12000', 'x'],
  paperWhiteKey: [null, '80', '203', '333', '500', '12', '900', ''],
  blackKey: [null, '-100', '-3', '0', '41', '100', '300', '1e1'],
  particlesKey: [null, '100', '175', '400', '800', '9', '4000', 'NaN'],
  'Player - Brightness': [null, '0.5', '0.8'],
};

/// Collects what either mod asks for.
class _Asked implements UiOptions, PlayerOrders {
  final sets = <String>[];
  final ranges = <String>[];
  final pages = <String>[];

  @override
  final prefs = <String, String>{};

  @override
  void setPref(String key, String? value) => sets.add('$key=$value');
  @override
  void setOption(String name, String? value) => sets.add('$name=$value');

  @override
  void open(String page) => pages.add(page);
  @override
  void openPage(String name) =>
      pages.add(name == 'setup' ? hdrSetupPage : name);

  @override
  void showRange(DisplayRange range) => ranges.add(
    '${range.hdr} ${range.headroom} ${range.paperWhite} ${range.peak}',
  );

  @override
  void back() {}
  @override
  void closePage() {}
  @override
  void lastPassChanged() {}
}

/// Both mods with the same display and options.
class _Pair {
  _Pair({required this.nits, this.capture}) {
    HdrDisplay.relative = !nits;
    FrameOutputs.offscreen = capture != null;
    builtIn = HdrDisplay(
      enabled: true,
      environment: {if (capture case final c? when c != '') _captureKey: c},
    );
    rows = HdrSettings(builtIn);
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
          if (call.method == 'range') return _facts;
          final a = call.arguments as Map;
          old.ranges.add(
            '${a['hdr']} ${a['headroom']} ${a['paperWhite']} ${a['peak']}',
          );
          return a['hdr'] == true ? 1 : 0;
        });
    program = PlayerHost.direct(Hdr.new, mine, log: (t) => fail(t));
    // Lectern gives the display before the options.
    program.display(_display(_facts));
  }

  static const _captureKey = 'MCSM_HDR_CAPTURE';

  final bool nits;

  /// The value of MCSM_HDR_CAPTURE in an offscreen run, or null for a run in
  /// the window.
  final String? capture;
  late final HdrDisplay builtIn;
  late final HdrSettings rows;
  late final PlayerHost program;
  final old = _Asked(), mine = _Asked();
  Map<String, Object?> _facts = {'supported': false};
  int _renderers = 0;

  Future<void> options(Map<String, String> options) async {
    builtIn.settings({...options});
    program.options(options);
    await pumpEventQueue();
  }

  Future<void> display(Map<String, Object?> facts) async {
    _facts = facts;
    await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .handlePlatformMessage(
          _channel.name,
          _channel.codec.encodeMethodCall(MethodCall('changed', facts)),
          (_) {},
        );
    program.display(_display(facts));
    await pumpEventQueue();
  }

  Display _display(Map<String, Object?> facts) {
    double d(String k, double v) => (facts[k] as num?)?.toDouble() ?? v;
    return Display(
      nits: nits,
      canShowHdr: facts['supported'] == true,
      headroom: d('potential', 1),
      headroomNow: d('current', 1),
      paperWhite: d('paperWhite', 203),
      peak: d('peak', 1000),
      offscreen: capture != null,
      capturePeak: double.tryParse(capture ?? ''),
    );
  }

  /// Compares all that the two give now.
  void check(String at) {
    expect(mine.ranges, capture == null ? old.ranges : anything, reason: at);
    final pass = program.lastPass;
    expect(pass != null, builtIn.active, reason: at);
    const prefs = {'Player - Brightness': '0.7'};
    expect({...prefs, ...?pass?.look}, builtIn.renderPrefs(prefs), reason: at);
    if (pass != null) expect(pass.peak, builtIn.peak, reason: at);
    for (final tab in _tabs) {
      final was = rows.rows(tab, old), now = program.settings(tab);
      expect(now.map(_text), was.map(_oldText), reason: '$at, $tab');
      for (var i = 0; i < was.length; i++) {
        for (final v in const [0.0, 0.31, 0.5, 1.0]) {
          _change(was[i], v);
          now[i].set(now[i] is ChoiceRow ? v.roundToDouble() : v);
        }
      }
    }
    expect(mine.sets, old.sets, reason: at);
    expect(mine.pages, old.pages, reason: at);
    for (final displayValues in [false, true]) {
      for (final brightness in const [1.0, 0.8123, 1.7]) {
        final renderer = _renderers++;
        final old = builtIn.active
            ? builtIn.open(displayValues: displayValues).next(brightness)
            : null;
        final size = program.drawFrame(
          renderer,
          displayValues: displayValues,
          brightness: brightness,
          seconds: 0,
        );
        expect(
          program.frameValues.sublist(0, size),
          old?.values ?? isEmpty,
          reason: at,
        );
        program.rendererClosed(renderer);
      }
    }
  }

  static String _oldText(UiSetting s) => switch (s) {
    UiSettingChoice() =>
      'choice ${s.id} ${s.label} ${s.description} ${s.values} ${s.index}',
    UiSettingSlider() =>
      'slider ${s.id} ${s.label} ${s.description} ${s.value} ${s.step} '
          '${s.text}',
    UiSettingButton() =>
      'button ${s.id} ${s.label} ${s.description} ${s.action}',
    _ => '$s',
  };

  static String _text(SettingRow r) => switch (r) {
    ChoiceRow() =>
      'choice ${r.id} ${r.label} ${r.description} ${r.values} ${r.index}',
    SliderRow() =>
      'slider ${r.id} ${r.label} ${r.description} ${r.value} ${r.step} '
          '${r.text}',
    ButtonRow() => 'button ${r.id} ${r.label} ${r.description} ${r.action}',
  };

  static void _change(UiSetting s, double v) => switch (s) {
    UiSettingChoice() => s.onChanged(v.round()),
    UiSettingSlider() => s.onChanged(v),
    UiSettingButton() => s.onPressed(),
    _ => fail('$s'),
  };

  void close() {
    program.leave();
    FrameOutputs.offscreen = false;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final platform = HdrDisplay.relative;
  tearDown(() => HdrDisplay.relative = platform);

  for (final nits in [false, true]) {
    for (final capture in [null, '', '4', '2.5', '0', 'x']) {
      final run = capture == null ? 'the window' : 'a capture at "$capture"';
      test('${nits ? 'nits' : 'headroom'} in $run', () async {
        final random = math.Random(nits ? 11 : 12);
        final pair = _Pair(nits: nits, capture: capture);
        T pick<T>(List<T> of) => of[random.nextInt(of.length)];
        var options = <String, String>{};
        var on = 0;
        await pair.options(options);
        pair.check('at the start');
        for (var i = 0; i < 250; i++) {
          final what = random.nextInt(3);
          if (what == 0) {
            await pair.display({
              'supported': random.nextInt(4) > 0,
              'potential': pick(const [1.0, 2.0, 4.7, 16.0]),
              'current': pick(const [1.0, 1.4, 2.0, 5.3]),
              'paperWhite': pick(const [80.0, 203.0, 480.0, 60.0]),
              'peak': pick(const [300.0, 1000.0, 1499.0, 11000.0]),
            });
          } else {
            options = {...options};
            final key = what == 1 ? hdrKey : pick(_values.keys.toList());
            final value = pick(_values[key]!);
            value == null ? options.remove(key) : options[key] = value;
            await pair.options(options);
          }
          if (pair.builtIn.active) on++;
          pair.check('step $i with $options');
        }
        if (capture == null) {
          expect(on, greaterThan(20), reason: 'HDR was on often enough');
          expect(pair.old.ranges, hasLength(greaterThan(20)));
        }
        pair.close();
      });
    }
  }

  test('the peak eases to a new value over half a second', () {
    final host = PlayerHost.direct(Hdr.new, _Asked());
    Display display(double now) =>
        Display(canShowHdr: true, headroom: 8, headroomNow: now);
    double peak(double seconds) {
      host.drawFrame(3, displayValues: false, brightness: 1, seconds: seconds);
      return host.frameValues.buffer.asFloat32List(
        host.frameValues.offsetInBytes,
      )[2];
    }

    host
      ..options({hdrKey: '1'})
      ..display(display(2));
    expect(peak(0), 2);
    host.display(display(6));
    expect(peak(0), 2);
    expect(peak(0.125), 3);
    expect(peak(0.25), 4.5);
    expect(peak(9), 6);
    host.leave();
  });

  test('the options keep their names', () {
    expect(RenderPrefs.extendedRangeKey, 'Render - Extended Range');
    expect(RenderPrefs.particleGainKey, 'Render - Particle Gain');
  });
}
