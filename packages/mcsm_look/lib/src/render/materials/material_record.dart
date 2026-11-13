import 't3_material.dart';

/// A material as a slice stores it, under its glTF material's
/// `MCSM_telltale_material`: named values only, what the renderer reads of a
/// compiled T3MaterialData (formats/s2/materials.md "In a slice").
///
/// [entry] is one material of the typed mirror (`materialToJson`'s form):
/// `{resource?, resourceName?, key, material: {format, material}}`.
Map<String, Object?> materialRecord(Map<String, Object?> entry) {
  final m = ((entry['material'] as Map)['material'] as Map)
      .cast<String, Object?>();
  String sym(Object? v) => symbolHex((v as Map)[r'$sym'] as String);
  final compiled = ((m[r'$extra'] as Map)['compiled'] as List).cast<Map>();
  return {
    'resource': ?entry['resource'],
    'resourceName': ?entry['resourceName'],
    'key': entry['key'],
    'name': sym(m['mMaterialName']),
    'runtime': {
      for (final r in (m['mRuntimeProperties'] as List).cast<Map>())
        sym(r['mName']): sym(r['mRuntimeName']),
    },
    'flags': m['mFlags'],
    if (m['mLegacyBlendModeRuntimeProperty'] case final Map v
        when v[r'$sym'] != null && symbolHex(v[r'$sym'] as String) != _zero)
      'legacyBlend': symbolHex(v[r'$sym'] as String),
    'slots': {
      for (final c in compiled)
        '${c['slot']}': _slot((c['data'] as Map).cast<String, Object?>(), sym),
    },
  };
}

const _zero = '0000000000000000';

Map<String, Object?> _slot(
  Map<String, Object?> d,
  String Function(Object?) sym,
) {
  List<Map> list(String k) => (d[k] as List).cast<Map>();
  final buf = (d['mPreShaderBuffer'] as Map)[r'$extra'] as Map?;
  final code = (buf?['data'] as Map?)?[r'$base64'] as String?;
  return {
    'parameters': [
      for (final p in list('mParameters'))
        {
          'key': sym(p['mName']),
          'property': p['mPropertyType'],
          'value': p['mValueType'],
          'flags': p['mFlags'],
          'row': p['mScalarOffset'],
          'input': p['mPreShaderScalarOffset'],
        },
    ],
    'textures': [
      for (final t in list('mTextures'))
        {
          'key': sym(t['mName']),
          'file': (t['mTextureName'] as Map)['name'],
          'input': t['mTextureIndex'],
          'property': t['mPropertyType'],
          'types': t['mTextureTypes'],
        },
    ],
    'transforms': [
      for (final t in list('mTransforms'))
        {
          'prefix': sym(t['mParameterPrefix']),
          'flags': t['mFlags'],
          'rows': [t['mScalarOffset0'], t['mScalarOffset1']],
          'inputs': [
            t['mPreShaderScalarOffset0'],
            t['mPreShaderScalarOffset1'],
          ],
        },
    ],
    'preShaders': [
      for (final p in list('mPreShaders'))
        {
          'value': p['mValueType'],
          'flags': p['mFlags'],
          'at': p['mPreShaderOffset'],
          'row': p['mScalarParameterOffset'],
        },
    ],
    'preShaderCode': ?code,
    'passes': [
      for (final p in list('mPasses'))
        {
          'pass': p['mPassType'],
          'blend': p['mBlendMode'],
          'crc': symbolHex((p['mMaterialCrc'] as Map)[r'$u64'] as String),
        },
    ],
    'channels': d['mMaterialChannels'],
    'shaderInputs': d['mShaderInputs'],
    'flags': d['mFlags'],
    'rows': [
      d['mParameterBufferScalarSize[0]'],
      d['mParameterBufferScalarSize[1]'],
    ],
    'inputs': d['mPreShaderParameterBufferScalarSize'],
  };
}
