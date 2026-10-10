import 'dart:convert';
import 'dart:typed_data';

/// One animation channel for [glbBytes]: node, `translation`/`rotation`, key
/// times and flat values (3 or 4 per key).
typedef Channel = (
  int node,
  String path,
  List<double> times,
  List<double> values,
  String interp,
);

/// A minimal clip GLB in the converter's shape (SP2c): named joint nodes, one
/// animation per layer with `extras`, clip-level `extras`.
Uint8List glbBytes({
  required List<String> nodes,
  required List<(String name, Map<String, Object?> extras, List<Channel>)>
  animations,
  required Map<String, Object?> extras,
}) {
  final bin = BytesBuilder();
  final views = <Map<String, Object?>>[];
  final accessors = <Map<String, Object?>>[];
  int add(List<double> v, String type) {
    final off = bin.length;
    final b = Float32List.fromList(v).buffer.asUint8List();
    bin.add(b);
    views.add({'buffer': 0, 'byteOffset': off, 'byteLength': b.length});
    final width = {'SCALAR': 1, 'VEC3': 3, 'VEC4': 4}[type]!;
    accessors.add({
      'bufferView': views.length - 1,
      'componentType': 5126,
      'count': v.length ~/ width,
      'type': type,
    });
    return accessors.length - 1;
  }

  final anims = [
    for (final (name, ex, chans) in animations)
      () {
        final samplers = <Map<String, Object?>>[];
        final channels = <Map<String, Object?>>[];
        for (final (node, path, times, values, interp) in chans) {
          samplers.add({
            'input': add(times, 'SCALAR'),
            'output': add(values, path == 'rotation' ? 'VEC4' : 'VEC3'),
            'interpolation': interp,
          });
          channels.add({
            'sampler': samplers.length - 1,
            'target': {'node': node, 'path': path},
          });
        }
        return {
          'name': name,
          'channels': channels,
          'samplers': samplers,
          'extras': ex,
        };
      }(),
  ];
  while (bin.length % 4 != 0) {
    bin.addByte(0);
  }
  final json = {
    'asset': {'version': '2.0'},
    'buffers': [
      {'byteLength': bin.length},
    ],
    'bufferViews': views,
    'accessors': accessors,
    'nodes': [
      for (final n in nodes)
        {
          'name': n,
          'translation': [0.0, 0.0, 0.0],
          'rotation': [0.0, 0.0, 0.0, 1.0],
        },
    ],
    'animations': ?(anims.isEmpty ? null : anims),
    'extras': extras,
  };
  var j = utf8.encode(jsonEncode(json));
  final pad = (4 - j.length % 4) % 4;
  j = Uint8List.fromList([...j, ...List.filled(pad, 0x20)]);
  final body = bin.toBytes();
  final out = BytesBuilder()
    ..add(_u32s([0x46546C67, 2, 12 + 8 + j.length + 8 + body.length]))
    ..add(_u32s([j.length, 0x4E4F534A]))
    ..add(j)
    ..add(_u32s([body.length, 0x004E4942]))
    ..add(body);
  return out.toBytes();
}

Uint8List _u32s(List<int> v) => Uint32List.fromList(v).buffer.asUint8List();
