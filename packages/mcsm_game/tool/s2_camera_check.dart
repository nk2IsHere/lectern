/// Builds BufferCamera from a headless S2 session at a chore time and
/// compares it member by member with an oracle frame dump's (the s2r
/// research tools' rdc_state.py output).
///
/// ```
/// dart run tool/s2_camera_check.dart <slice> --script=OrderHallTreasureRoom201
///     --st=<dump dir> --eid=2307 [--time=3.5333]
/// ```
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';

String? _opt(List<String> a, String n) {
  for (final x in a) {
    if (x.startsWith('--$n=')) return x.substring(n.length + 3);
  }
  return null;
}

Future<void> main(List<String> args) async {
  final slice = args.firstWhere((a) => !a.startsWith('--'));
  final st = _opt(args, 'st')!;
  final eid = int.parse(_opt(args, 'eid') ?? '2307');
  final want = double.parse(_opt(args, 'time') ?? '3.5333');
  final index = S2ShaderIndex.load(slice)!;
  late final GameSession g;
  g = GameSession(
    slice,
    log: (_) {},
    time: () => fixedTimeSeed + g.clock.floor(),
  );
  g.bootDebugEntry(g.bootEpisodeSet, _opt(args, 'script')!, null);
  g.controls.focused = true;
  List<double>? prevView;
  late S2ConstantBlock block;
  for (var i = 0; i < 20000; i++) {
    g.tick();
    final view = g.runtime.camera.current;
    final agent = view == null ? null : g.scenes.findAgent(view.agent);
    if (view != null && agent != null) {
      final (p, q) = agent.world;
      final aspect = 16 / 9;
      final (b, v) = buildS2BufferCamera(
        index.members[0]!,
        S2CameraView(
          rotation: [q.x, q.y, q.z, q.w],
          position: [p.x, p.y, p.z],
          fovY: view.fovDegrees * math.pi / 240,
          near: view.near,
          far: view.far,
          aspect: aspect,
          width: 1280,
          height: 720,
          prevView: prevView,
        ),
      );
      block = b;
      prevView = v;
    }
    final at = [
      for (final c in g.runtime.engine.playing)
        if (c.data.name.contains('cs_Enter_1')) c.controller.time,
    ];
    if (at.isNotEmpty && at.first >= want - 1e-4) break;
  }
  Uint8List? exe;
  for (final line in File('$st/frame.jsonl').readAsLinesSync()) {
    final r = jsonDecode(line) as Map<String, Object?>;
    if (r['eid'] != eid) continue;
    final vs = (r['stages'] as Map)['Vertex'] as Map;
    exe = File('$st/blob/${(vs['cb'] as Map)['cb0']}.bin').readAsBytesSync();
  }
  final e = Float32List.view(exe!.buffer);
  final eb = Uint32List.view(exe.buffer);
  final o = block.scalars;
  final ob = Uint32List.view(o.buffer);
  final members = index.members[0]!.entries.toList()
    ..sort((a, b) => a.value.offset.compareTo(b.value.offset));
  for (var k = 0; k < members.length; k++) {
    final m = members[k];
    final end = k + 1 < members.length ? members[k + 1].value.offset : o.length;
    var exact = 0, maxRel = 0.0;
    for (var i = m.value.offset; i < end && i < o.length; i++) {
      if (eb[i] == ob[i]) {
        exact++;
      } else {
        final d = (e[i] - o[i]).abs() / math.max(e[i].abs(), 1e-6);
        maxRel = math.max(maxRel, d);
      }
    }
    final n = end - m.value.offset;
    stdout.writeln(
      '${m.key.padRight(28)} ${exact == n ? 'exact' : '$exact/$n exact, max rel ${maxRel.toStringAsExponential(2)}'}'
      '  ours ${o.sublist(m.value.offset, math.min(end, m.value.offset + 4)).map((x) => x.toStringAsPrecision(6)).join(' ')}'
      '  exe ${e.sublist(m.value.offset, math.min(end, m.value.offset + 4)).map((x) => x.toStringAsPrecision(6)).join(' ')}',
    );
  }
}
