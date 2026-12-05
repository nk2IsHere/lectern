import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:prismarine_frame/prismarine_frame.dart';

ShaderRecord _record(String stage, {int? pulled, String? texture}) =>
    ShaderRecord({
      'stage': stage,
      'statics': ?(pulled == null ? null : {'SKINNED': 1, 'PULLED': pulled}),
      if (texture != null)
        'textures': [
          {'name': texture, 'type': 'texture2D', 'slot': 0},
        ],
    }, null);

void main() {
  test('a pulled pass finds the pulled forms by the ids of the plain', () {
    final set = FramePrograms([], {
      'depth/shadow.SKINNED_1.vert': _record('vertex', pulled: 0),
      'depth/shadow.SKINNED_1.PULLED_1.vert': _record('vertex', pulled: 1),
      'depth/shadow.frag': _record('pixel'),
      'post/screen.vert': _record('vertex'),
      'mesh/surface.frag': _record('pixel', texture: 'Sampler_sMaterialInput0'),
    });
    final pulled = set.pulled;
    expect(pulled.records.keys, {
      'depth/shadow.SKINNED_1.vert',
      'depth/shadow.frag',
    });
    expect(
      pulled.records['depth/shadow.SKINNED_1.vert'],
      same(set.records['depth/shadow.SKINNED_1.PULLED_1.vert']),
    );
  });

  test("the runner's culling kernels are the set's under the runner's ids", () {
    final set = FramePrograms([], {
      'compute/pulled_cull.comp': _record('compute'),
      'post/screen.vert': _record('vertex'),
    });
    expect(
      set.records['PulledCull/cull.comp'],
      same(set.records['compute/pulled_cull.comp']),
    );
    expect(set.has('PulledCull/cull_cascades.comp'), isFalse);
    expect(
      set.pulled.records['PulledCull/cull.comp'],
      same(set.records['compute/pulled_cull.comp']),
    );
  });
}
