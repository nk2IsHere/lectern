import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_slice_scene/mcsm_slice_scene.dart';
import 'package:flutter_scene/scene.dart' show Node, Skin;
import 'package:scene/scene.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  group('paths', () {
    test('joinPath normalizes . and ..', () {
      expect(joinPath('/a/b/scenes', '../rigs/x.glb'), '/a/b/rigs/x.glb');
      expect(joinPath('/a/b', './c/../d.png'), '/a/b/d.png');
      expect(joinPath('/a', '/abs.png'), '/abs.png');
      expect(dirOf('/a/b/c.glb'), '/a/b');
    });
    test(
      'rebaseTextureKeys makes external texture keys absolute; others untouched',
      () {
        final doc = SceneDocument();
        doc.resources[const LocalId(1, 1)] = TextureResource(
          const LocalId(1, 1),
          asset: const AssetRef('../textures/a.png'),
        );
        doc.resources[const LocalId(1, 2)] = TextureResource(
          const LocalId(1, 2),
          asset: const AssetRef('/abs/b.png'),
          content: 'data',
        );
        expect(rebaseTextureKeys(doc, '/s/meshes'), 2);
        final a = doc.resources[const LocalId(1, 1)]! as TextureResource;
        final b = doc.resources[const LocalId(1, 2)]! as TextureResource;
        expect(a.asset!.key, '/s/textures/a.png');
        expect((b.asset!.key, b.content), ('/abs/b.png', 'data'));
      },
    );
  });

  group('telltale camera', () {
    test('identity: looks along local -Z, up +Y', () {
      final c = telltaleCamera(
        Matrix4.identity(),
        fieldOfView: 60,
        fieldOfViewScale: 0.5,
      );
      expect(c.eye, Vector3.zero());
      expect(c.target, Vector3(0, 0, -1));
      expect(c.up, Vector3(0, 1, 0));
      expect(c.fovDegrees, 30);
    });
    test('rotated and moved', () {
      final m = Matrix4.translation(Vector3(1, 2, 3))..rotateY(radians(90));
      final c = telltaleCamera(m, fieldOfView: 45);
      expect(c.eye.x, closeTo(1, 1e-9));
      expect(
        (c.target - c.eye).x,
        closeTo(-1, 1e-6),
      ); // local -Z rotated +90° about Y
      expect((c.target - c.eye).z, closeTo(0, 1e-6));
    });
    test('no Field of View is an error', () {
      expect(() => telltaleCamera(Matrix4.identity()), throwsStateError);
    });
  });


  // flutter_scene culls a skinned mesh by its baked bind-pose box; the exe
  // follows the pose (REPORT-montage-bugs S2: the squid's legs, lying
  // Jesse's head, Reuben's body).
  test('unculledSkinned clears frustum culling on skinned nodes only', () {
    final root = Node();
    final skinned = Node()..skin = Skin();
    final rigid = Node();
    root
      ..add(Node()..add(skinned))
      ..add(rigid);
    expect(unculledSkinned(root), 1);
    expect(skinned.frustumCulled, isFalse);
    expect(rigid.frustumCulled, isTrue);
  });

  // Every telltale.* component the slicer writes survives loading; the
  // alternate-mesh marker was dropped ("no codec"), so D3D Mesh swaps never
  // ran (the QTE icons stayed gamepad face buttons).
  test('the registry knows every telltale component the slicer writes', () {
    for (final t in [
      'telltale.agent',
      'telltale.light',
      'telltale.camera',
      'telltale.scene',
      'telltale.clips',
      'telltale.altMesh',
      'telltale.keys',
    ]) {
      expect(telltaleComponentTypes, contains(t));
    }
  });
}

