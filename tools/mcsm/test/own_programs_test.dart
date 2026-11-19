import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_tool/src/slice/slice_shaders.dart';
import 'package:test/test.dart';

void main() {
  final own = ownPrograms();
  Map<String, Object?> record(String id) =>
      shaderRecordFromSource(own[id]!, 'pixel');
  Set<String> named(String id, String what) => {
    for (final x in (record(id)[what]! as List).cast<Map>())
      x['name'] as String,
  };

  test('our own depth of field programs declare what the builder binds', () {
    expect(named(dofNear4Shader, 'textures'), {'Mcsm_DofSource'});
    expect(named(dofNear16Shader, 'textures'), {'Mcsm_DofSource'});
    expect(named(dofReachShader, 'textures'), {'Mcsm_DofNear'});
    expect(named(dofReachShader, 'blocks'), {'BufferPost'});
    expect(named(dofBlurHShader, 'textures'), {
      'Sampler_NewDepthOfFieldHalf',
      'Mcsm_DofReach',
    });
    expect(named(dofBlurVShader, 'textures'), {
      'Sampler_NewDofNearH',
      'Sampler_NewDofFarH1x',
      'Mcsm_DofReach',
    });
    for (final id in [dofBlurHShader, dofBlurVShader]) {
      expect(named(id, 'blocks'), {'BufferCamera', 'BufferPost'});
    }
  });

  test('our own depth reduction steps declare what the builder binds', () {
    for (final id in [depthReduce4Shader, depthReduce16Shader]) {
      expect(named(id, 'textures'), {'Mcsm_DepthSource', 'Mcsm_DepthStencil'});
      expect(named(id, 'blocks'), {'BufferCamera'});
      expect(own[id], isNot(contains('// Buffer')));
    }
    expect(
      own[depthReduce4Shader],
      isNot(contains('#define DEPTH_REDUCE_NEXT')),
    );
    expect(own[depthReduce16Shader], contains('#define DEPTH_REDUCE_NEXT'));
  });

  test('our own scaling passes declare what the builder binds', () {
    for (final id in [upscaleRowsShader, upscaleColumnsShader]) {
      expect(named(id, 'textures'), {'Mcsm_UpscaleSource'});
      expect(named(id, 'blocks'), {'BufferCamera'});
      expect(own[id], isNot(contains('// Buffer')));
    }
    expect(own[upscaleRowsShader], isNot(contains('#define UPSCALE_COLUMNS')));
    expect(own[upscaleColumnsShader], contains('#define UPSCALE_COLUMNS'));
  });

  test('the blurs of our own are the game\'s effect files with the reach '
      'map, each along its lane, with nothing left to fill in', () {
    final h = own[dofBlurHShader]!, v = own[dofBlurVShader]!;
    expect(h, contains('#define DOF_REACH (texelFetch(Mcsm_DofReach'));
    expect(h, contains(').r > 0.0)'));
    expect(v, contains(').g > 0.0)'));
    expect(h, contains('Sampler_NewDepthOfFieldHalf, vec2(texel * i, 0.0)'));
    expect(v, contains('SAMPLE_LOD(Sampler_NewDofNearH, at)'));
    for (final text in [h, v, own[dofReachShader]!]) {
      for (final left in ['// BODY', '// COMMON', '// TEXTURES', '// Buffer']) {
        expect(text, isNot(contains(left)));
      }
      expect(text, isNot(contains('DOF_REACH_LANE')));
    }
    expect(own[dofNear16Shader], contains('#define DOF_NEAR_OF_NEAR'));
    expect(own[dofNear4Shader], isNot(contains('#define DOF_NEAR_OF_NEAR')));
  });
}
