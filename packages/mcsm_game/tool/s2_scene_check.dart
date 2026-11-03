/// Plays an S2 debug start headless to a chore time, builds the frame's
/// non-material constant buffers from the session (mcsm_look's S2 buffer
/// builders) and compares them member by member, bit for bit, with the
/// blobs of an oracle frame dump of the same frame (the s2r research tools).
///
/// ```
/// dart run tool/s2_scene_check.dart <slice> --script=OrderHallTreasureRoom201
///     --chore=cs_Enter_1 --time=3.5333 --blobs=<dump>/blob
///     --scene=<hash> --post=<hash>@1280x720 [--post=<hash>@640x360]
///     [--hbao=<file of the dump's BufferHBAO hashes in draw order>]
///     [--prefs=<prefs.json>] [--scene-time=<s>] [--dt=<s>]
/// ```
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';

List<String> _opts(List<String> args, String name) => [
  for (final a in args)
    if (a.startsWith('--$name=')) a.substring(name.length + 3),
];

String? _opt(List<String> args, String name) => _opts(args, name).firstOrNull;

Uint8List _blob(String dir, String hash) {
  final f = Directory(dir).listSync().whereType<File>().firstWhere(
    (f) => f.uri.pathSegments.last.startsWith(hash),
  );
  return f.readAsBytesSync();
}

/// The vec4 lanes the exe's fills leave unwritten (last frame's bytes).
const _staleLanes = {
  'sTonemapRGBToeCoeffs': 3,
  'sTonemapRGBShoulderCoeffs': 3,
  'sTonemapRGBCutoffs': 3,
  'sTonemapRGBFarCutoffs': 3,
  'sTonemapRGBFarToeCoeffs': 3,
  'sTonemapRGBFarShoulderCoeffs': 3,
};

/// Prints each member whose scalars differ from the dump's, and a count;
/// [skip] names members the fill does not write.
int _compare(
  String label,
  S2ConstantBlock ours,
  Uint8List exe,
  Set<String> skip,
) {
  final a = ours.bytes.buffer.asUint32List();
  final b = exe.buffer.asUint32List(exe.offsetInBytes, exe.length ~/ 4);
  final fa = ours.scalars;
  final fb = exe.buffer.asFloat32List(exe.offsetInBytes, exe.length ~/ 4);
  var bad = 0;
  final ms = ours.members.entries.toList()
    ..sort((x, y) => x.value.offset.compareTo(y.value.offset));
  for (final MapEntry(key: name, value: m) in ms) {
    final width = s2MemberWidth(m.type);
    final rows = m.count > 0 ? m.count : 1;
    final stride = m.type == 7 ? 16 : 4;
    final diffs = <String>[];
    for (var r = 0; r < rows; r++) {
      for (var i = 0; i < width; i++) {
        final k = m.offset + r * stride + i;
        if (k >= b.length || a[k] == b[k] || _staleLanes[name] == i) continue;
        diffs.add('[$r.$i] ours ${fa[k]} exe ${fb[k]}');
      }
    }
    final tag = skip.contains(name) ? ' (not ours)' : '';
    if (diffs.isEmpty) {
      stdout.writeln('  ok   $name');
    } else {
      if (tag.isEmpty) bad++;
      stdout.writeln('  DIFF $name$tag ${diffs.take(6).join(', ')}');
    }
  }
  stdout.writeln('$label: $bad members differ');
  return bad;
}

Future<void> main(List<String> args) async {
  final pos = [
    for (final a in args)
      if (!a.startsWith('--')) a,
  ];
  final script = _opt(args, 'script');
  final blobs = _opt(args, 'blobs');
  if (pos.isEmpty || script == null || blobs == null) {
    stdout.writeln(
      'usage: s2_scene_check.dart <slice> --script=<Script> --blobs=<dir> '
      '[--chore=<name part>] [--time=<s>] [--scene=<hash>] '
      '[--post=<hash>@<w>x<h>]… [--prefs=<file>] [--scene-time=<s>] '
      '[--dt=<s>]',
    );
    return;
  }
  final chore = _opt(args, 'chore') ?? 'cs_Enter_1';
  final want = double.parse(_opt(args, 'time') ?? '3.5333');
  late final GameSession g;
  g = GameSession(
    pos.first,
    log: (_) {},
    time: () => fixedTimeSeed + g.clock.floor(),
  );
  g.bootDebugEntry(g.bootEpisodeSet, script, null);
  g.controls.focused = true;
  double? at;
  for (var i = 0; i < 20000 && g.runtime.time < 300; i++) {
    g.tick();
    for (final c in g.runtime.engine.playing) {
      if (c.data.name.contains(chore) && c.controller.time >= want - 1e-4) {
        at = c.controller.time;
      }
    }
    if (at != null) break;
  }
  if (at == null) {
    stderr.writeln('$chore never reached $want s');
    exitCode = 1;
    return;
  }
  final rt = g.runtime;
  final view = rt.camera.current!;
  final sceneName = rt.slice.allAgents
      .firstWhere((a) => a.name.endsWith('.scene'))
      .name;
  final sceneView = rt.properties(sceneName);
  final camView = rt.properties(view.agent);
  Object? scene(String k) => sceneView[k];
  Object? camera(String k) => camView[k];
  final prefsFile = _opt(args, 'prefs');
  final prefs = prefsFile == null
      ? const S2RenderPrefs()
      : S2RenderPrefs.fromPrefs(
          ((jsonDecode(File(prefsFile).readAsStringSync()) as List).first
                  as Map)
              .cast<String, Object?>(),
        );
  final index = S2ShaderIndex.load(pos.first)!;
  stdout.writeln(
    'frame at ${rt.time}: $chore at $at, camera ${view.agent}, '
    'scene $sceneName',
  );
  var bad = 0;
  if (_opt(args, 'scene') case final hash?) {
    final time = double.tryParse(_opt(args, 'scene-time') ?? '') ?? rt.time;
    final block = buildS2BufferScene(
      S2SceneFrame(scene: scene, camera: camera, sceneTime: time, prefs: prefs),
      index.members[1]!,
    );
    bad += _compare('BufferScene', block, _blob(blobs, hash), {});
  }
  for (final spec in _opts(args, 'post')) {
    final [hash, size] = spec.split('@');
    final [w, h] = size.split('x').map(int.parse).toList();
    final block = buildS2BufferPost(
      S2PostFrame(
        scene: scene,
        camera: camera,
        near: view.near,
        far: view.far,
        fovDegrees: view.fovDegrees,
        width: w,
        height: h,
        frameDelta: double.tryParse(_opt(args, 'dt') ?? '') ?? 0.0333333,
        prefs: prefs,
      ),
      index.members[13]!,
    );
    bad += _compare('BufferPost ${w}x$h', block, _blob(blobs, hash), {
      'sDofStrength',
    });
  }
  if (_opt(args, 'hbao') case final list?) {
    final hashes = [
      for (final l in File(list).readAsLinesSync())
        if (l.trim().isNotEmpty) l.trim(),
    ];
    final passes = buildS2BufferHbao(
      S2HbaoFrame(
        scene: scene,
        camera: camera,
        near: view.near,
        far: view.far,
        prefs: prefs,
      ),
      index.members[25]!,
    );
    if (passes.length != hashes.length) {
      stdout.writeln(
        'BufferHBAO: ${passes.length} passes, the dump has ${hashes.length}',
      );
      bad++;
    }
    for (var i = 0; i < passes.length && i < hashes.length; i++) {
      final p = passes[i];
      bad += _compare(
        'BufferHBAO ${p.effect} ${p.index}',
        p.block,
        _blob(blobs, hashes[i]),
        {},
      );
    }
  }
  exitCode = bad == 0 ? 0 : 1;
}
