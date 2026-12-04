import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_math/ucrt.dart' as ucrt;

import '../constant_block.dart';
import 'preshader.dart';
import 'uv_transform.dart';

/// One T3MaterialParameter of a compiled slot (formats/s2/materials.md
/// "T3MaterialCompiledData"): the property it reads ([name], 16 hex digits),
/// its property type (−1 a plain property; ≥ 0 one the renderer fills), value
/// type, flags and where it lands.
class MaterialParameter {
  const MaterialParameter(
    this.name,
    this.propertyType,
    this.valueType,
    this.flags,
    this.scalarOffset,
    this.preShaderScalarOffset,
  );
  final String name;
  final int propertyType, valueType, flags, scalarOffset, preShaderScalarOffset;

  /// BufferMaterialBase (0) when flag bit 1 is set, else BufferMaterialMain.
  int get buffer => flags & 2 != 0 ? 0 : 1;

  /// Flag bit 0: the value is a colour stored in gamma space.
  bool get gamma => flags & 1 != 0;

  /// Scalars it takes: 1, 2, 3, 4 and 4 for value types 0–4.
  int get width => valueType < 4 ? valueType + 1 : 4;
}

/// One T3MaterialTexture: the property naming it, its default file, the
/// sMaterialInput slot it binds and its texture types.
class MaterialTexture {
  const MaterialTexture(
    this.name,
    this.file,
    this.index,
    this.propertyType,
    this.types,
  );
  final String name;
  final String? file;
  final int index, propertyType;
  final List<int> types;
}

/// One T3MaterialTransform2D: a UV transform built from thirteen properties
/// named after [prefix] (formats/s2/materials.md "UV transforms").
class MaterialTransform {
  const MaterialTransform(
    this.prefix,
    this.flags,
    this.scalarOffset0,
    this.scalarOffset1,
    this.preShaderScalarOffset0,
    this.preShaderScalarOffset1,
  );
  final String prefix;
  final int flags, scalarOffset0, scalarOffset1;
  final int preShaderScalarOffset0, preShaderScalarOffset1;
  int get buffer => flags & 2 != 0 ? 0 : 1;
}

/// One T3MaterialPassData: pass type, the pass's blend mode and the material
/// CRC its programs are filed under (16 hex digits).
class MaterialPass {
  const MaterialPass(this.passType, this.blendMode, this.crc);
  final int passType, blendMode;
  final String crc;
}

/// One compiled slot of a material (T3MaterialCompiledData).
class MaterialSlot {
  MaterialSlot._(
    this.parameters,
    this.textures,
    this.transforms,
    this.preShaders,
    this.passes,
    this.preShaderCode,
    this.channels,
    this.shaderInputs,
    this.flags,
    this.bufferSizes,
    this.preShaderSize,
  );

  final List<MaterialParameter> parameters;
  final List<MaterialTexture> textures;
  final List<MaterialTransform> transforms;
  final List<PreShader> preShaders;
  final List<MaterialPass> passes;
  final Uint8List preShaderCode;

  /// mMaterialChannels and mShaderInputs (two words each).
  final List<int> channels, shaderInputs;
  final int flags;

  /// mParameterBufferScalarSize[0] (Base) and [1] (Main).
  final List<int> bufferSizes;
  final int preShaderSize;

  /// The parameter of renderer-filled property type [t], if any (the exe's
  /// per-type index table, built at load).
  MaterialParameter? ofType(int t) {
    for (final p in parameters) {
      if (p.propertyType == t) return p;
    }
    return null;
  }

  /// Whether the material may write the glow target: channel bit 9 or a
  /// glow-intensity parameter (property type 1). [formats/s2/shaders.md]
  bool get glows => channels[0] & 0x200 != 0 || ofType(1) != null;

  /// The pass of [passType] for a draw of blend mode [blendMode], if the
  /// slot has one: each pass type comes once per blend class the material
  /// compiled (mMaterialBlendModes), and the draw takes its class's or
  /// none. [ORACLE2 ep201 Treasure Room Intro, first choice: the dialog
  /// buttons' class-2 programs] [formats/s2/materials.md "Blend classes"]
  MaterialPass? pass(int passType, {int blendMode = 0}) {
    final cls = blendClass(blendMode);
    for (final p in passes) {
      if (p.passType == passType && p.blendMode == cls) return p;
    }
    return null;
  }

  /// Whether the slot compiled blend class [cls] (mMaterialBlendModes,
  /// which the passes' classes match in every Ep201 material).
  bool compiles(int cls) => passes.any((p) => p.blendMode == cls);
}

/// A material as a mesh or material prop ships it (T3MaterialData), from the
/// mirror's JSON (`materials/<mesh>.d3dmesh.json` entries' `material`).
class T3Material {
  T3Material._(
    this.name,
    this.runtime,
    this.flags,
    this.slots, {
    this.legacyBlend,
  });

  /// mMaterialName (16 hex digits).
  final String name;

  /// mRuntimeProperties: parameter or texture property → the agent key that
  /// overrides it (both 16 hex digits).
  final Map<String, String> runtime;
  final int flags;
  final Map<int, MaterialSlot> slots;

  /// mLegacyBlendModeRuntimeProperty (16 hex digits), null when unset: a
  /// legacy material's blend mode is the mesh agent's value of this key
  /// (the sky's stars set 5, additive), not `Material - Blend Mode`.
  /// [ORACLE2 ep201 recap, the stars drawn One + One]
  final String? legacyBlend;

  /// True where an agent's property overrides a key of a UV transform of
  /// slot 0, which moves that transform at run time.
  // alloc-cold: once per material.
  late final bool runtimeTransforms = () {
    for (final t in slots[0]?.transforms ?? const <MaterialTransform>[]) {
      for (final s in _uvSuffixes) {
        if (runtime.containsKey(symbolConcat(t.prefix, s))) return true;
      }
    }
    return false;
  }();

  /// A material from its record in a slice (materialRecord).
  static T3Material fromRecord(Map<String, Object?> r) => T3Material._(
    r['name'] as String,
    (r['runtime'] as Map).cast<String, String>(),
    r['flags'] as int,
    {
      for (final MapEntry(:key, :value)
          in (r['slots'] as Map).cast<String, Map>().entries)
        int.parse(key): _recordSlot(value.cast<String, Object?>()),
    },
    legacyBlend: r['legacyBlend'] as String?,
  );

  static MaterialSlot _recordSlot(Map<String, Object?> d) {
    List<Map> list(String k) => (d[k] as List).cast<Map>();
    final code = d['preShaderCode'] as String?;
    final rows = (d['rows'] as List).cast<int>();
    return MaterialSlot._(
      [
        for (final p in list('parameters'))
          MaterialParameter(
            p['key'] as String,
            p['property'] as int,
            p['value'] as int,
            p['flags'] as int,
            p['row'] as int,
            p['input'] as int,
          ),
      ],
      [
        for (final t in list('textures'))
          MaterialTexture(
            t['key'] as String,
            t['file'] as String?,
            t['input'] as int,
            t['property'] as int,
            (t['types'] as List).cast<int>(),
          ),
      ],
      [
        for (final t in list('transforms'))
          MaterialTransform(
            t['prefix'] as String,
            t['flags'] as int,
            (t['rows'] as List)[0] as int,
            (t['rows'] as List)[1] as int,
            (t['inputs'] as List)[0] as int,
            (t['inputs'] as List)[1] as int,
          ),
      ],
      [
        for (final p in list('preShaders'))
          PreShader(
            p['value'] as int,
            p['flags'] as int,
            p['at'] as int,
            p['row'] as int,
          ),
      ],
      [
        for (final p in list('passes'))
          MaterialPass(p['pass'] as int, p['blend'] as int, p['crc'] as String),
      ],
      code == null ? Uint8List(0) : base64Decode(code),
      (d['channels'] as List).cast<int>(),
      (d['shaderInputs'] as List).cast<int>(),
      d['flags'] as int,
      rows,
      d['inputs'] as int,
    );
  }

  static T3Material fromJson(Map<String, Object?> m) {
    String sym(Object? v) => symbolHex((v as Map)[r'$sym'] as String);
    final compiled = (m[r'$extra'] as Map)['compiled'] as List;
    final slots = <int, MaterialSlot>{};
    for (final c in compiled) {
      final (slot, data) = c is List
          ? (c[0] as int, c[1] as Map)
          : ((c as Map)['slot'] as int, c['data'] as Map);
      slots[slot] = _slot(data.cast<String, Object?>(), sym);
    }
    return T3Material._(
      sym(m['mMaterialName']),
      {
        for (final r in (m['mRuntimeProperties'] as List).cast<Map>())
          sym(r['mName']): sym(r['mRuntimeName']),
      },
      m['mFlags'] as int,
      slots,
      legacyBlend: switch (m['mLegacyBlendModeRuntimeProperty']) {
        final Map v when v[r'$sym'] != null => _nonZero(sym(v)),
        _ => null,
      },
    );
  }

  static String? _nonZero(String hex) => hex == '0000000000000000' ? null : hex;

  static MaterialSlot _slot(
    Map<String, Object?> d,
    String Function(Object?) sym,
  ) {
    List<Map> list(String k) => (d[k] as List).cast<Map>();
    final buf = (d['mPreShaderBuffer'] as Map)[r'$extra'] as Map?;
    final b64 = (buf?['data'] as Map?)?[r'$base64'] as String?;
    return MaterialSlot._(
      [
        for (final p in list('mParameters'))
          MaterialParameter(
            sym(p['mName']),
            p['mPropertyType'] as int,
            p['mValueType'] as int,
            p['mFlags'] as int,
            p['mScalarOffset'] as int,
            p['mPreShaderScalarOffset'] as int,
          ),
      ],
      [
        for (final t in list('mTextures'))
          MaterialTexture(
            sym(t['mName']),
            (t['mTextureName'] as Map)['name'] as String?,
            t['mTextureIndex'] as int,
            t['mPropertyType'] as int,
            (t['mTextureTypes'] as List).cast<int>(),
          ),
      ],
      [
        for (final t in list('mTransforms'))
          MaterialTransform(
            sym(t['mParameterPrefix']),
            t['mFlags'] as int,
            t['mScalarOffset0'] as int,
            t['mScalarOffset1'] as int,
            t['mPreShaderScalarOffset0'] as int,
            t['mPreShaderScalarOffset1'] as int,
          ),
      ],
      [
        for (final p in list('mPreShaders'))
          PreShader(
            p['mValueType'] as int,
            p['mFlags'] as int,
            p['mPreShaderOffset'] as int,
            p['mScalarParameterOffset'] as int,
          ),
      ],
      [
        for (final p in list('mPasses'))
          MaterialPass(
            p['mPassType'] as int,
            p['mBlendMode'] as int,
            symbolHex((p['mMaterialCrc'] as Map)[r'$u64'] as String),
          ),
      ],
      b64 == null ? Uint8List(0) : base64Decode(b64),
      (d['mMaterialChannels'] as List).cast<int>(),
      (d['mShaderInputs'] as List).cast<int>(),
      d['mFlags'] as int,
      [
        d['mParameterBufferScalarSize[0]'] as int,
        d['mParameterBufferScalarSize[1]'] as int,
      ],
      d['mPreShaderParameterBufferScalarSize'] as int,
    );
  }
}

/// A 64-bit symbol or CRC as 16 lowercase hex digits; older slices wrote
/// values above 2^63 as signed hex (`-23115c…`), which this reads too.
String symbolHex(String h) => _hex64[h] ?? (_hex64[h] = _symbolHex(h));

// The miss path apart: an inline closure capturing the key gave every
// call a context, hits included (perf).
String _symbolHex(String h) {
  final neg = h.startsWith('-');
  var v = BigInt.parse(neg ? h.substring(1) : h, radix: 16);
  if (neg) v = (BigInt.one << 64) - v;
  return v.toRadixString(16).padLeft(16, '0');
}

/// [symbolHex] and [symbolConcat] memoised: the frame asks the same
/// symbols every frame, and BigInt parsing cost more than the frame's draws.
final _hex64 = <String, String>{};
final _concat = <String, Map<String, String>>{};

/// A material's parameter buffers and textures for one draw.
class MaterialBuffers {
  MaterialBuffers(
    this.base,
    this.main,
    this.inputs,
    this.textures, {
    this.time = 0,
  });

  /// BufferMaterialBase and BufferMaterialMain, sized by the slot.
  final Float32List base, main;

  /// The pre-shader inputs (mPreShaderScalarOffset).
  final Float32List inputs;

  /// sMaterialInput index → the texture's file name (as the property or
  /// default names it; null: the property holds no texture).
  final Map<int, String?> textures;

  /// `Render Material Time` for this draw.
  final double time;

  /// What a shader binds: the rows, then from the next row the pre-shader
  /// inputs and the time, which generated shaders compute their values from.
  late final Uint8List baseBytes = _bound(base);
  late final Uint8List mainBytes = _bound(main);

  Uint8List _bound(Float32List rows) {
    final first = (rows.length + 3) & ~3;
    final out = Float32List(first + inputs.length + 1)
      ..setAll(0, rows)
      ..setAll(first, inputs);
    out[first + inputs.length] = time;
    return out.buffer.asUint8List();
  }
}

/// What the mesh agent gives a material at draw time.
class MaterialDrawInputs {
  const MaterialDrawInputs({this.time = 0, this.outlineColor});

  /// `Render Material Time` (the pre-shaders' time and sObjectMaterialTime).
  final double time;

  /// The mesh's `Toon Outline Color` when its `Override Toon Outline Color`
  /// is set; null: the material's own `Material - Outline Color`.
  final List<double>? outlineColor;
}

/// Fills one compiled slot's parameter buffers as Minecraft2.exe does
/// (formats/s2/materials.md "Parameter values"): each named parameter reads
/// its property, from the agent under the material's runtime name when it
/// has one and the agent holds it, else from the material's property set
/// and its parents; the value is scaled (property type 2 by log2 10), the
/// first three scalars of a gamma colour raised to 2.2, and written to its
/// buffer and its pre-shader input. UV transforms and the outline colour
/// follow, then the pre-shaders run over the inputs.
MaterialBuffers materialBuffers(
  T3Material material, {
  int slot = 0,
  required KeyValue materialKeys,
  KeyValue? agentKeys,
  MaterialDrawInputs draw = const MaterialDrawInputs(),
}) {
  final s = material.slots[slot]!;
  final buffers = [
    Float32List(s.bufferSizes[0]),
    Float32List(s.bufferSizes[1]),
  ];
  final inputs = Float32List(s.preShaderSize);
  Object? value(String key) {
    final rt = material.runtime[key];
    if (rt != null && agentKeys != null) {
      final v = agentKeys(rt);
      if (v != null) return v;
    }
    return materialKeys(key);
  }

  void put(int t, int buffer, int at, int pre, int n, List<double> v) {
    final f = _converted(t, n, v);
    if (at >= 0) buffers[buffer].setAll(at, f);
    if (pre >= 0) inputs.setAll(pre, f);
  }

  for (final p in s.parameters) {
    if (p.name == _zero ||
        (p.scalarOffset < 0 && p.preShaderScalarOffset < 0)) {
      continue;
    }
    final v = keyFloats(value(p.name), p.width);
    if (v == null) continue;
    put(
      p.propertyType == 2 ? 2 : (p.gamma ? -2 : -1),
      p.buffer,
      p.scalarOffset,
      p.preShaderScalarOffset,
      p.width,
      v,
    );
  }
  // Property type 3, the outline colour: the mesh's override, else the
  // material's own key. [formats/s2/materials.md]
  final outline = s.ofType(3);
  if (outline != null) {
    final v =
        draw.outlineColor ??
        keyFloats(value(_hexOf('Material - Outline Color')), outline.width);
    if (v != null) {
      put(
        outline.gamma ? -2 : -1,
        outline.buffer,
        outline.scalarOffset,
        outline.preShaderScalarOffset,
        outline.width,
        v,
      );
    }
  }
  final transforms = s.transforms;
  for (var ti = 0; ti < transforms.length; ti++) {
    final t = transforms[ti];
    // The parts read into scratch, the transform made again only when they
    // changed from the ones it was last made from (perf: thirteen key
    // strings, a dozen matrices and four lists per transform per material
    // made; most transforms never change).
    final parts = _uvParts;
    var any = false;
    for (var k = 0; k < 13; k++) {
      final v = value(symbolConcat(t.prefix, _uvSuffixes[k]));
      if (v is num) {
        parts[k] = v.toDouble();
        any = true;
      } else {
        parts[k] = 0;
      }
    }
    // The transform is built only once one of its keys has a value; until
    // then the slot keeps what it held. [formats/s2/materials.md]
    if (!any || (t.scalarOffset0 < 0 && t.scalarOffset1 < 0)) continue;
    final kept = _uvKept[t] ??= _UvKept();
    if (!kept.made || !_sameParts(kept.parts, parts)) {
      kept
        ..made = true
        ..parts.setAll(0, parts)
        ..out.setAll(0, uvTransform(parts));
    }
    final m = kept.out;
    final b = buffers[t.buffer];
    _put(b, t.scalarOffset0, m, 0, 4);
    _put(b, t.scalarOffset1, m, 4, 2);
    if (t.preShaderScalarOffset0 >= 0) {
      _put(inputs, t.preShaderScalarOffset0, m, 0, 4);
    }
    if (t.preShaderScalarOffset1 >= 0) {
      _put(inputs, t.preShaderScalarOffset1, m, 4, 2);
    }
  }
  runPreShaders(s.preShaderCode, s.preShaders, inputs, draw.time, buffers);
  final textures = <int, String?>{};
  for (final t in s.textures) {
    textures[t.index] = switch (value(t.name)) {
      {'file': final String f} => f,
      {r'$handle': _} => null,
      // A chore's keyframed handle reaches the agent as its file name: the
      // recap's cs_Enter_16 keys the sky's `obj_skydomeSunA - Texture` from
      // the sun to the moon at 24.24 s, and the exe draws the moon from then
      // on. [ORACLE2 ep201 new game, the recap's town fair at night]
      final String f when f.contains('.') => f,
      final String _ => null,
      _ => t.file,
    };
  }
  return MaterialBuffers(
    buffers[0],
    buffers[1],
    inputs,
    textures,
    time: draw.time,
  );
}

const _zero = '0000000000000000';

/// The conversion a parameter's value goes through on its way to the
/// buffers: [t] 2 scales by log2 10 (a specular power as an exponent), −2
/// raises the first three scalars to 2.2 (a gamma colour), −1 neither.
/// [formats/s2/materials.md]
Float32List _converted(int t, int n, List<double> v) {
  final f = Float32List(n);
  final scale = t == 2 ? _log2of10 : 1.0;
  for (var i = 0; i < n; i++) {
    f[i] = ucrt.r32(scale * (i < v.length ? v[i] : 0));
  }
  if (t == -2) {
    for (var i = 0; i < n && i < 3; i++) {
      f[i] = ucrt.powf(f[i], _gamma);
    }
  }
  return f;
}

/// [v] as the buffers take a parameter's value of [conversion], an entry of
/// `MCSM_material.conversions`: `power` scales it by log2 10, `gamma` raises
/// its first three scalars to 2.2 and null leaves it.
// alloc-cold: once per agent's value of a material's values made.
Float32List convertedParameter(String? conversion, List<double> v) =>
    _converted(
      switch (conversion) {
        'power' => 2,
        'gamma' => -2,
        _ => -1,
      },
      v.length,
      v,
    );

final _log2of10 = ucrt.f32FromBits(0x40549a78);
final _gamma = ucrt.f32FromBits(0x400ccccd);

/// A property value as [n] floats: a number, a bool (0 or 1) or a vector or
/// colour list; null when the value is none of these.
List<double>? keyFloats(Object? v, int n) => switch (v) {
  final num x => [x.toDouble()],
  final bool b => [b ? 1.0 : 0.0],
  final List l when l.every((e) => e is num) => [
    for (final e in l.take(n)) (e as num).toDouble(),
  ],
  _ => null,
};

String _hexOf(String name) => symbolConcat(_zero, name);

/// The symbol of [prefix] (16 hex digits) followed by [suffix]: Telltale
/// symbols are the CRC-64 of the lower-cased name, so a concatenation
/// carries the CRC on (the exe builds UV transform keys this way). An all-
/// zero prefix gives the symbol of [suffix] alone.
String symbolConcat(String prefix, String suffix) =>
    (_concat[prefix] ??= {})[suffix] ??= _symbolConcat(prefix, suffix);

String _symbolConcat(String prefix, String suffix) {
  var crc = BigInt.parse(prefix, radix: 16).toUnsigned(64).toSigned(64).toInt();
  for (final c in utf8.encode(suffix.toLowerCase())) {
    crc = _crcTable[((crc >>> 56) ^ c) & 0xff] ^ (crc << 8);
  }
  return BigInt.from(crc).toUnsigned(64).toRadixString(16).padLeft(16, '0');
}

final List<int> _crcTable = List<int>.generate(256, (i) {
  var crc = i << 56;
  for (var j = 0; j < 8; j++) {
    crc = (crc & 0x8000000000000000) != 0
        ? (crc << 1) ^ 0x42F0E1EBA9EA3693
        : crc << 1;
  }
  return crc;
}, growable: false);

/// The compiled blend class a material instance takes its passes of, for
/// its blend mode [mode]: 0 for the modes without alpha (default, normal,
/// add, multiply and inverse multiply: −1, 0, 5–7), 1 for the alpha-tested
/// ones (3, 4, 11–14), 2 for the alpha blends (1, 8, 9), 3 for the alpha
/// blends with an alpha test (2, 10). [formats/s2/materials.md "Blend classes"]
int blendClass(int mode) => switch (mode) {
  1 || 8 || 9 => 2,
  2 || 10 => 3,
  3 || 4 || 11 || 12 || 13 || 14 => 1,
  _ => 0,
};

/// The blend mode an instance forced to alpha draws in place of [mode]
/// (`Render Constant Alpha` below 1): normal to alpha, alpha test to alpha
/// with alpha test, inverse alpha test to its alpha form, add to alpha
/// add; others keep theirs. [formats/s2/materials.md "Blend classes"]
int alphaBlendMode(int mode) => switch (mode) {
  -1 || 0 => 1,
  3 => 2,
  4 => 10,
  5 => 8,
  _ => mode,
};

/// [uvTransformParts] as key suffixes, made once.
final _uvSuffixes = [for (final p in uvTransformParts) ' $p'];
final _uvParts = Float32List(13);

/// A transform as last made: its parts and six scalars.
final class _UvKept {
  bool made = false;
  final parts = Float32List(13), out = Float32List(6);
}

final _uvKept = Map<Object, _UvKept>.identity();

bool _sameParts(Float32List a, Float32List b) {
  for (var i = 0; i < 13; i++) {
    if (a[i] != b[i] || a[i].isNegative != b[i].isNegative) return false;
  }
  return true;
}

void _put(Float32List to, int at, Float32List from, int start, int n) {
  for (var i = 0; i < n; i++) {
    to[at + i] = from[start + i];
  }
}
