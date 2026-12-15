import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';

import 'mesh_streams_test.dart' show glb;

/// An agent at [world] (Matrix4 storage) whose `root` joint's skinning
/// rows are [root] (null: no skeleton).
SceneAgent _agent(Float32List world, Float32List? root) => SceneAgent(
  name: 'Nell',
  keys: (_) => null,
  position: const [0, 0, 0],
  rotation: const [0, 0, 0, 1],
  world: world,
  bones: root == null ? null : (_) => root,
);

/// An agent at [world] whose bones' rows are read in place in [rows], its
/// root joint at [place]. A null place is an agent without a pose.
final class _TabledAgent extends SceneAgent implements SkinTable {
  _TabledAgent(Float32List world, this.rows, this.place)
    : super(
        name: 'Nell',
        keys: _noKeys,
        position: const [0, 0, 0],
        rotation: const [0, 0, 0, 1],
        world: world,
        bones: _noRows,
      );

  @override
  final Float32List rows;
  final int? place;

  @override
  SkinTable get skinTable => this;

  @override
  Int32List? posePalette(List<String> palette) =>
      place == null ? null : Int32List.fromList([place!]);
}

Object? _noKeys(String key) => null;
Float32List? _noRows(List<String> palette) => null;

void main() {
  // The agent stands at (−24.8, 2.04, 12.7); its root joint, posed seated
  // at Nell's stall, lies 0.69 m below its rest place (rest y 0.769, posed
  // 0.079). [ORACLE2 ep201 BeaconTown free walk, Nell's shop]
  final world = Float32List(16)
    ..[0] = 1
    ..[5] = 1
    ..[10] = 1
    ..[12] = -24.8
    ..[13] = 2.04
    ..[14] = 12.7
    ..[15] = 1;
  final seated = Float32List.fromList([
    1, 0, 0, 0, //
    0, 1, 0, -0.69, //
    0, 0, 1, 0,
  ]);

  test('a skinned agent is culled where its root joint is posed', () {
    final w = viewWorldOf(_agent(world, seated));
    // The rest-pose eyelids' centre (0, 1.82, 0.25) lands 0.69 m lower.
    final s = worldSphere((x: 0.0, y: 1.82, z: 0.25, r: 0.2), w);
    expect(s.x, closeTo(-24.8, 1e-5));
    expect(s.y, closeTo(2.04 + 1.82 - 0.69, 1e-5));
    expect(s.z, closeTo(12.95, 1e-5));
    expect(s.r, closeTo(0.2, 1e-6));
  });

  test("a camera's view tests the union of an agent's mesh boxes", () {
    // BeaconPerson10's render object's box is the union of its eleven
    // meshes' boxes. [ORACLE2 ep201 recap, cs_Enter_16 48.9 s]
    final dir = Directory.systemTemp.createTempSync('mesh_view_test');
    addTearDown(() => dir.deleteSync(recursive: true));
    Directory('${dir.path}/meshes').createSync();
    File(
      '${dir.path}/meshes/head.glb',
    ).writeAsBytesSync(glb(box: [-0.25, 1.51, -0.25, 0.25, 2.02, 0.25]));
    File(
      '${dir.path}/meshes/arm.glb',
    ).writeAsBytesSync(glb(box: [0.26, 1.25, -0.12, 1.01, 1.5, 0.13]));
    final assets = SliceAssets(dir.path);
    expect(assets.unionBox(['head', 'arm']), [
      -0.25,
      1.25,
      -0.25,
      1.01,
      2.02,
      0.25,
    ]);
    expect(assets.unionBox(['head', 'missing']), isNull);
  });

  test('a skin table gives the root joint its rows in place', () {
    final table = Float32List(48)..setRange(36, 48, seated);
    expect(
      viewWorldOf(_TabledAgent(world, table, 3)),
      viewWorldOf(_agent(world, seated)),
    );
    // An agent without a pose takes the identity's rows.
    final identity = Float32List(12)
      ..[0] = 1
      ..[5] = 1
      ..[10] = 1;
    expect(
      viewWorldOf(_TabledAgent(world, table, null)),
      viewWorldOf(_agent(world, identity)),
    );
  });

  test('an agent without a skeleton is culled at its world', () {
    expect(identical(viewWorldOf(_agent(world, null)), world), isTrue);
  });

  test('the main pass tests depth only with Render Depth Test', () {
    for (final translucent in [false, true]) {
      expect(
        meshDrawState(0, translucent: translucent, blendMode: 1).depthTest,
        isTrue,
      );
      expect(
        meshDrawState(
          0,
          translucent: translucent,
          blendMode: 1,
          depthTest: false,
        ).depthTest,
        isFalse,
      );
    }
  });
}
