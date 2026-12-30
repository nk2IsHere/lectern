@Tags(['slicedata'])
library;

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show SliceIndex;
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';

/// A scene listed ahead of its open takes the programs of its own light in a
/// look, not those of the scene that shows meanwhile.
void main() {
  final slice = convertedSlice('ep201_male', season: 's2');
  final skip = SliceOverlays.playable(slice) ? false : 'no slice at $slice';
  // The first has bounce light and the second has none.
  const listed = 'adv_seaTempleOcean.scene', shown = 'ui_saveFileConfig.scene';

  test('a listing has the look of its own scene', () {
    FrameLooks.register(vibrantLook('../../mods/vibrant', data: 'none'));
    addTearDown(FrameLooks.clear);
    final files = SliceIndex(slice), index = ShaderIndex.load(slice)!;
    EffectPasses builder() => EffectPasses(
      index,
      prefs: RenderPrefs.fromPrefs(const {FrameLooks.key: vibrantId}),
    );
    Set<String> lit(EffectPasses b, String scene) => {
      for (final d
          in b
              .warmScene(SliceFrameSource(files, scene), own: true, post: true)!
              .next())
        if (d.pixel case final p? when p.startsWith('mesh/mesh_lit'))
          '${d.vertex} $p ${d.constants}',
    };
    final own = lit(builder(), listed);
    expect(own, isNotEmpty);
    // The characters keep the light of their own rig, without the colours that
    // the walls around them send back.
    final people = own.where((p) => p.contains('CIN_LIGHTING'));
    expect(people.where((p) => p.contains('BOUNCE')), isEmpty);
    final places = own.where((p) => !p.contains('CIN_LIGHTING'));
    expect(places, isNotEmpty);
    expect(places.every((p) => p.contains('BOUNCE')), isTrue);
    expect(lit(builder(), shown).where((p) => p.contains('BOUNCE')), isEmpty);
    final playing = builder()..build(SliceFrameSource(files, shown));
    final before = (playing.surfaces, playing.surfaceLight, playing.sky);
    expect(lit(playing, listed), own);
    expect((playing.surfaces, playing.surfaceLight, playing.sky), before);
  }, skip: skip);
}
