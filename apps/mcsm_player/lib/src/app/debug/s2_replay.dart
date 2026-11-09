import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';

/// `--s2-replay=<dir> --slice=<slice>`: runs the S2 frame plan in
/// `<dir>/plan.json` (blobs in `<dir>/blob/`) on this GPU and writes every
/// target's first mip and layer as stored to `<dir>/ours/<target>.bin`, for
/// checking the S2 frame's GPU side pass by pass against the exe's targets
/// (the research tool replay_plan.py builds a plan from an oracle
/// capture).
Future<void> runS2Replay(
  String dir,
  String slice, {
  required void Function(String) log,
}) async {
  final index =
      S2ShaderIndex.load(slice) ?? (throw StateError('$slice has no shaders/'));
  final plan = planFromJson(
    jsonDecode(File('$dir/plan.json').readAsStringSync())
        as Map<String, Object?>,
    (name) => File('$dir/blob/$name').readAsBytesSync(),
  );
  final runner = S2FrameRunner(S2Assets(slice, index))..warn = log;
  final sw = Stopwatch()..start();
  final ok = await runner.run(plan);
  log(
    's2 replay: ${plan.passes.length} passes, GPU ${ok ? 'done' : 'FAILED'} '
    'in ${sw.elapsedMilliseconds} ms (record ${_ms(runner.lastRecordMs)}: '
    'pipelines ${_ms(runner.lastPipelineMs)}, '
    'loads ${_ms(runner.lastLoadMs)}; GPU ${_ms(runner.lastGpuMs)})',
  );
  final out = Directory('$dir/ours')..createSync(recursive: true);
  for (final name in plan.targets.keys) {
    final spec = plan.targets[name]!;
    if (spec.samples > 1) continue;
    for (var layer = 0; layer < spec.layers; layer++) {
      final Uint8List bytes;
      try {
        bytes = await runner.readTarget(name, layer: layer);
      } catch (e) {
        log('s2 replay: $name not read back: $e');
        break;
      }
      final suffix = spec.layers > 1 ? '.L$layer' : '';
      File('${out.path}/$name$suffix.bin').writeAsBytesSync(bytes);
    }
  }
  log('s2 replay: targets in ${out.path}');
}

String _ms(double ms) => '${ms.toStringAsFixed(0)} ms';
