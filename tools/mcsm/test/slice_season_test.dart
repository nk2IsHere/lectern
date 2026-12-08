import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/slice/slice_choice_logs.dart';
import 'package:mcsm_tool/src/slice/slice_season.dart';
import 'package:telltale/testing.dart';
import 'package:test/test.dart';

void main() {
  final d = gameDeclarations();
  test("S1: the choice logs of the episodes before Ep103", () {
    expect(generatedChoiceLogs(103, (n) => n, episodes: d.episodesOf('s1')), [
      'generatedLog101A.estore',
      'generatedLog101B.estore',
      'generatedLog102A.estore',
      'generatedLog102B.estore',
    ]);
  });

  test('S1 loads nothing by a name its Lua cannot spell', () {
    expect(SliceSeason.of(baseProfile('s1')).extraRoots(), isEmpty);
    expect(SliceSeason.of(baseProfile('s1')).previousGameSaves(), isEmpty);
  });

  test("S2's new game reads the save file creator's example saves", () {
    final saves = SliceSeason.of(baseProfile('s2')).previousGameSaves();
    expect(saves, contains('exampleGameSave39.estore'));
    expect(saves.first, 'exampleGameSave01.estore');
  });

  test('S2: the traced Jesse voice sets, choice log names and extra roots', () {
    final s2 = SliceSeason.of(baseProfile('s2'));
    expect(generatedChoiceLogs(203, (n) => n, episodes: d.episodesOf('s2')), [
      'generatedLog201A.estore',
      'generatedLog201B.estore',
      'generatedLog202A.estore',
      'generatedLog202B.estore',
    ]);
    expect(
      generatedChoiceLogs(201, (n) => n, episodes: d.episodesOf('s2')),
      isEmpty,
    );
    final roots = s2.extraRoots();
    expect(
      roots,
      containsAll(['dialog_system_settings.dss', 'LanguageLookup.llm']),
    );
    expect(roots, contains('skM1_jesse201_skinA.d3dtx'));
    expect(roots, contains('skM1_jesse201_clothesF.d3dtx'));
    // The recap's armour (PlayerChoice_SetArmor) and the iron chestplate.
    expect(roots, contains('skM1_jesse201MagnusArmor_clothes.d3dtx'));
    expect(roots, contains('skM1_jesse201_clothesAIronChestplate.d3dtx'));
    // The episode select's tile and panel pictures, plain and per Jesse.
    expect(roots, contains('ui_carouselElementEpisode_imageEpisode2.d3dtx'));
    expect(roots, contains('ui_carouselDisplay_imageEpisode1_jesse12.d3dtx'));
    expect(roots.where((r) => r.contains('_carousel')), hasLength(130));
    expect(roots.where((r) => r.endsWith('.d3dtx')), hasLength(36 + 130));
  });
}
