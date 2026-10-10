import 'dart:typed_data';

const _compSize = {5120: 1, 5121: 1, 5122: 2, 5123: 2, 5125: 4, 5126: 4};
const _typeSize = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16};

/// Structural checks we rely on (not a full Khronos validator).
List<String> validateGltf(Map<String, Object?> json, Uint8List bin) {
  final p = <String>[];
  final views = (json['bufferViews'] as List? ?? const []).cast<Map>();
  final accs = (json['accessors'] as List? ?? const []).cast<Map>();
  for (var i = 0; i < views.length; i++) {
    final v = views[i];
    final off = (v['byteOffset'] as int?) ?? 0, len = v['byteLength'] as int;
    if (off + len > bin.length) p.add('bufferView $i exceeds buffer');
  }
  for (var i = 0; i < accs.length; i++) {
    final a = accs[i];
    final v = views[a['bufferView'] as int];
    final need =
        (a['count'] as int) *
        _compSize[a['componentType']]! *
        _typeSize[a['type']]!;
    if (need > (v['byteLength'] as int)) {
      p.add('accessor $i exceeds bufferView ${a['bufferView']}');
    }
  }
  int count(int acc) => accs[acc]['count'] as int;
  List<int> ushorts(int acc) {
    final v = views[accs[acc]['bufferView'] as int];
    final off = (v['byteOffset'] as int?) ?? 0;
    final bd = ByteData.sublistView(bin, off);
    return [
      for (var k = 0; k < count(acc); k++) bd.getUint16(k * 2, Endian.little),
    ];
  }

  void noEmpty(Object? v, String path) {
    if (v is List) {
      if (v.isEmpty) p.add('$path: empty array (glTF forbids empty entities)');
      for (var i = 0; i < v.length; i++) {
        noEmpty(v[i], '$path/$i');
      }
    } else if (v is Map) {
      for (final e in v.entries) {
        if (e.key == 'extras') continue;
        noEmpty(e.value, '$path/${e.key}');
      }
    }
  }

  noEmpty(json, '');
  final skins = (json['skins'] as List? ?? const []).cast<Map>();
  for (final m in (json['meshes'] as List? ?? const []).cast<Map>()) {
    for (final prim in (m['primitives'] as List).cast<Map>()) {
      final attrs = (prim['attributes'] as Map).cast<String, int>();
      final vcount = count(attrs['POSITION']!);
      for (final e in attrs.entries) {
        if (count(e.value) != vcount) {
          p.add('${m['name']}: ${e.key} count ${count(e.value)} != $vcount');
        }
      }
      if (prim['indices'] != null) {
        for (final ix in ushorts(prim['indices'] as int)) {
          if (ix >= vcount) {
            p.add('${m['name']}: index $ix >= vertex count $vcount');
            break;
          }
        }
      }
      if (attrs['JOINTS_0'] != null && skins.isNotEmpty) {
        final nj = (skins.first['joints'] as List).length;
        for (final j in ushorts(attrs['JOINTS_0']!)) {
          if (j >= nj) {
            p.add('${m['name']}: joint $j >= skin joints $nj');
            break;
          }
        }
      }
    }
  }
  return p;
}
