import 'dart:io';
import 'dart:isolate';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

void main() {
  test('buffers.glsl lays out every member where the exe does', () {
    final glsl = File.fromUri(
      Isolate.resolvePackageUriSync(
        Uri.parse('package:mcsm_convert/effects/buffers.glsl'),
      )!,
    ).readAsStringSync();
    final ours = s2BufferMembers(glsl);
    var checked = 0;
    for (final m in s2Members) {
      // Two exe names end in a space, which no GLSL name can.
      final mine = ours[m.buffer]?[m.name.trim()];
      expect(mine, isNotNull, reason: '${m.buffer} ${m.name}');
      expect(
        (mine!.type, mine.count, mine.offset),
        (m.valueType, m.count, m.offset),
        reason: '${m.buffer} ${m.name}',
      );
      checked++;
    }
    expect(checked, s2Members.length);
  });
}
