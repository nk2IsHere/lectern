import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../buffers/camera_buffer.dart';
import '../buffers/shadow_buffers.dart';
import '../constant_block.dart';
import 'effect_passes.dart';

/// A moment blur's BufferShadow (ShadowView.momentBlur: the main camera's
/// view and far plane, the filter radius and the map's side), kept while
/// they hold: a light's or rig's blur binds it every frame and the camera
/// mostly holds still (perf: a block, a view list and a shadow view per
/// blur a frame).
final class KeptMomentShadow {
  final _at = Float64List(9);
  int _side = -1;
  Object? _index;
  Uint8List? _bytes;

  Uint8List of(BuildFrame f, double radius, int side) {
    final cam = f.view, at = _at;
    final r = cam.rotation, p = cam.position;
    if (_bytes case final had?
        when identical(_index, f.index) &&
            _side == side &&
            _same(at[0], r[0]) &&
            _same(at[1], r[1]) &&
            _same(at[2], r[2]) &&
            _same(at[3], r[3]) &&
            _same(at[4], p[0]) &&
            _same(at[5], p[1]) &&
            _same(at[6], p[2]) &&
            _same(at[7], cam.far) &&
            _same(at[8], radius)) {
      return had;
    }
    _index = f.index;
    _side = side;
    at
      ..[0] = r[0]
      ..[1] = r[1]
      ..[2] = r[2]
      ..[3] = r[3]
      ..[4] = p[0]
      ..[5] = p[1]
      ..[6] = p[2]
      ..[7] = cam.far
      ..[8] = radius;
    // Refilled in place: its users bind it through dispatchFrom, which
    // compares the bytes and copies what it keeps (perf: a block per blur
    // each frame the camera moved).
    final members = f.index.members[9]!;
    var block = _block;
    if (block == null || !identical(block.members, members)) {
      block = _block = ConstantBlock(members);
    }
    buildBufferShadowInto(
      block,
      ShadowView.momentBlur(
        cameraView: _viewInto(r, p),
        cameraFar: ucrt.r32(cam.far),
        filterRadius: radius,
        resolution: side,
      ),
    );
    f.context.slots?.markRewritten(block.bytes);
    return _bytes = block.bytes;
  }

  ConstantBlock? _block;
  final _view = Float64List(16);

  /// The camera's view matrix in the kept list (perf: a list per blur a
  /// frame).
  Float64List _viewInto(List<double> r, List<double> p) {
    viewMatrixInto(r, p, _view);
    return _view;
  }

  static bool _same(double a, double b) =>
      a == b && a.isNegative == b.isNegative;
}
