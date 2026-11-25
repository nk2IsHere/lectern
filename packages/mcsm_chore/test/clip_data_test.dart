@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support/slice.dart';

void main() {
  final dir = Directory(sliceFile(slicePath, 'animations'));
  final skip = dir.existsSync() ? false : 'no slice at $slicePath';

  test("Jesse's HoldSword idle: 42 pose joints, no #root layer", () {
    final c = Clip.load(
      sliceFile(
        slicePath,
        'animations/skM1_jesse/skM1_idle_jesseHoldSword.glb',
      ),
    );
    expect(c.pose, hasLength(42));
    expect(c.additive, isEmpty);
    expect(c.length, closeTo(2.6667, 1e-3));
  }, skip: skip);

  test("Olivia's 367345665 mouth-shape track", () {
    final c = Clip.load(
      sliceFile(slicePath, 'animations/skM1_olivia/367345665.glb'),
    );
    final mouth = c.properties['adabdb16901a7989']!.values;
    expect(mouth.step(0), 'U');
    expect(mouth.step(0.2), 'Default');
  }, skip: skip);

  // The header is read from the bytes (JsonScan): against the document
  // decoded whole.
  test("every slice clip's nodes and bone tables are the document's", () {
    List<double> nums(Object? v, List<double> or) =>
        v == null ? or : [for (final x in v as List) (x as num).toDouble()];
    var clips = 0;
    for (final f in sliceListing(
      slicePath,
      'animations',
      recursive: true,
    ).whereType<File>()) {
      if (!f.path.endsWith('.glb')) continue;
      final glb = f.readAsBytesSync();
      final n = ByteData.sublistView(glb).getUint32(12, Endian.little);
      final json =
          jsonDecode(utf8.decode(glb.sublist(20, 20 + n)))
              as Map<String, Object?>;
      final nodes = (json['nodes'] as List? ?? const []).cast<Map>();
      final ex = (json['extras'] as Map?) ?? const {};
      final c = Clip.load(f.path);
      clips++;
      expect(c.joints, [for (final n in nodes) n['name']], reason: f.path);
      expect(c.rest, hasLength(nodes.length));
      for (final (i, node) in nodes.indexed) {
        final r = nums(node['rotation'], const [0, 0, 0, 1]);
        final t = nums(node['translation'], const [0, 0, 0]);
        final want = [
          ...Quaternion(r[0], r[1], r[2], r[3]).storage,
          ...Vector3(t[0], t[1], t[2]).storage,
        ];
        final got = [
          ...c.rest[i].rotation.storage,
          ...c.rest[i].translation.storage,
        ];
        expect(_bits(got), _bits(want), reason: '${f.path} node $i');
      }
      expect(
        _bits(c.boneScale),
        _bits([
          for (final x in ex['boneScale'] as List? ?? const [])
            (x as num).toDouble(),
        ]),
        reason: f.path,
      );
      expect(_bits([for (final q in c.boneRotationAdjust) ...q.storage]), [
        for (final q in ex['boneRotationAdjust'] as List? ?? const [])
          ..._bits(
            Quaternion(
              nums(q, const [0, 0, 0, 1])[0],
              nums(q, const [0, 0, 0, 1])[1],
              nums(q, const [0, 0, 0, 1])[2],
              nums(q, const [0, 0, 0, 1])[3],
            ).storage,
          ),
      ], reason: f.path);
      expect(_bits([for (final v in c.boneAnimScale) ...v.storage]), [
        for (final v in ex['boneAnimScale'] as List? ?? const [])
          ..._bits(
            Vector3(
              nums(v, const [1, 1, 1])[0],
              nums(v, const [1, 1, 1])[1],
              nums(v, const [1, 1, 1])[2],
            ).storage,
          ),
      ], reason: f.path);
      final side = File('${f.path.substring(0, f.path.length - 4)}.json');
      final sideLength = side.existsSync()
          ? ((jsonDecode(side.readAsStringSync()) as Map)['length'] as num?)
          : null;
      final length =
          (ex['length'] as num?)?.toDouble() ?? sideLength?.toDouble() ?? 0;
      expect(_bits([c.length]), _bits([length]), reason: f.path);
    }
    expect(clips, greaterThan(0));
  }, skip: skip);

  test('every slice clip loads and samples finite values', () {
    var clips = 0, tracks = 0;
    for (final f in sliceListing(
      slicePath,
      'animations',
      recursive: true,
    ).whereType<File>()) {
      if (!f.path.endsWith('.glb')) continue;
      final c = Clip.load(f.path);
      clips++;
      for (final additive in [false, true]) {
        for (final j in (additive ? c.additive : c.pose).keys) {
          final v = c.sample(j, c.length / 2, additive: additive)!;
          tracks++;
          expect(
            [
              ...v.rotation.storage,
              ...v.translation.storage,
            ].every((x) => x.isFinite),
            isTrue,
            reason: '${f.path} $j',
          );
        }
      }
      expect(c.boneScale.length, c.joints.length, reason: f.path);
    }
    // Includes the Procedural_LookAt axis clips, the clips of the chores
    // the game's Lua names, and the Lua prop-callback, style, remap,
    // crafting and credits clips.
    expect(clips, 3381);
    expect(tracks, greaterThan(10000));
  }, skip: skip);
}

/// The doubles' bits (a sign of zero and a NaN count).
List<int> _bits(List<double> v) {
  final d = ByteData(8);
  return [for (final x in v) (d..setFloat64(0, x)).getInt64(0)];
}
