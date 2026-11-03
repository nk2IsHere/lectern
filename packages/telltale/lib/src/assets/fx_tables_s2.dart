import 'fx_effects_s2.g.dart';
import 'fx_params_s2.g.dart';

export 'fx_effects_s2.g.dart';
export 'fx_params_s2.g.dart';

/// An effect of Minecraft2.exe's effect table [ORACLE2 tables dump]
/// (formats/s2/shaders.md "Effects").
class FxEffect {
  const FxEffect(this.id, this.name, this.file, this.defines, this.kind);
  final int id;
  final String? name;
  final String? file;
  final String? defines;

  /// 0 scene (material) passes, 1 particles, 2 shadow application,
  /// 3 full-screen post, 4 simple, 5 compute.
  final int kind;

  bool get isCompute => kind == 5;
}

/// A feature bit: its define and short name (`_SKN`, `_LGT`, …).
class FxFeature {
  const FxFeature(this.bit, this.define, this.short);
  final int bit;
  final String? define;
  final String? short;
}

/// The class of an effect parameter.
enum FxParameterClass { constantBuffer, texture, structuredBuffer }

/// An effect parameter: ids 0–28 constant buffers, 29–43 structured buffers,
/// 44–123 textures (formats/s2/shaders.md "Parameters").
class FxParameter {
  const FxParameter(this.id, this.name, this._class, this.size);
  final int id;
  final String name;
  final int _class;

  /// Size in 32-bit scalars; 0 for buffers whose size the material sets.
  final int size;

  FxParameterClass get parameterClass => switch (_class) {
    0 => FxParameterClass.constantBuffer,
    1 => FxParameterClass.texture,
    _ => FxParameterClass.structuredBuffer,
  };
}

/// A constant-buffer member at a scalar offset in its buffer.
class FxMember {
  const FxMember(
    this.name,
    this.buffer,
    this.valueType,
    this.count,
    this.offset,
  );
  final String name;
  final int buffer;

  /// The exe's value-type code, kept as stored.
  final int valueType;

  /// Array element count; 0 for a single value.
  final int count;
  final int offset;
}

/// The ids of S2's compute effects (kind 5), whose program passes name one
/// shader (formats/s2/shaders.md "The packs").
final Set<int> s2ComputeEffects = {
  for (final e in s2Effects)
    if (e.isCompute) e.id,
};

/// The material CRC of engine-effect programs in the packs: 0, where the
/// exe's lookup files them under 0x01ca05dd487b6523 [LOCAL fxpack_s2.py]
/// (formats/s2/shaders.md "How a material picks its programs").
const s2EngineProgramCrc = 0;

/// Parameter [id]'s entry.
FxParameter s2Parameter(int id) => s2Parameters[id];

/// The members of constant buffer [buffer], by offset.
List<FxMember> s2MembersOf(int buffer) => [
  for (final m in s2Members)
    if (m.buffer == buffer) m,
]..sort((a, b) => a.offset.compareTo(b.offset));

/// The names of the features set in [staticFeatures] (bits 0–51) and
/// [dynamicFeatures] (bits 0–30 for features 52–82).
List<String> s2FeatureNames(int staticFeatures, int dynamicFeatures) => [
  for (var b = 0; b < 52; b++)
    if (staticFeatures >> b & 1 != 0) s2Features[b].define ?? 'F$b',
  for (var b = 0; b < 31; b++)
    if (dynamicFeatures >> b & 1 != 0)
      s2Features[52 + b].define ?? 'F${52 + b}',
];
