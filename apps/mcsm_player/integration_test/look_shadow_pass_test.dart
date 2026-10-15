// The tests read flutter_scene's render layer (0.24.3 is pinned).
// ignore_for_file: invalid_use_of_visible_for_testing_member, invalid_use_of_internal_member
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_scene/scene.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart' show renderOffscreen;
import 'package:vector_math/vector_math.dart';

bool gpuAvailable() {
  try {
    Scene();
    return true;
  } catch (_) {
    return false;
  }
}

int byte(double v) => (v.clamp(0.0, 1.0) * 255).round();

/// TtShadows end to end on a synthetic scene, in the macOS app:
/// `flutter test integration_test/look_shadow_pass_test.dart -d macos`.
/// A type-3 light shines straight down (travel −Y) on a 10 × 10 floor that
/// receives; casters are boxes above it.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (!gpuAvailable()) {
    test(
      'TtShadows tests need a GPU',
      () => markTestSkipped('no Impeller GPU context'),
    );
    return;
  }

  setUpAll(() async {
    await Scene.initializeStaticResources();
    await loadTtLook();
  });

  TtLight downLight() => TtLight(
    name: 'shadow',
    type: 3,
    groups: {},
    color: Vector4(1, 1, 1, 1),
    colorDark: Vector4(0, 0, 0, 1),
    intensity: 0.6,
    dimmer: 1,
    colorCorrection: 0,
    diffuseIntensity: 1,
    specularIntensity: 1,
    minDistance: 0,
    maxDistance: 0,
    wrap: 0,
    on: true,
    dynamicOnLightmap: false,
    keyLight: false,
    shadowBias: 0.01,
  )..direction = Vector3(0, -1, 0);

  /// An agent node at [at] holding a box mesh of [size].
  Node boxAgent(String name, Vector3 at, Vector3 size) =>
      Node(name: name, localTransform: Matrix4.translation(at))..add(
        Node(
          name: '$name/mesh',
          mesh: Mesh(CuboidGeometry(size), UnlitMaterial()),
        ),
      );

  MeshBounds bounds(Vector3 size) =>
      MeshBounds(-size * 0.5, size * 0.5, const []);

  /// Renders [scene] from 0.4 above [x, 0, 0], below the casters (64², maps
  /// first) and
  /// returns the centre pixel's red byte.
  Future<int> floorAt(
    WidgetTester tester,
    Scene scene,
    TtShadows shadows,
    double x,
  ) async {
    final cam = PerspectiveCamera(
      position: Vector3(x, 0.4, 0),
      target: Vector3(x, 0, 0),
      up: Vector3(0, 0, -1),
    );
    final bytes = await tester.runAsync(() async {
      final image = await renderOffscreen(
        scene,
        cam,
        64,
        64,
        4,
        beforeRender: () => shadows.render(
          scene,
          viewProjection: cam.getViewTransform(const ui.Size(64, 64)),
          // The casters sit above this camera (it looks down at the floor).
          cullToView: false,
        ),
      );
      return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    });
    return bytes!.getUint8((32 * 64 + 32) * 4);
  }

  /// The floor: a receiving TtMesh lit to 0.5 grey, shadow colour black.
  Future<Node> floor(WidgetTester tester, TtShadows shadows) async {
    final m = (await tester.runAsync(() => loadTtMaterial(blend: false)))!;
    await tester.runAsync(shadows.loadOcclusion);
    m.parameters
      ..setVec4('sh0', Vector4(0.5, 0.5, 0.5, 0))
      ..setVec4('shadow_color', Vector4(0, 0, 0, 0));
    final noise = Texture2D.fromPixels(
      Uint8List.fromList([128, 128, 128, 128]),
      1,
      1,
      content: TextureContent.data,
      sampling: const TextureSampling(mipmaps: false),
    ).sampledTexture!;
    shadows
      ..addOpaque(m)
      ..addReceiver(
        'floor',
        m,
        doublesided: false,
        intensity: 1,
        randomLookup: noise,
      )
      ..setScreen(64, 64);
    return Node(
      name: 'floor',
      mesh: Mesh(PlaneGeometry(width: 10, depth: 10), m),
    );
  }

  testWidgets('a neighbour crossing a caster\'s box edge stays out of its '
      'map\'s gutter (sp3e3 Q4: viewport [1, 1023)): a receiver past the '
      'edge is lit; one under the caster is shadowed', (tester) async {
    // A: a unit cube at height 1. B: a bar from x 0.3 to 0.9 at A's height,
    // crossing A's +x box edge.
    final a = boxAgent('A', Vector3(0, 1, 0), Vector3(1, 1, 1));
    final b = boxAgent('B', Vector3(0.6, 1, 0), Vector3(0.6, 0.2, 0.2));
    final shadows = TtShadows(downLight(), [
      ('A', a, [bounds(Vector3(1, 1, 1))]),
      ('B', b, [bounds(Vector3(0.6, 0.2, 0.2))]),
    ]);
    final scene = Scene()
      ..add(await floor(tester, shadows))
      ..add(a)
      ..add(b);
    applyTtLook(scene);
    // Under A (and not B): 0.5 × (1 − 0.6).
    expect(await floorAt(tester, scene, shadows, -0.2), closeTo(byte(0.2), 1));
    expect(shadows.count, 2);
    // Past both boxes' +x edges: A's map saturates onto its gutter column.
    expect(await floorAt(tester, scene, shadows, 3), closeTo(byte(0.5), 1));
  });

  testWidgets('an attached agent under a caster (another agent\'s subtree) '
      'is not drawn as part of the caster', (tester) async {
    final a = boxAgent('A', Vector3(0, 1, 0), Vector3(1, 1, 1));
    final pile = boxAgent('pile', Vector3(0, 1, 0), Vector3(0.2, 0.2, 0.2));
    a.add(pile);
    final shadows = TtShadows(
      downLight(),
      [
        ('A', a, [bounds(Vector3(1, 1, 1))]),
      ],
      agentNodes: {a, pile},
    );
    final scene = Scene()..add(a);
    await floorAt(tester, scene, shadows, 0);
    expect(shadows.itemsOf(0), 1);
  });

  testWidgets('the fit takes Render Axis × Global Scale (sp3e3 Q1); a '
      'degenerate scale skips the caster with a warning', (tester) async {
    final a = boxAgent('A', Vector3(0, 1, 0), Vector3(1, 1, 1));
    final b = boxAgent('B', Vector3(3, 1, 0), Vector3(1, 1, 1));
    final warnings = <String>[];
    final shadows = TtShadows(
      downLight(),
      [
        ('A', a, [bounds(Vector3(1, 1, 1))]),
        ('B', b, [bounds(Vector3(1, 1, 1))]),
      ],
      scaleOf: (agent) =>
          agent == 'A' ? Vector3(0.5, 0.5, 0.5) : Vector3(1, 0, 1),
      warn: warnings.add,
    );
    final scene = Scene()
      ..add(a)
      ..add(b);
    await floorAt(tester, scene, shadows, 0);
    final fit = shadows.debugFits['A']!;
    // The half-size box: about 0.5 wide in light view (plus the half-texel
    // pad), not 1.
    expect(fit.max.x - fit.min.x, closeTo(0.5, 0.01));
    expect(shadows.count, 1);
    expect(warnings.where((w) => w.contains('B')), isNotEmpty);
  });

  testWidgets('the map holds the light-facing surfaces (first depth, '
      'REPORT-pig-shadow TV2): under a slanted light a contact point just '
      'past the box is shadowed by its top, not lit through its near side '
      'face', (tester) async {
    // A (1, 0.5, 1) box spanning y 0.05–0.55; travel (0.6, −0.8, 0), bias
    // 0.15. From x = 0.55 the ray toward the light enters the +x face at
    // 0.083 (light-away) and leaves the top at 0.6875 (light-facing).
    final a = boxAgent('A', Vector3(0, 0.30, 0), Vector3(1, 0.5, 1));
    final light = downLight()
      ..shadowBias = 0.15
      ..direction = Vector3(0.6, -0.8, 0);
    final shadows = TtShadows(light, [
      ('A', a, [bounds(Vector3(1, 0.5, 1))]),
    ]);
    final scene = Scene()
      ..add(await floor(tester, shadows))
      ..add(a);
    applyTtLook(scene);
    // 0.5 × (1 − 0.6 × N·L 0.8) = 0.26.
    expect(await floorAt(tester, scene, shadows, 0.55), closeTo(byte(0.26), 1));
    expect(await floorAt(tester, scene, shadows, 0.75), closeTo(byte(0.26), 1));
    expect(await floorAt(tester, scene, shadows, 1.2), closeTo(byte(0.5), 1));
  });

  /// A unit quad in the XZ plane (normal +Y) skinned to one joint.
  Geometry skinnedQuad() {
    const floats =
        26; // position, normal, uv, uv1, color, tangent, joints, weights
    final v = Float32List(4 * floats);
    for (final (i, (x, z)) in const [
      (-0.5, -0.5),
      (0.5, -0.5),
      (-0.5, 0.5),
      (0.5, 0.5),
    ].indexed) {
      v.setAll(i * floats, [
        x, 0, z, 0, 1, 0, x + 0.5, z + 0.5, 0, 0, //
        1, 1, 1, 1, 1, 0, 0, 1, 0, 0, 0, 0, 1, 0, 0, 0,
      ]);
    }
    return SkinnedGeometry()
      ..uploadVertexData(v, 4, Uint16List.fromList([0, 2, 1, 1, 2, 3]));
  }

  /// The floor's TtMesh material.
  PreprocessedMaterial floorMaterial(Node floor) =>
      floor.mesh!.primitives.single.material as PreprocessedMaterial;

  /// Ticks and draws one frame into a discarded picture, with the maps first
  /// unless [maps] is false (the player's paced frames).
  void frame(Scene scene, TtShadows shadows, Camera cam, {bool maps = true}) {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    scene.update(1 / 30);
    if (maps) {
      shadows.render(
        scene,
        viewProjection: cam.getViewTransform(const ui.Size(64, 64)),
        cullToView: false,
      );
    }
    scene.render(
      cam,
      canvas,
      viewport: const ui.Rect.fromLTWH(0, 0, 64, 64),
      pixelRatio: 1,
    );
    recorder.endRecording().dispose();
  }

  testWidgets('every skinned item the occlusion pass draws has this frame\'s '
      'joints uploaded before the pass: a skinned opaque non-caster too, '
      'not only the casters\' skins', (tester) async {
    final a = boxAgent('A', Vector3(0, 1, 0), Vector3(1, 1, 1));
    final shadows = TtShadows(downLight(), [
      ('A', a, [bounds(Vector3(1, 1, 1))]),
    ]);
    final floorNode = await floor(tester, shadows);
    final m = (await tester.runAsync(() => loadTtMaterial(blend: false)))!;
    shadows.addOpaque(m);
    final joint = Node(name: 'S/joint');
    final skin = Skin()
      ..joints.add(joint)
      ..inverseBindMatrices.add(Matrix4.identity());
    final skinned = Node(name: 'S/mesh', mesh: Mesh(skinnedQuad(), m))
      ..skin = skin;
    final s = Node(
      name: 'S',
      localTransform: Matrix4.translation(Vector3(0, 0.2, 0)),
    )..addAll([joint, skinned]);
    final scene = Scene()
      ..add(floorNode)
      ..add(a)
      ..add(s);
    applyTtLook(scene);
    final cam = PerspectiveCamera(
      position: Vector3(0, 0.4, 0),
      target: Vector3.zero(),
      up: Vector3(0, 0, -1),
    );
    scene.update(1 / 30);
    // flutter_scene P4: the skin's matrices wait for the first pass that
    // binds it, which computes and uploads them before it is submitted.
    expect(skin.debugUploadPending, isTrue);
    shadows.render(
      scene,
      viewProjection: cam.getViewTransform(const ui.Size(64, 64)),
      cullToView: false,
    );
    expect(shadows.occlusionDrawn, isTrue);
    expect(skin.debugUploadPending, isFalse);
  });

  testWidgets('a hidden primitive (a texture-hidden set: MeshPrimitive.visible '
      'false) draws into neither the caster maps nor the occlusion buffer', (
    tester,
  ) async {
    // A: a hidden unit cube and a visible 0.2-wide pillar inside it (the
    // box's top face is left to the cube: the snapped near plane may clip a
    // face at the box's extreme, as in the exe).
    final hidden = MeshPrimitive(
      CuboidGeometry(Vector3(1, 1, 1)),
      UnlitMaterial(),
    )..visible = false;
    final a =
        Node(
          name: 'A',
          localTransform: Matrix4.translation(Vector3(0, 1, 0)),
        )..addAll([
          Node(
            name: 'A/hidden',
            mesh: Mesh.primitives(primitives: [hidden]),
          ),
          Node(
            name: 'A/pillar',
            mesh: Mesh(CuboidGeometry(Vector3(0.2, 0.8, 0.2)), UnlitMaterial()),
          ),
        ]);
    final shadows = TtShadows(downLight(), [
      ('A', a, [bounds(Vector3(1, 1, 1))]),
    ]);
    final scene = Scene()
      ..add(await floor(tester, shadows))
      ..add(a);
    applyTtLook(scene);
    expect(await floorAt(tester, scene, shadows, 0), closeTo(byte(0.2), 1));
    expect(await floorAt(tester, scene, shadows, 0.35), closeTo(byte(0.5), 1));
  });

  testWidgets('a hidden opaque TtMesh primitive between the camera and a '
      'shadowed receiver writes no occlusion over it', (tester) async {
    final a = boxAgent('A', Vector3(0, 1, 0), Vector3(1, 1, 1));
    final shadows = TtShadows(downLight(), [
      ('A', a, [bounds(Vector3(1, 1, 1))]),
    ]);
    final floorNode = await floor(tester, shadows);
    final m = (await tester.runAsync(() => loadTtMaterial(blend: false)))!;
    shadows.addOpaque(m);
    final blocker = MeshPrimitive(CuboidGeometry(Vector3(4, 0.02, 4)), m)
      ..visible = false;
    final scene = Scene()
      ..add(floorNode)
      ..add(a)
      ..add(
        Node(
          name: 'blocker',
          localTransform: Matrix4.translation(Vector3(0, 0.2, 0)),
          mesh: Mesh.primitives(primitives: [blocker]),
        ),
      );
    applyTtLook(scene);
    expect(await floorAt(tester, scene, shadows, -0.2), closeTo(byte(0.2), 1));
  });

  testWidgets('without this frame\'s occlusion buffer (no render camera) '
      'receivers are told 0 casters', (tester) async {
    final a = boxAgent('A', Vector3(0, 1, 0), Vector3(1, 1, 1));
    final shadows = TtShadows(downLight(), [
      ('A', a, [bounds(Vector3(1, 1, 1))]),
    ]);
    final floorNode = await floor(tester, shadows);
    final scene = Scene()
      ..add(floorNode)
      ..add(a);
    applyTtLook(scene);
    scene.update(1 / 30);
    shadows.render(scene);
    expect(shadows.count, 1);
    expect(shadows.occlusionDrawn, isFalse);
    expect(floorMaterial(floorNode).parameters.getVec4('shadow').x, 0);
  });

  testWidgets('a caster\'s items and skins follow the scene: a mesh or skin '
      'attached after the first frame is drawn, a removed one is not', (
    tester,
  ) async {
    final a = boxAgent('A', Vector3(0, 1, 0), Vector3(1, 1, 1));
    final shadows = TtShadows(downLight(), [
      ('A', a, [bounds(Vector3(1, 1, 1))]),
    ]);
    final scene = Scene()..add(a);
    await floorAt(tester, scene, shadows, 0);
    expect(shadows.itemsOf(0), 1);
    expect(shadows.skinsOf(0), 0);
    final joint = Node(name: 'prop/joint');
    final prop = Node(name: 'prop')
      ..addAll([
        joint,
        Node(name: 'prop/mesh', mesh: Mesh(skinnedQuad(), UnlitMaterial()))
          ..skin = (Skin()
            ..joints.add(joint)
            ..inverseBindMatrices.add(Matrix4.identity())),
      ]);
    a.add(prop);
    await floorAt(tester, scene, shadows, 0);
    expect(shadows.itemsOf(0), 2);
    expect(shadows.skinsOf(0), 1);
    a.remove(prop);
    await floorAt(tester, scene, shadows, 0);
    expect(shadows.itemsOf(0), 1);
    expect(shadows.skinsOf(0), 0);
  });

  testWidgets('sceneHoldsFrame predicts flutter_scene\'s GPU pacing (the '
      'player skips the maps of a frame that re-presents)', (tester) async {
    final a = boxAgent('A', Vector3(0, 1, 0), Vector3(1, 1, 1));
    final shadows = TtShadows(downLight(), [
      ('A', a, [bounds(Vector3(1, 1, 1))]),
    ]);
    final scene = Scene()
      ..add(await floor(tester, shadows))
      ..add(a)
      ..maxGpuFramesInFlight = 1;
    applyTtLook(scene);
    final cam = PerspectiveCamera(
      position: Vector3(0, 0.4, 0),
      target: Vector3.zero(),
      up: Vector3(0, 0, -1),
    );
    const vp = ui.Rect.fromLTWH(0, 0, 64, 64);
    await tester.runAsync(() async {
      // Warm up, then let the GPU drain.
      frame(scene, shadows, cam);
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final results = <(bool, bool)>[];
      for (var i = 0; i < 3; i++) {
        final predicted = sceneHoldsFrame(scene, vp, pixelRatio: 1);
        final paced = scene.pacedFrameCount;
        frame(scene, shadows, cam, maps: !predicted);
        results.add((predicted, scene.pacedFrameCount != paced));
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
      final predicted = sceneHoldsFrame(scene, vp, pixelRatio: 1);
      final paced = scene.pacedFrameCount;
      frame(scene, shadows, cam);
      results.add((predicted, scene.pacedFrameCount != paced));
      // Drawn, paced, paced (the first still in flight), drawn.
      expect(results, [
        (false, false),
        (true, true),
        (true, true),
        (false, false),
      ]);
    });
  });
}
