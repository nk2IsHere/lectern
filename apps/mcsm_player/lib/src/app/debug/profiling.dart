// ignore: implementation_imports
import 'package:flutter_scene/src/render/pipeline_stalls.dart';
import 'package:prismarine_debug/prismarine_debug.dart';

/// The acceptance stretches (spec "Budgets").
const profileWindows = [
  ('D1 0-60', 0.0, 60.0),
  ('free walk 170-260', 170.0, 260.0),
  ('montage 380-430', 380.0, 430.0),
  ('all', 0.0, 1e9),
];

/// Opens `--profile`'s recorder in [dir], summed over [profileWindows].
/// First-use pipeline compiles (flutter_scene P5) go to it: `load.pipe.build`
/// (shaders registered) and `load.pipe.draw` (a first draw with a new pass
/// state), each also logged with where the pipeline was built.
FrameProfiler openProfiler(String dir) {
  final p = FrameProfiler(dir, windows: profileWindows);
  PipelineStalls.track = true;
  PipelineStalls.onStall = p.stall;
  return p;
}

/// Closes [p], which [openProfiler] opened.
Future<void> closeProfiler(FrameProfiler p) {
  PipelineStalls.onStall = null;
  return p.close();
}
