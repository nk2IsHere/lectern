import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../constant_block.dart';

double _f(double x) => ucrt.r32(x);

/// The parameters the exe's BufferSimple fill reads (formats/s2/frame.md
/// "BufferSimple"): a texture matrix, a colour, a clip plane, a copy
/// rectangle and index, and a primitive's side count, angle and parameter.
class SimpleParams {
  const SimpleParams({
    this.textureMatrix0 = const [1, 0, 0, 1],
    this.textureMatrix1 = const [0, 0],
    this.color = const [0, 0, 0, 1],
    this.clipPlane = const [0, 0, 0, 0],
    this.textSmoothness = 0,
    this.index = 0,
    this.copyOffset = const [0, 0],
    this.copySize = const [0, 0],
    this.primitiveSides = 0,
    this.primitiveAngle = 0,
    this.primitiveParam = 0,
  });

  /// One cascade's moment blurs (CS_EnvLightMakeEVSM_Blur* on the key
  /// light's atlas): the cascade's index and its cell's x offset in the
  /// atlas row of [resolution]-wide cells.
  factory SimpleParams.cascadeBlur(int cascade, int resolution) =>
      SimpleParams(index: cascade, copyOffset: [cascade * resolution, 0]);

  final List<double> textureMatrix0, textureMatrix1, color, clipPlane;
  final double textSmoothness, primitiveAngle, primitiveParam;
  final int index, primitiveSides;
  final List<int> copyOffset, copySize;
}

/// BufferSimple from [q] as the exe's fill writes it; [members] is
/// ShaderIndex.members[11].
ConstantBlock buildBufferSimple(
  SimpleParams q,
  Map<String, BufferMember> members,
) {
  final b = ConstantBlock(members)
    ..set('sSimpleColor', q.color)
    ..put('sTextSmoothness', _f(q.textSmoothness))
    ..set('sClipPlane', q.clipPlane)
    ..setUint('sIndex', [q.index])
    ..set('sTextureMatrix0', q.textureMatrix0)
    ..set('sTextureMatrix1', q.textureMatrix1)
    ..setUint('sCopyOffset', q.copyOffset)
    ..setUint('sCopySize', q.copySize);
  var angle = _f(_f(q.primitiveAngle) * 0.5);
  if (!(angle >= 0)) angle = 0;
  final limit = ucrt.f32FromBits(0x3fc90fd3);
  if (_f(angle - limit) >= 0) angle = limit;
  final pi = ucrt.f32FromBits(0x40490fdb);
  final c = ucrt.cosf(_f(pi / _f(q.primitiveSides.toDouble())));
  // With no sides the cosine of ∞ is UCRT's negative NaN, which the
  // reciprocal passes through.
  final secant = c.isNaN ? 0xffc00000 : ucrt.f32Bits(_f(1 / c));
  b.setBits('sPrimitiveParams', [secant]);
  b.scalars.setRange(
    members['sPrimitiveParams']!.offset + 1,
    members['sPrimitiveParams']!.offset + 4,
    [ucrt.sinf(angle), ucrt.cosf(angle), _f(q.primitiveParam)],
  );
  return b;
}

/// The BufferSimple the local lights' moment blurs bind: the renderer's
/// shared one, not written by their pass (its writer is not traced); the
/// treasure-room frame shows a black opaque colour and zeros elsewhere.
ConstantBlock sharedBufferSimple(Map<String, BufferMember> members) =>
    _shared[members] ??= ConstantBlock(members)
      ..set('sSimpleColor', const [0, 0, 0, 1]);

/// [sharedBufferSimple] per member table: never written once made (perf: a
/// block per blur a frame).
final _shared = Expando<ConstantBlock>('shared BufferSimple');
