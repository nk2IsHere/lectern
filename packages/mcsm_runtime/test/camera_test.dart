import 'dart:math' as math;

import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:test/test.dart';

void main() {
  test('cameraAgentName strips the "<chore>:" prefix', () {
    expect(cameraAgentName('env_x.chore:cam_Olivia_OTS'), 'cam_Olivia_OTS');
    expect(cameraAgentName('cam_A'), 'cam_A');
    expect(cameraAgentName(''), isNull);
    expect(cameraAgentName(null), isNull);
  });

  test('fToFov (CameraLens.lua): 2·atan(43.2666 / 2f) in degrees', () {
    double want(double f) =>
        2 * math.atan(43.26661682128906 / (2 * f)) * 180 / math.pi;
    expect(fovForFocalLength(70), closeTo(want(70), 1e-9));
    expect(fovForFocalLength(70), closeTo(34.35, 0.01));
    expect(fovForFocalLength(85), closeTo(28.558, 0.01));
  });

  group('camera director', () {
    late SliceFixture fx;
    setUp(() => fx = SliceFixture());
    tearDown(() => fx.close());

    Map<String, Object?> prop(
      List<(String, Object?)> kvs, {
      List<String> parents = const [],
    }) => {
      'root': {
        r'$type': 'PropertySet',
        'parents': [
          for (final p in parents) {r'$handle': '0', 'file': p},
        ],
        'props': [
          for (final (k, v) in kvs)
            {
              'type': 'x',
              'key': {r'$sym': symbolOf(k)},
              'value': v,
            },
        ],
      },
    };

    void sliceWithCameras() {
      fx
        ..json(
          'json/prop/lens_70mm.prop.json',
          prop([
            ('Lens Definition - Default Focal Length', 70.0),
            ('Lens Definition - Zoom Range', {'min': 70.0, 'max': 70.0}),
          ]),
        )
        ..json(
          'json/prop/lens_default.prop.json',
          prop([
            ('Lens Definition - Default Focal Length', 35.0),
            ('Lens Definition - Zoom Range', {'min': 35.0, 'max': 35.0}),
          ]),
        )
        ..json(
          'json/prop/cam_lensKit.prop.json',
          prop([
            (
              'Lens - Current Lens',
              {r'$handle': '0', 'file': 'lens_default.prop'},
            ),
          ]),
        )
        ..json('manifest.json', {
          'agents': [
            {'name': 'adv_x.scene', 'kind': 'scene', 'skeleton': null},
            {
              'name': 'cam_Lens',
              'kind': 'camera',
              'skeleton': null,
              'keys': {'Field of View': 60.0},
              'props': ['cam_lensKit.prop'],
            },
            {
              'name': 'cam_plain',
              'kind': 'camera',
              'skeleton': null,
              'keys': {'Field of View': 40.0, 'Field of View Scale': 0.5},
              'props': <String>[],
            },
          ],
        });
    }

    test(
      'the active camera resolves case-insensitively; FOV from its lens',
      () {
        sliceWithCameras();
        final rt = Runtime(SliceIndex(fx.path));
        rt.properties('adv_x.scene')['Active Camera'] = 'c.chore:CAM_lens';
        final v = rt.camera.update()!;
        expect(v.agent, 'cam_Lens');
        expect(v.fovDegrees, closeTo(fovForFocalLength(35), 1e-9));
        // A chore switches the lens.
        rt.properties('cam_Lens')['Lens - Current Lens'] = 'lens_70mm.prop';
        expect(
          rt.camera.update()!.fovDegrees,
          closeTo(fovForFocalLength(70), 1e-9),
        );
        expect(rt.log.lines.where((l) => l['type'] == 'camera'), hasLength(1));
      },
    );

    test('a zoom lens follows Lens - Focal Length as a zoom fraction on the '
        'current camera (CameraLens OnFocalLengthChange → SetFocalLength); '
        'activation resets to the default focal length', () {
      sliceWithCameras();
      fx.json(
        'json/prop/lens_35mm_120mm.prop.json',
        prop([
          ('Lens Definition - Default Focal Length', 35.0),
          ('Lens Definition - Zoom Range', {'min': 35.0, 'max': 120.0}),
        ]),
      );
      final rt = Runtime(SliceIndex(fx.path));
      final scene = rt.properties('adv_x.scene');
      scene['Active Camera'] = 'cam_Lens';
      rt.camera.update();
      rt.properties('cam_Lens')['Lens - Current Lens'] = 'lens_35mm_120mm.prop';
      expect(
        rt.camera.update()!.fovDegrees,
        closeTo(fovForFocalLength(35), 1e-9),
      );
      rt.properties('cam_Lens')['Lens - Focal Length'] = 0.5;
      expect(
        rt.camera.update()!.fovDegrees,
        closeTo(fovForFocalLength(35 + 85 * 0.5), 1e-9),
      );
      rt.properties('cam_Lens')['Lens - Focal Length'] = 1.5;
      expect(
        rt.camera.update()!.fovDegrees,
        closeTo(fovForFocalLength(120), 1e-9),
      );
      // Cut away and back: activation applies the lens default again.
      scene['Active Camera'] = 'cam_plain';
      rt.camera.update();
      scene['Active Camera'] = 'cam_Lens';
      expect(
        rt.camera.update()!.fovDegrees,
        closeTo(fovForFocalLength(35), 1e-9),
      );
      // A fixed lens clamps the fraction to 0: its one focal length.
      rt.properties('cam_Lens')['Lens - Current Lens'] = 'lens_70mm.prop';
      rt.camera.update();
      rt.properties('cam_Lens')['Lens - Focal Length'] = 0.8;
      expect(
        rt.camera.update()!.fovDegrees,
        closeTo(fovForFocalLength(70), 1e-9),
      );
    });

    test('no lens: Field of View × Field of View Scale', () {
      sliceWithCameras();
      final rt = Runtime(SliceIndex(fx.path));
      rt.properties('adv_x.scene')['Active Camera'] = 'cam_plain';
      expect(rt.camera.update()!.fovDegrees, 20);
    });

    test('the view carries the camera\'s clip planes (Camera +0x174/+0x178, '
        '0x5f4320), module_camera\'s 0.25/600 by default', () {
      sliceWithCameras();
      final rt = Runtime(SliceIndex(fx.path));
      rt.properties('adv_x.scene')['Active Camera'] = 'cam_plain';
      final v = rt.camera.update()!;
      expect((v.near, v.far), (0.25, 600.0));
      rt.properties('cam_plain')['Clip Plane - Far'] = 750.0;
      rt.properties('cam_plain')['Clip Plane - Near'] = 0.5;
      final w = rt.camera.update()!;
      expect((w.near, w.far), (0.5, 750.0));
    });

    test('an unknown camera keeps the previous one and warns once', () {
      sliceWithCameras();
      final rt = Runtime(SliceIndex(fx.path));
      rt.properties('adv_x.scene')['Active Camera'] = 'cam_plain';
      rt.camera.update();
      rt.properties('adv_x.scene')['Active Camera'] = 'x.chore:cam_gone';
      expect(rt.camera.update()!.agent, 'cam_plain');
      rt.camera.update();
      expect(rt.log.lines.where((l) => l['type'] == 'warning'), hasLength(1));
    });
  });
}
