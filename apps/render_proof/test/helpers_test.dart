import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:render_proof/src/args.dart';
import 'package:render_proof/src/camera_params.dart';
import 'package:render_proof/src/manifest.dart';
import 'package:render_proof/src/paths.dart';
import 'package:render_proof/src/pose_plan.dart';
import 'package:scene/scene.dart';
import 'package:vector_math/vector_math.dart';

void main() {
  group('args', () {
    test('parses the full command line', () {
      final a = RenderArgs.parse([
        '--slice=/d/slices/adv_forestTreehouse',
        '--scene=adv_forestTreehouse',
        '--camera=cam_nav_treeHouse',
        '--out=/o/x.png',
        '--size=640x360',
        '--pose=Jesse:animations/skM1_jesse/skM1_idle_jesseSitA.glb:1.5',
        '--frames=4',
        '--no-nearest',
      ]);
      expect(
        a.scenePath,
        '/d/slices/adv_forestTreehouse/scenes/adv_forestTreehouse.fscene',
      );
      expect((a.width, a.height, a.frames, a.nearest), (640, 360, 4, false));
      expect(a.poses.single.agent, 'Jesse');
      expect(
        a.poses.single.clipPath,
        '/d/slices/adv_forestTreehouse/animations/skM1_jesse/skM1_idle_jesseSitA.glb',
      );
      expect(a.poses.single.seconds, 1.5);
    });
    test('defaults: 1920x1080, 8 frames, nearest', () {
      final a = RenderArgs.parse([
        '--slice=/s',
        '--scene=x',
        '--camera=c',
        '--out=/o.png',
      ]);
      expect((a.width, a.height, a.frames, a.nearest), (1920, 1080, 8, true));
    });
    for (final bad in [
      ['--scene=x', '--camera=c', '--out=/o.png'], // no slice
      ['--slice=/s', '--scene=x', '--camera=c', '--out=/o.png', '--size=640'],
      [
        '--slice=/s',
        '--scene=x',
        '--camera=c',
        '--out=/o.png',
        '--pose=Jesse:a.glb',
      ],
      [
        '--slice=/s',
        '--scene=x',
        '--camera=c',
        '--out=/o.png',
        '--pose=Jesse:a.glb:x',
      ],
      ['--slice=/s', '--scene=x', '--camera=c', '--out=/o.png', '--frames=0'],
      ['--slice=/s', '--scene=x', '--camera=c', '--out=/o.png', '--bogus=1'],
    ]) {
      test(
        'usage error: $bad',
        () => expect(() => RenderArgs.parse(bad), throwsA(isA<UsageError>())),
      );
    }
  });

  group('args review fixes', () {
    const base = ['--scene=x', '--camera=c', '--out=/o.png'];
    test(
      'a relative --slice is made absolute against the working directory',
      () {
        final a = RenderArgs.parse(['--slice=rel/s', ...base]);
        expect(a.scenePath, '${Directory.current.path}/rel/s/scenes/x.fscene');
      },
    );
    test(
      'the clip path as given (slice-relative) is kept for the manifest',
      () {
        final a = RenderArgs.parse([
          '--slice=/s',
          ...base,
          '--pose=Jesse:animations/a/b.glb:1',
        ]);
        expect(a.poses.single.clip, 'animations/a/b.glb');
      },
    );
    for (final bad in [
      ['--slice=', ...base],
      ['--slice=/s', '--scene=x', '--camera=', '--out=/o.png'],
      ['--slice=/s', '--scene=x', '--camera=c', '--out='],
      ['--slice=/s', ...base, '--pose=Jesse:a.glb:NaN'],
      ['--slice=/s', ...base, '--pose=Jesse:a.glb:Infinity'],
      ['--slice=/s', ...base, '--pose=Jesse:a.glb:-1'],
      ['--slice=/s', ...base, '--pose=Jesse:a.glb:1', '--pose=Jesse:b.glb:2'],
    ]) {
      test(
        'usage error: $bad',
        () => expect(() => RenderArgs.parse(bad), throwsA(isA<UsageError>())),
      );
    }
  });

  group('manifest', () {
    final manifest = <String, Object?>{
      'agents': [
        {'name': 'Jesse', 'skeleton': 'skM1_jesse.skl'},
        {'name': 'Reuben', 'skeleton': 'skM5_reuben.skl'},
        {'name': 'cam_fx', 'skeleton': null},
      ],
      'assets': [
        {
          'kind': 'animation',
          'skeleton': 'skM1_jesse.skl',
          'outputs': [
            'animations/skM1_jesse/sit.glb',
            'animations/skM1_jesse/sit.json',
          ],
        },
      ],
    };
    test('a clip converted for the agent\'s skeleton passes', () {
      expect(
        poseSkeletonError(manifest, 'Jesse', 'animations/skM1_jesse/sit.glb'),
        isNull,
      );
    });
    test('another skeleton is an error naming both', () {
      expect(
        poseSkeletonError(manifest, 'Reuben', 'animations/skM1_jesse/sit.glb'),
        allOf(contains('skM1_jesse.skl'), contains('skM5_reuben.skl')),
      );
    });
    test('unknown agent, skeleton-less agent, unknown clip are errors', () {
      expect(
        poseSkeletonError(manifest, 'Nobody', 'animations/skM1_jesse/sit.glb'),
        contains('Nobody'),
      );
      expect(
        poseSkeletonError(manifest, 'cam_fx', 'animations/skM1_jesse/sit.glb'),
        contains('no skeleton'),
      );
      expect(
        poseSkeletonError(manifest, 'Jesse', 'animations/x.glb'),
        contains('animations/x.glb'),
      );
    });
    test('slice text is UTF-8 (the slice writer encodes UTF-8)', () {
      expect(sliceText(utf8.encode('cam_cutsceneChoré')), 'cam_cutsceneChoré');
    });
  });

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

  test('pose bindings by animation name', () {
    expect(bindingOf('skM1_idle_jesseSitA'), PoseBinding.character);
    // The engine's full skeleton update reads joint 0 from the pose layer only
    // (GameApp.exe 0x692470); `#root` feeds a root-only path.
    expect(bindingOf('skM1_idle_jesseSitA#root'), PoseBinding.skip);
    expect(bindingOf('x#additive'), PoseBinding.skip);
    expect(bindingOf('x#root+additive'), PoseBinding.skip);
  });
}
