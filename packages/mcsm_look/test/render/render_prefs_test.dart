import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

/// Prefs as a session holds them: the player's own values over inherited
/// ones (the project's).
class _Prefs implements GamePrefs {
  _Prefs(this.own, this.inherited);
  final Map<String, Object?> own, inherited;

  @override
  int get version => 0;

  @override
  Object? value(String key, {bool own = false}) =>
      own ? this.own[key] : this.own[key] ?? inherited[key];
}

void main() {
  test('reads the game\'s value forms', () {
    final p = RenderPrefs.fromKeys(
      (k) => switch (k) {
        'Render - HBAO Platform Preset' => {'mVal': 6},
        'Render - Bokeh Quality' => 2.0,
        'Render - DOF Quality' => '1',
        'Render - New DoF Blur Clamp Rescale' => false,
        _ => null,
      },
    );
    expect(p.hbaoPreset, 6);
    expect(p.bokehQuality, 2);
    expect(p.dofQuality, 1);
    expect(p.dofClampRescale, isFalse);
    expect(p.glowQuality, 0);
  });

  test('the run\'s choices over the player\'s over the defaults', () {
    final game = _Prefs(
      {'Render - Bokeh Quality': 0},
      {
        'Render - HBAO Platform Preset': {'mVal': 0},
        'Render - Bokeh Quality': {'mVal': 2},
        'Render - DOF Quality': {'mVal': 1},
        'Render - Level Intensity': 1.25,
      },
    );
    final none = const RenderPrefs().overGame(game);
    expect(none.bokehQuality, 0, reason: 'the player set it');
    // Inherited values are not the prefs file's: the static defaults hold.
    expect(none.hbaoPreset, 5);
    expect(none.levelIntensity, 1);
    expect(
      none.dofQuality,
      RenderPrefs.auto,
      reason: 'a size default holds until the player sets it',
    );
    expect(none.atHeight(2074).dofQuality, 2);
    expect(none.atHeight(720).dofQuality, 2);
    final run = RenderPrefs.fromPrefs({
      'Render - Bokeh Quality': '3',
      'Render - HBAO Platform Preset': '3',
    }).overGame(game);
    expect(run.bokehQuality, 3);
    expect(run.hbaoPreset, 3);
    expect(HbaoSettings.of(run), isNull);
  });

  test('the AO left to the size works at half of a high view', () {
    const none = RenderPrefs();
    expect(none.hbaoWork, RenderPrefs.auto);
    expect(none.atHeight(1440).hbaoWorkDivisor, 1);
    expect(none.atHeight(2025).hbaoWorkDivisor, 2);
    // The main pass finds its texel by the result's share of the view:
    // half at the exe's preset, a quarter over half-size work.
    expect(HbaoSettings.scaleOf(none.atHeight(1440)), 0.5);
    expect(HbaoSettings.scaleOf(none.atHeight(2025)), 0.25);
    final full = RenderPrefs.fromPrefs({'Render - HBAO Work Size': '1'});
    expect(full.atHeight(2025).hbaoWorkDivisor, 1);
    expect(HbaoSettings.scaleOf(full.atHeight(2025)), 0.5);
    // The same answer object while the prefs and the size hold.
    expect(identical(none.atHeight(2025), none.atHeight(2025)), isTrue);
  });

  test('the render scale is a share of the view, kept through the size '
      'defaults', () {
    const none = RenderPrefs();
    expect(none.renderScale, 100);
    expect(none.scaled(2025), 2025);
    final three = RenderPrefs.fromPrefs({'Render - Scale': '75'});
    expect(three.scaled(3600), 2700);
    expect(three.scaled(2025), 1519);
    expect(three.atHeight(1519).renderScale, 75);
    // Out of range: the nearest end; never under 16 texels.
    expect(RenderPrefs.fromPrefs({'Render - Scale': '5'}).scaled(1000), 250);
    expect(RenderPrefs.fromPrefs({'Render - Scale': '300'}).scaled(1000), 1000);
    expect(RenderPrefs.fromPrefs({'Render - Scale': '25'}).scaled(40), 16);
  });

  test('the shadow edges are smooth unless the run picks the exe\'s, kept '
      'through the size defaults', () {
    const none = RenderPrefs();
    expect(none.shadowEdges, RenderPrefs.shadowEdgesSmooth);
    expect(none.atHeight(2061).shadowEdges, RenderPrefs.shadowEdgesSmooth);
    final exe = RenderPrefs.fromPrefs({RenderPrefs.shadowEdgesKey: '1'});
    expect(exe.shadowEdges, RenderPrefs.shadowEdgesExe);
    expect(exe.atHeight(2061).shadowEdges, RenderPrefs.shadowEdgesExe);
  });
}
