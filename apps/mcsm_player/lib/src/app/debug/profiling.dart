import 'package:prismarine_debug/prismarine_debug.dart';

/// The acceptance stretches (spec "Budgets").
const profileWindows = [
  ('D1 0-60', 0.0, 60.0),
  ('free walk 170-260', 170.0, 260.0),
  ('montage 380-430', 380.0, 430.0),
  ('all', 0.0, 1e9),
];

/// Opens the recorder of `--profile` in [dir], summed over [profileWindows].
FrameProfiler openProfiler(String dir) =>
    FrameProfiler(dir, windows: profileWindows);

/// Closes [p], which [openProfiler] opened.
Future<void> closeProfiler(FrameProfiler p) => p.close();
