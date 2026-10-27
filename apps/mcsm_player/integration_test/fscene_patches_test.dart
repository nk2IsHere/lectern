// flutter_scene's mcsm patches (third_party/flutter_scene/PATCHES.md) that
// need a GPU context, in the macOS app:
// `flutter test integration_test/fscene_patches_test.dart -d macos`.
// ignore_for_file: invalid_use_of_internal_member, implementation_imports
// ignore_for_file: invalid_use_of_visible_for_testing_member
import 'package:flutter_scene/scene.dart';
import 'package:flutter_scene/src/render/render_scene.dart' show RenderItem;
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:vector_math/vector_math.dart';

bool gpuAvailable() {
  try {
    Scene();
    return true;
  } catch (_) {
    return false;
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  if (!gpuAvailable()) {
    test(
      'flutter_scene patch tests need a GPU',
      () => markTestSkipped('no Impeller GPU context'),
    );
    return;
  }

  setUpAll(Scene.initializeStaticResources);

  /// A skinned node with two posed joints in a scene, updated once.
  (Scene, Node, Skin, List<Node>) skinned() {
    final j0 = Node(name: 'j0')
      ..localTransform = (Matrix4.translationValues(1, 2, 3)
        ..rotateY(0.3));
    final j1 = Node(name: 'j1')
      ..localTransform = (Matrix4.translationValues(-0.5, 0.25, 4)
        ..rotateX(-1.1)
        ..scale(1.5));
    final skin = Skin()
      ..joints.addAll([j0, j1])
      ..inverseBindMatrices.addAll([
        Matrix4.translationValues(0.1, 0.2, 0.3),
        Matrix4.rotationZ(0.7),
      ]);
    final body = Node(
      name: 'body',
      mesh: Mesh(CuboidGeometry(Vector3(1, 1, 1)), UnlitMaterial()),
    )..skin = skin;
    final scene = Scene()
      ..add(j0)
      ..add(j1)
      ..add(body);
    return (scene, body, skin, [j0, j1]);
  }

  RenderItem itemOf(Scene scene) => scene.renderScene.items.single;

  test('P4: a skin claims its ring slot at update but computes and uploads '
      'only when a pass binds it, with the same matrices as joint × '
      'inverse bind', () {
    final (scene, _, skin, joints) = skinned();
    scene.update(0);
    final item = itemOf(scene);
    expect(item.jointsTexture, isNotNull);
    expect(skin.debugUploadPending, isTrue);
    expect(skin.debugJointMatrices, isNull);
    item.flushJoints();
    expect(skin.debugUploadPending, isFalse);
    final m = skin.debugJointMatrices!;
    for (var i = 0; i < joints.length; i++) {
      final want = joints[i].globalTransform * skin.inverseBindMatrices[i];
      expect(m.sublist(i * 16, i * 16 + 16), (want as Matrix4).storage);
    }
    // A second bind in the frame doesn't upload again.
    item.flushJoints();
    expect(skin.debugUploadPending, isFalse);
  });

  test('P4: a frame that draws a skin advances its ring; a frame that '
      'doesn\'t keeps the claimed slot for the next one', () {
    final (scene, _, skin, joints) = skinned();
    scene.update(0);
    final item = itemOf(scene);
    final first = item.jointsTexture;
    item.flushJoints();
    scene.update(0);
    final second = item.jointsTexture;
    expect(identical(second, first), isFalse);
    // Not drawn: the next frame reuses the slot never given to the GPU…
    scene.update(0);
    expect(identical(item.jointsTexture, second), isTrue);
    // …and computes that frame's pose when it is drawn.
    joints[0].localTransform = Matrix4.translationValues(7, 8, 9);
    scene.update(0);
    item.flushJoints();
    final want = joints[0].globalTransform * skin.inverseBindMatrices[0];
    expect(
      skin.debugJointMatrices!.sublist(0, 16),
      (want as Matrix4).storage,
    );
  });

  group('P36 joint pool', () {
    setUp(() {
      JointPool.enabled = true;
      JointPool.instance.debugReset();
    });
    tearDown(() => JointPool.enabled = false);

    test('skins keep their own textures and also get places in the pool; a '
        'flush writes the same matrices there as joint × inverse bind', () {
      final (sceneA, _, skinA, jointsA) = skinned();
      final (sceneB, _, skinB, jointsB) = skinned();
      jointsB[0].localTransform = Matrix4.translationValues(4, 5, 6);
      sceneA.update(0);
      sceneB.update(0);
      final a = itemOf(sceneA), b = itemOf(sceneB);
      expect(identical(a.jointsTexture, b.jointsTexture), isFalse);
      expect(skinA.poolBase, 0);
      expect(skinB.poolBase, 2);
      a.flushJoints();
      b.flushJoints();
      final m = JointPool.instance.debugSlotFloats!;
      for (final (skin, joints, base) in [
        (skinA, jointsA, 0),
        (skinB, jointsB, 2),
      ]) {
        for (var i = 0; i < joints.length; i++) {
          final want = joints[i].globalTransform * skin.inverseBindMatrices[i];
          final o = (base + i) * 16;
          expect(m.sublist(o, o + 16), (want as Matrix4).storage);
          expect(
            skin.debugJointMatrices!.sublist(i * 16, i * 16 + 16),
            want.storage,
          );
        }
      }
    });

    test('claims after an upload start a new slot; a frame not drawn keeps '
        'its place', () {
      final (scene, _, skin, _) = skinned();
      scene.update(0);
      final item = itemOf(scene);
      final g = JointPool.instance.generation;
      scene.update(0);
      expect(JointPool.instance.generation, g);
      expect(skin.poolBase, 0);
      item.flushJoints();
      JointPool.instance.debugUpload();
      scene.update(0);
      expect(JointPool.instance.generation, g + 1);
      expect(skin.poolBase, 0);
    });

    test('a skin that does not fit has no place this frame and the pool '
        'grows for the next slot', () {
      final pool = JointPool.instance;
      // Fill the 256² slot (16,384 matrices) but one.
      expect(pool.claim(256 * 256 ~/ 4 - 1), 0);
      final (scene, _, skin, _) = skinned();
      scene.update(0);
      expect(skin.poolBase, -1);
      final item = itemOf(scene);
      item.flushJoints();
      pool.debugUpload();
      scene.update(0);
      expect(pool.edge, 512);
      expect(skin.poolBase, 0);
    });
  });
}
