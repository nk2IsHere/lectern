import 'dart:convert';
import 'dart:typed_data';

import 'package:mcsm_look/src/render/materials/json_members.dart';
import 'package:test/test.dart';

Map<String, Object?> members(String text, Set<String> keys) {
  final b = Uint8List.fromList(utf8.encode(text));
  return decodeJsonMembers(b, 0, b.length, keys);
}

void main() {
  test('decodes the members asked for and skips the rest', () {
    const text =
        '{"materials": [{"name": "a \\"}]{[\\\\", "v": [1, {"x": null}]}],'
        ' "meshes": [{"name": "m streams", "k": -1.5e3}], "n": 7,'
        ' "accessors": [], "f": false, "s": "é}"}';
    final all = jsonDecode(text) as Map;
    final got = members(text, {'meshes', 'accessors', 's', 'n'});
    expect(got.keys, ['meshes', 'n', 'accessors', 's']);
    for (final k in got.keys) {
      expect(got[k], all[k]);
    }
  });

  test('an empty object has no members', () {
    expect(members(' { } ', {'a'}), isEmpty);
  });

  test('text that is not an object fails', () {
    expect(() => members('[1]', {'a'}), throwsFormatException);
    expect(() => members('{"a": [1, 2}', {'b'}), throwsFormatException);
    expect(() => members('{"a" 1}', {'a'}), throwsFormatException);
  });
}
