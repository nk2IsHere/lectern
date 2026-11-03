/// The float maths of Minecraft2.exe's static VS2015 UCRT (`sinf`, `acosf`,
/// `powf`, ... and `frexp`, `ldexp`), which S2's Lua calls through
/// `l_mathop`: each function is reimplemented from the exe's own code, in
/// the same operations and order, so its results are the exe's bits
/// (docs/formats/s2/lua.md, "The math library").
///
/// Single-precision steps round through [r32]; double steps are plain Dart
/// doubles. Where the exe picks a fused multiply-add path at start-up (CPUs
/// with FMA3 and AVX, every machine it ships for today), that path is the
/// one reproduced, with [fma] computing each fused operation exactly.
///
/// Arguments and results are doubles holding float32 values; a NaN argument
/// comes back quieted with its sign, as the CRT returns it, and domain
/// errors return the CRT's NaN (sign set, quiet bit only).
library;

import 'dart:math' as math;
import 'dart:typed_data';

part 'src/ucrt/bits.dart';
part 'src/ucrt/basic.dart';
part 'src/ucrt/atrig.dart';
part 'src/ucrt/atrig_table.dart';
part 'src/ucrt/hyper.dart';
part 'src/ucrt/hyper_table.dart';
part 'src/ucrt/trig.dart';
part 'src/ucrt/trig_table.dart';
part 'src/ucrt/exp_log.dart';
part 'src/ucrt/exp_log_table.dart';
part 'src/ucrt/pow.dart';
part 'src/ucrt/pow_table.dart';
part 'src/ucrt/fma.dart';
