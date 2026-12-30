@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:lectern_mod/look.dart' show LookShot;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show CameraView;
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';

/// The intro of the first episode, one scene whose camera a cutscene moves from
/// shot to shot, with a mood for the shot after its first cut.
void main() {
  final slice = convertedSlice('ep101_male', season: 's1');
  tearDown(FrameLooks.clear);

  test('a shot of the intro has its mood from its first frame on', () async {
    final dir = Directory.systemTemp.createTempSync('shots');
    addTearDown(() => dir.deleteSync(recursive: true));
    final edits = File('${dir.path}/edits.yml');
    FrameLooks.register(vibrantLook('../../mods/vibrant', data: dir.path));
    readLampsAtOnce = true;

    /// The sun of the frames between 8 and 11 seconds, and the starts of the
    /// shots.
    Future<(List<(double, double)>, List<ShotStart>)> run() async {
      final g = GameSession(
        slice,
        timeSeed: fixedTimeSeed,
        dt: 1 / 30,
        log: (_) {},
      )..controls.focused = true;
      g.bootEpisode(g.bootEpisodeSet);
      final source = RuntimeFrameSource(
        g.runtime,
        cameraView: () {
          final cam = g.scenes.scene('adv_theEnd.scene')?.camera;
          if (cam == null) return null;
          final clip = cameraClipPlanes(g, cam);
          return CameraView(
            cam.name,
            cameraFov(g, cam),
            near: clip.near,
            far: clip.far,
          );
        },
        step: 1 / 30,
      );
      final look = LookPasses(slice)
        ..prefs = RenderPrefs.fromPrefs({FrameLooks.key: vibrantId})
        ..shown = 'adv_theEnd.scene';
      final builder = FrameBuilder(look);
      final passes = look.look!.passes;
      final watch = ShotWatch();
      final seen = <(double, double)>[], starts = <ShotStart>[];
      while (g.runtime.time < 11) {
        g.tick(1 / 30);
        source.scene = 'adv_theEnd.scene';
        final c = source.camera;
        if (c == null) continue;
        final shot = LookShot()
          ..agent = c.agent
          ..position.setAll(0, c.position)
          ..rotation.setAll(0, c.rotation);
        if (watch.nextOf('adv_theEnd', shot)) starts.add(watch.start!);
        if (g.runtime.time < 8) continue;
        builder.build(source);
        seen.add((
          g.runtime.time,
          passes.surfaces!.bakedLightOf('adv_theEnd')!.shade,
        ));
      }
      return (seen, starts);
    }

    final (before, starts) = await run();
    expect({for (final (_, s) in before) s}, hasLength(1));
    final entry = starts.last.toMap();
    edits.writeAsStringSync(
      'scenes:\n  adv_theEnd/2: {camera: ${entry['camera']}, at: ${entry['at']}, '
      'toward: ${entry['toward']}, relight: {shade: 0.77}}\n',
    );
    final (after, _) = await run();
    expect(
      {
        for (final (t, s) in after)
          if (t < 9.1) s,
      },
      {before.first.$2},
    );
    expect(
      {
        for (final (t, s) in after)
          if (t > 9.2) s,
      },
      {0.77},
    );
  }, skip: SliceOverlays.playable(slice) ? null : 'no slice at $slice');
}
