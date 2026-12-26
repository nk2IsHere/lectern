import 'dart:typed_data';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:test/test.dart';
import 'package:vector_math/vector_math.dart';

import 'support/slice.dart';

List<Vector3> box(Vector3 mn, Vector3 mx) => [
  for (var i = 0; i < 8; i++)
    Vector3(
      i & 1 == 0 ? mn.x : mx.x,
      i & 2 == 0 ? mn.y : mx.y,
      i & 4 == 0 ? mn.z : mx.z,
    ),
];

void main() {
  boundsTests();
  test('the per-caster fit (S2 §1a): pad by half a texel, snap to texels of '
      'N = 1022, ortho over the light-view box, depth along the travel '
      'direction; bias in world units', () {
    final f = fitCaster(
      box(Vector3(0, 0, 0), Vector3(1, 1, 1)),
      Vector3(0.3, -1, 0.2).normalized(),
      0.15,
    );
    for (var a = 0; a < 3; a++) {
      final t = f.texel[a]; // from the padded range, before snapping
      for (final v in [f.min[a], f.max[a]]) {
        expect(
          (v / t - (v / t).roundToDouble()).abs(),
          // float32 storage, as the exe's: within a thousandth of a texel.
          lessThan(1e-3),
          reason: 'snapped, axis $a',
        );
      }
    }
    expect(f.far - f.near, greaterThan(1));
    expect(f.biasDepth, closeTo(0.15 / (f.far - f.near), 1e-12));
    // The top centre is nearer the light than the bottom centre.
    final top = f.viewProj.transformed3(Vector3(0.5, 1, 0.5));
    final bottom = f.viewProj.transformed3(Vector3(0.5, 0, 0.5));
    expect(top.z, lessThan(bottom.z));
    // Snapping the padded max down can cut up to about half a texel off the
    // box (as the exe's floor does): every corner within a texel of it.
    for (final c in box(Vector3(0, 0, 0), Vector3(1, 1, 1))) {
      final p = f.viewProj.transformed3(c);
      expect(p.x.abs(), lessThanOrEqualTo(1 + 2 / 1022));
      expect(p.y.abs(), lessThanOrEqualTo(1 + 2 / 1022));
      expect(p.z, inInclusiveRange(-1 / 1022, 1 + 1 / 1022));
    }
    expect(
      f.viewProj.transformed3(Vector3(5, 0.5, 0.5)).x.abs(),
      greaterThan(1),
    );
  });

  test('the shadow of a map reaches what stands behind the caster', () {
    final f = fitCaster(
      box(Vector3(0, 4, 0), Vector3(1, 6, 1)),
      Vector3(1, -1, 0).normalized(),
      0,
    );
    List<Vector3> at(double x, double y, double z) =>
        box(Vector3(x, y, z), Vector3(x + 1, y + 2, z + 1));
    // The caster takes its own shadow.
    expect(shadowReaches(f, at(0, 4, 0)), isTrue);
    // The light goes down along x, also far away.
    expect(shadowReaches(f, at(5, 0, 0)), isTrue);
    expect(shadowReaches(f, at(60, -56, 0)), isTrue);
    // Towards the light, beside its way and above it.
    expect(shadowReaches(f, at(-6, 10, 0)), isFalse);
    expect(shadowReaches(f, at(5, 0, 4)), isFalse);
    expect(shadowReaches(f, at(8, 6, 0)), isFalse);
  });

  test('a shadow comes into the view from outside of it', () {
    // A view of the cube from 0 to 10 along each axis.
    final planes = Float64List.fromList([
      ...[1, 0, 0, 0, -1, 0, 0, 10],
      ...[0, 1, 0, 0, 0, -1, 0, 10],
      ...[0, 0, 1, 0, 0, 0, -1, 10],
    ]);
    List<Vector3> at(double x, double y, double z) =>
        box(Vector3(x, y, z), Vector3(x + 1, y + 1, z + 1));
    final low = Vector3(1, 0.5, 0).normalized();
    expect(shadowInView(planes, at(4, 4, 4), low), isTrue);
    // On the side of the light its shadow goes into the view, on the other one
    // it goes away.
    expect(shadowInView(planes, at(14, 8, 4), low), isTrue);
    expect(shadowInView(planes, at(-12, 4, 4), low), isFalse);
    expect(shadowInView(planes, at(4, -12, 4), low), isFalse);
    // Beside the view the shadow stays beside it.
    expect(shadowInView(planes, at(14, 8, 24), low), isFalse);
    // The air looks a little beyond the view.
    expect(shadowInView(planes, at(-4, 4, 4), low), isTrue);
  });

  test('the light NDC keeps flutter_scene\'s camera orientation (det > 0), '
      'so back-face culling keeps the light-facing faces: the exe\'s '
      'first-depth map', () {
    final corners = box(Vector3(-0.5, 0.05, -0.5), Vector3(0.5, 0.55, 0.5));
    for (final travel in [
      Vector3(-0.5411474, -0.2558964, 0.8010471), // the treehouse light
      Vector3(0, -1, 0),
      Vector3(0.6, -0.8, 0),
      Vector3(0.3, -1, 0.2),
    ]) {
      final m = lightNdc(fitCaster(corners, travel.normalized(), 0.15));
      expect(m.determinant(), greaterThan(0), reason: '$travel');
    }
  });

  test('treehouse: one type-3 shadow light; the 9 casters (S2 §1d); '
      'characters and the default environment receive, the skydome and '
      'grass don\'t', () {
    final slice = SliceIndex(slicePath);
    Object? v(String a, String k) => slice.agentValue(a, k);
    final lights = readLights(slice, v);
    final shadow = shadowLights(lights);
    expect(shadow.map((l) => l.name), ['lightrig_light_char_shared_shadow']);
    final l = shadow.single;
    expect(l.shadowBias, closeTo(0.15, 1e-6));
    Set<String> groupsOf(AgentLook a) => a.lightingGroups.isEmpty
        ? {a.groupFor(null)}
        : a.lightingGroups.values.toSet();
    final casters = [
      for (final a in slice.agents)
        if (AgentLook.read(a.name, v) case final look
            when look.castShadow && castsFor(look, l, groupsOf(look)))
          a.name,
    ]..sort();
    expect(casters, [
      'Axel',
      'Jesse',
      'Olivia',
      'Reuben',
      'obj_flintSteel',
      'obj_headDragon',
      'obj_montageSandABlocks',
      'obj_shears',
      'obj_wingsDragon',
    ]);
    bool receives(String agent, String texture) {
      final look = AgentLook.read(agent, v);
      return receivesFor(look, l, look.groupFor(texture));
    }

    expect(receives('Jesse', 'skM1_jesse.d3dtx'), isTrue);
    expect(receives('adv_forestTreehouse_meshesA', 'tile_dirtA.d3dtx'), isTrue);
    expect(
      receives('obj_skydomeDayForestStage', 'obj_skydomeMiddayBlue.d3dtx'),
      isFalse,
    );
  }, skip: sliceSkip);
}

void boundsTests() {
  test('caster bounds: palette spheres with verts > 0 through the '
      'agent-root skinning matrices, centre ± radius; the exe corner order; '
      'mesh bounds from the GLB extras', () {
    final entries = [
      PaletteSphere('aa', Vector3(0, 1, 0), 0.5, 10),
      PaletteSphere('bb', Vector3(0, 2, 0), 0.25, 3),
      PaletteSphere('cc', Vector3(9, 9, 9), 1, 0), // no vertices: skipped
      PaletteSphere('zz', Vector3(0, 0, 0), 1, 5), // no joint: skipped
    ];
    final box = paletteBox(
      entries,
      (bone) => switch (bone) {
        'aa' => Matrix4.identity(),
        'bb' => Matrix4.translation(Vector3(1, 0, 0)),
        'cc' => Matrix4.identity(),
        _ => null,
      },
    )!;
    expect(box.$1, Vector3(-0.5, 0.5, -0.5));
    expect(box.$2, Vector3(1.25, 2.25, 0.5));
    final c = exeCorners(
      Vector3(0, 0, 0),
      Vector3(1, 2, 3),
      Matrix4.identity(),
    );
    expect(c[0], Vector3(0, 0, 0));
    expect(c[1], Vector3(0, 0, 3));
    expect(c[2], Vector3(0, 2, 3));
    expect(c[3], Vector3(0, 2, 0));
    expect(c[7], Vector3(1, 2, 0)); // c0 − c7 is the local XY diagonal
  });

  test('view test: a skinned agent posed out of its bind-pose sphere is in '
      'the view by its posed palette box', () {
    // A camera at the origin that looks down -z in the mirrored frame, which
    // sees Telltale's +z.
    final frustum = Frustum.matrix(
      makePerspectiveMatrix(radians(60), 1, 0.25, 1000),
    );
    // A title letter bound at x 20, out of the view, with its bind sphere.
    final entries = [PaletteSphere('aa', Vector3(20, 0, 10), 1, 100)];
    final bindSphere = Sphere.centerRadius(Vector3(20, 0, -10), 1 * 1.1 * 1.5);
    expect(frustum.intersectsWithSphere(bindSphere), isFalse);
    final scratch = Sphere.centerRadius(Vector3.zero(), 0);
    bool posedIn(Matrix4 skin) {
      final box = paletteBoxOf(entries, [skin])!;
      return posedBoxInView(
        frustum,
        box.$1,
        box.$2,
        Matrix4.identity(),
        scratch,
      );
    }

    // In its bind pose it stays out. Its pose carries it to the view's
    // middle, out of the bind sphere.
    expect(posedIn(Matrix4.identity()), isFalse);
    expect(posedIn(Matrix4.translation(Vector3(-20, 0, 0))), isTrue);
    // The agent's world places the posed box.
    final box = paletteBoxOf(entries, [Matrix4.identity()])!;
    expect(
      posedBoxInView(
        frustum,
        box.$1,
        box.$2,
        Matrix4.translation(Vector3(-20, 0, 0)),
        scratch,
      ),
      isTrue,
    );
  });

  test('render scale: Render Axis Scale × Render '
      'Global Scale, each defaulting to 1', () {
    Object? v(String agent, String key) => switch ((agent, key)) {
      ('shears', 'Render Axis Scale') => [0.5, 0.5, 0.55],
      ('shears', 'Render Global Scale') => 2.0,
      ('pumpkin', 'Render Axis Scale') => [0.75, 0.75, 0.75],
      _ => null,
    };
    expect(renderScale(v, 'shears'), Vector3(1, 1, 1.1));
    expect(renderScale(v, 'pumpkin'), Vector3(0.75, 0.75, 0.75));
    expect(renderScale(v, 'other'), Vector3(1, 1, 1));
  });
}
