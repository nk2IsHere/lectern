/// Plays an S2 debug start headless to a chore time, builds the frame's
/// light environment from the session (mcsm_look s2/light_env.dart) and
/// compares BufferLightEnv, BufferLightAmbient and BufferLightEnvData_High
/// member by member with an oracle capture of the same frame (the s2r
/// research dump: `<st>/frame.jsonl` and `<st>/blob/`).
///
/// Each draw's group, view and variant are read off its captured tile word
/// (picking them per draw is the draw's business); the render view's
/// frustum comes from the capture's BufferCamera, which the camera check
/// covers. Lights' shadow placement comes from the capture too, so the
/// records' packing is what is checked; the matrices are rebuilt.
///
/// ```
/// dart run tool/s2_light_check.dart <slice> --script=OrderHallTreasureRoom201
///     --chore=cs_Enter_1 --time=3.5333 --st=<oracle st dir>
///     --checksums=<mem_checksums.json> [--eid=2307,2415] [--names]
/// ```
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';

String? _opt(List<String> args, String name) {
  for (final a in args) {
    if (a.startsWith('--$name=')) return a.substring(name.length + 3);
  }
  return null;
}

Future<void> main(List<String> args) async {
  final pos = [
    for (final a in args)
      if (!a.startsWith('--')) a,
  ];
  final script = _opt(args, 'script');
  final st = _opt(args, 'st');
  final sums = _opt(args, 'checksums');
  if (pos.isEmpty || script == null || st == null || sums == null) {
    stdout.writeln(
      'usage: s2_light_check.dart <slice> --script=<S> --st=<dir> '
      '--checksums=<file> [--chore=] [--time=] [--eid=]',
    );
    return;
  }
  final index = S2ShaderIndex.load(pos.first)!;
  final checksums = (jsonDecode(File(sums).readAsStringSync()) as Map)
      .cast<String, int>();
  final eids = (_opt(args, 'eid') ?? '2307').split(',').map(int.parse).toSet();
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
  final scene = g.scenes.bottomScene!;
  final lights = <S2EnvLight>[];
  final envs = <S2Environment>[];
  final groups = <S2LightGroup>[];
  for (final a in scene.agents) {
    if (!a.alive) continue;
    final p = g.propsOf(a);
    Object? key(String k) => p.get(symbolOfLua(k))?.value;
    if (key('EnvLight - Type') != null) {
      final (wp, wq) = a.world;
      lights.add(
        S2EnvLight.fromKeys(
          a.name,
          key,
          position: [wp.x, wp.y, wp.z],
          rotation: [wq.x, wq.y, wq.z, wq.w],
          visible: !a.hidden,
        ),
      );
    }
    if (key('Env - Groups') != null) envs.add(S2Environment.fromKeys(key));
    if (key('EnvLightGroup - Groups') != null) {
      groups.add(S2LightGroup.fromKeys(key));
    }
  }
  final camera = rt.camera.current!;
  final cameraY = rt.world.worldOf(camera.agent).storage[13];
  stdout.writeln(
    'frame at chore time $at: ${lights.length} EnvLights, '
    '${envs.length} Environments, ${groups.length} EnvLightGroups, '
    'camera y $cameraY',
  );

  for (final line in File('$st/frame.jsonl').readAsLinesSync()) {
    final r = jsonDecode(line) as Map<String, Object?>;
    if (!eids.contains(r['eid'])) continue;
    final ps = (r['stages'] as Map)['Pixel'] as Map;
    final hash = (ps['shader'] as String).split('.').last;
    final shader = index.shaders['mem_${checksums[hash]}']!;
    Uint32List? blob(String name) {
      for (final b in shader.blocks) {
        if (b.name != name) continue;
        final h = (ps['cb'] as Map)['cb${b.slot}'] as String;
        return File('$st/blob/$h.bin').readAsBytesSync().buffer.asUint32List();
      }
      return null;
    }

    final cam = Float32List.view(blob('BufferCamera')!.buffer);
    final planes = s2FrustumPlanes(cam.sublist(0, 16));
    final frame = s2BuildLightFrame(
      lights: lights,
      environments: envs,
      lightGroups: groups,
      viewPlanes: [planes],
    );
    final exeEnv = blob('BufferLightEnv')!;
    final tile = (Float32List.view(exeEnv.buffer)[28] * 255).round();
    final variant = tile & 0x80 != 0 ? 1 : 2;
    final group = tile & 7, view = ((tile & 0x78) >> 3) - 1;
    stdout.writeln(
      '\n== eid ${r['eid']} (${shader.json['stage']} mem_${checksums[hash]}):'
      ' group $group, view $view, variant $variant',
    );
    stdout.writeln(
      'list: ${[for (final x in frame.records) x.light.name].join(', ')}',
    );
    final shadows = _shadowsFromCapture(
      blob('BufferLightEnvData_High'),
      frame,
      index.members[15]!,
    );
    final ours = {
      'BufferLightEnv': s2LightEnvBuffer(
        index.members[6]!,
        frame,
        group: group,
        view: view,
        variant: variant,
        cameraY: cameraY,
        keyShadow: S2KeyShadow.unfitted(),
      ),
      'BufferLightAmbient': s2LightAmbientBuffer(
        index.members[19]!,
        frame,
        group,
      ),
      if (blob('BufferLightEnvData_High') != null)
        'BufferLightEnvData_High': s2LightEnvDataHigh(
          index.members[15]!,
          frame,
          shadows: shadows,
        ),
    };
    for (final MapEntry(key: name, value: bytes) in ours.entries) {
      final param = index.shaders.values
          .expand((s) => s.blocks)
          .firstWhere((b) => b.name == name)
          .parameter;
      _compare(
        name,
        index.members[param]!,
        bytes.buffer.asUint32List(),
        blob(name)!,
        frame.records.length,
        name == 'BufferLightEnv' ? _unwritten(frame, group, view) : const {},
      );
    }
  }
}

/// Each listed light's shadow placement as the capture holds it (layer,
/// viewport, gobo) with matrices rebuilt from the light.
Map<String, S2LightShadow> _shadowsFromCapture(
  Uint32List? data,
  S2LightFrame frame,
  Map<String, S2Member> members,
) {
  if (data == null) return const {};
  final vp = members['sLightEnvShadowViewportData']!.offset;
  final out = <String, S2LightShadow>{};
  for (final rec in frame.records) {
    final w = data.sublist(vp + rec.slot * 4, vp + rec.slot * 4 + 4);
    if (w[2] & 0xff == 0xff && (w[2] >> 8) & 0xff == 0xff) continue;
    final l = rec.light;
    out[l.name] = S2LightShadow(
      layer: w[2] & 0xff,
      scale: (w[0] & 0xffff) / 65535,
      offsetX: (w[1] & 0xffff) / 65535,
      offsetY: (w[1] >> 16) / 65535,
      gobo: (w[2] >> 8) & 0xff == 0xff ? -1 : (w[2] >> 8) & 0xff,
      matrices: l.type == 1 ? s2SpotShadowMatrix(l) : s2PointShadowMatrices(l),
    );
  }
  return out;
}

/// The BufferLightEnv members the exe leaves holding earlier bytes for this
/// group's key light (s2LightEnvBuffer's notes); they are not compared.
Set<String> _unwritten(S2LightFrame frame, int group, int view) {
  final k = frame.keyOf[view][group];
  final key = k >= 0 && frame.keyLights[k].flags & 7 == 7
      ? frame.keyLights[k]
      : null;
  return {
    if (key == null) ...[
      'sLightEnvKeyShadowModulatedIntensity',
      'sLightEnvKeyShadowFadeScale',
      'sLightEnvKeyShadowFadeBias',
    ],
    if (key == null || key.shadowType == 0) ...[
      'sLightEnvKeyShadowMaxDistance',
      'sLightEnvKeyShadowViewports',
    ],
  };
}

/// Compares two buffers member by member; slots past the light count and
/// the scalars past the tile word's first (which the exe leaves) are not
/// compared, nor [unwritten] members.
void _compare(
  String name,
  Map<String, S2Member> members,
  Uint32List ours,
  Uint32List exe,
  int count,
  Set<String> unwritten,
) {
  var same = 0, total = 0;
  final lines = <String>[];
  final sorted = members.entries.toList()
    ..sort((a, b) => a.value.offset.compareTo(b.value.offset));
  for (final MapEntry(key: m, value: info) in sorted) {
    final width = switch (info.type) {
      3 || 12 => 1,
      4 => 2,
      5 => 3,
      _ => 4,
    };
    final rows = info.count == 0 ? 1 : info.count;
    // Per-light rows: only the listed slots carry this frame's data.
    final perLight = name == 'BufferLightEnvData_High';
    for (var e = 0; e < rows; e++) {
      if (perLight) {
        final slot = m == 'sLightEnvShadowMatrixData' ? e >> 1 : e;
        if (slot >= count) continue;
      }
      final at = info.offset + e * 4;
      final n = m == 'sLightGroupTileIndices'
          ? 1
          : (info.count == 0 ? width : 4);
      if (unwritten.contains(m)) continue;
      final a = ours.sublist(at, at + n), b = exe.sublist(at, at + n);
      final diff = <int>[];
      for (var k = 0; k < n; k++) {
        if (a[k] != b[k]) diff.add(k);
      }
      // A point light's direction row is not written by the exe.
      if (perLight && m == 'sLightEnvDirectionData' && a.every((x) => x == 0)) {
        continue;
      }
      total++;
      if (diff.isEmpty) {
        same++;
      } else {
        lines.add(
          '  $m[$e] ours ${_hex(a)} exe ${_hex(b)}  '
          '${_floats(a)} | ${_floats(b)}',
        );
      }
    }
  }
  stdout.writeln('$name: $same of $total member rows bit-exact');
  lines.forEach(stdout.writeln);
}

String _hex(List<int> v) =>
    v.map((x) => x.toRadixString(16).padLeft(8, '0')).join(' ');

String _floats(List<int> v) => Float32List.view(
  Uint32List.fromList(v).buffer,
).map((x) => x.toStringAsPrecision(7)).join(' ');
