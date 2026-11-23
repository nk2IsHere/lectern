// Value mixers as the exe blends chore values: entries by priority and
// weight, additive layers, joints, poses and Location Info.
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:prismarine_kept/prismarine_kept.dart';
import 'package:prismarine_math/libm.dart' as libm;
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:vector_math/vector_math.dart';

import '../slice/slice_index.dart' show SkeletonData, skeletonRestOrigin;

part 'joint_mix.dart';
part 'joint_ops.dart';
part 'location_mix.dart';
part 'mix_ops.dart';
part 'mix_parts.dart';
part 'mixer_snap.dart';
part 'pose_mix.dart';
