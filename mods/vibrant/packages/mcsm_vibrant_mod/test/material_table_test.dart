import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';

void main() {
  final shipped = MaterialTable.read(
    File('../../look/materials.yml').readAsStringSync(),
  );

  test('a mesh of its own name is a lamp and its white texture is none', () {
    final table = MaterialTable.read(
      File('../../look/materials.yml').readAsStringSync(),
    );
    final beam = table.lampOfMesh('obj_coneWitherstormA')!;
    expect(beam.beam, isTrue);
    expect(table.lampOfMesh('obj_logical_sunBeam'), isNull);
    expect(table.ofTexture('color_FFFFFF').lamp, isNull);
  });

  test('the first entry that matches takes a texture', () {
    final t = MaterialTable.read('''
fallback: {roughness: 0.9, relief: 0.5}
materials:
  - {match: [tile_ironOre*], roughness: 0.6}
  - {match: [tile_iron*, '*Metal'], metalness: 1}
''');
    expect(t.ofTexture('tile_ironOre').brightRoughness, 0.6);
    expect(t.ofTexture('tile_ironOre').metalness, 0);
    final iron = t.ofTexture('tile_ironA');
    expect((iron.metalness, iron.darkRoughness, iron.relief), (1, 0.9, 0.5));
    expect(t.ofTexture('obj_doorMetal').metalness, 1);
    expect(t.ofTexture('obj_doorMetalB').listed, isFalse);
  });

  test('a wrong value gives its place', () {
    for (final (yaml, text) in [
      ('materials: []', 'no fallback'),
      ('{fallback: {roughness: 1}, materials: 1}', 'materials is not a list'),
      ('{fallback: {roughness: 1}, materials: [{relief: 1}]}', 'entry 1'),
      (
        '{fallback: {roughness: 1}, materials: [{match: [a], rough: 1}]}',
        'rough of entry 1',
      ),
      ('{fallback: {roughness: [1]}, materials: []}', 'roughness of fallback'),
      (
        '{fallback: {roughness: 1, relief: high}, materials: []}',
        'relief of fallback',
      ),
      (
        '{fallback: {roughness: 1}, materials: [{match: [a], water: {deep: x}}]}',
        'water.deep of entry 1',
      ),
      (
        '{fallback: {roughness: 1}, materials: [{match: [a], water: {foam: 1}}]}',
        'water.foam of entry 1',
      ),
    ]) {
      expect(
        () => MaterialTable.read(yaml),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains(text),
          ),
        ),
        reason: yaml,
      );
    }
  });

  test('the shipped table knows the blocks of the sets', () {
    for (final metal in ['tile_ironA', 'tile_goldSorenCourtyardB']) {
      final values = shipped.ofTexture(metal);
      // The reflected sky is too plain to carry a full metal.
      expect(values.metalness, inInclusiveRange(0.3, 0.5), reason: metal);
      expect(values.brightRoughness, lessThan(0.45), reason: metal);
    }
    expect(shipped.ofTexture('tile_quartz').brightRoughness, lessThan(0.45));
    expect(shipped.ofTexture('tile_leavesBirch').subsurface, greaterThan(0.2));
    expect(shipped.ofTexture('tile_glassWhiteB').listed, isTrue);
    expect(shipped.ofTexture('obj_skydomeSunset').glows, isFalse);
  });

  test('flowing water shows its streaks and still water does not', () {
    for (final (name, streams) in [
      ('fx_waterFlow', true),
      ('tile_waterFlowA', true),
      ('fx_waterStill01', false),
      ('tile_waterA', false),
    ]) {
      final values = shipped.ofTexture(name).water!;
      expect(values.streams, streams, reason: name);
      expect(values.depth, 6, reason: name);
    }
  });

  test('the water surfaces of the game have the look of water', () {
    for (final water in [
      'fx_waterStill_greyscale',
      'fx_waterStillTeal01',
      'tile_waterOcean',
    ]) {
      final values = shipped.ofTexture(water).water!;
      expect(values.texture, 0, reason: water);
      expect(values.depth, greaterThan(1), reason: water);
    }
    expect(shipped.ofTexture('obj_waterLilyA').water, isNull);
  });

  test('the lamps of the sets light their surroundings', () {
    for (final lamp in [
      'tile_stoneGlowOnA',
      'obj_lampRedstoneOn',
      'obj_torchA',
      'obj_endRodA',
      'fx_mcLavaStill08',
      'tile_seaLanternSorenCourtyardA',
    ]) {
      final light = shipped.ofTexture(lamp).lamp!;
      expect(light.strength, inInclusiveRange(1, 6), reason: lamp);
      expect(light.reach, inInclusiveRange(4, 12), reason: lamp);
    }
    final gold = shipped.ofTexture('tile_stoneGlowOnA').lamp!.colour;
    expect(gold[0], greaterThan(gold[1]));
    expect(gold[1], greaterThan(gold[2]));
    for (final other in [
      'obj_lampRedstoneOff',
      'tile_stoneGlowA',
      'obj_bannerTorchA',
      'tile_stoneBrick',
    ]) {
      expect(shipped.ofTexture(other).lamp, isNull, reason: other);
    }
  });

  test('a card and a beam that fake a light give one', () {
    final card = shipped.ofTexture('tile_glowArmorStandOrderHallA');
    expect(card.steps, inInclusiveRange(4, 64));
    expect(card.emissive, greaterThan(0));
    expect(card.lamp!.always, isTrue);
    expect(card.lamp!.at, inInclusiveRange(0, 0.5));
    final beam = shipped.ofTexture('fx_mcBeamBeaconInner');
    expect((beam.steps, beam.hidden), (0, false));
    expect((beam.lamp!.always, beam.lamp!.at), (false, null));
    expect((beam.lamp!.beam, beam.lamp!.glow), (true, false));
    final t = MaterialTable.read('''
fallback: {roughness: 0.9}
materials:
  - {match: [fx_card], light: shipped, hidden: true}
''');
    expect(t.ofTexture('fx_card').hidden, isTrue);
  });

  test('things that the story makes glow follow its glow', () {
    for (final thing in [
      'fx_glowWhite',
      'obj_medallionOrderGlowRed',
      'obj_gauntletPrismarine',
      'obj_gauntletGold',
      'skM0_guardian',
      'skM1_prismarineSoldier_skin',
      'skM1_ironGolemMagma',
    ]) {
      final lamp = shipped.ofTexture(thing).lamp!;
      expect((lamp.glow, lamp.beam), (true, false), reason: thing);
      expect(lamp.reach, lessThanOrEqualTo(5), reason: thing);
    }
    expect(shipped.ofTexture('obj_medallionOrder').lamp, isNull);
    expect(shipped.ofTexture('obj_portalNetherEffect').lamp!.glow, isFalse);
  });

  test('the texels of an atlas compare with those around them', () {
    expect(
      shipped.ofTexture('env_beaconTown_meshesGHousesAtlas').mixed,
      isTrue,
    );
    expect(
      shipped.ofTexture('env_seaTempleInteriorCenter_meshesGAAtlas').mixed,
      isTrue,
    );
    expect(shipped.ofTexture('tile_stoneBrick').mixed, isFalse);
  });

  test('the panes of the sets are glass', () {
    for (final pane in [
      'tile_windowsPurpleVillagePyramidBeacon105_alp',
      'tile_windowsOrderHallTreasureRoomA',
      'tile_glassStainedTealRival',
    ]) {
      final glass = shipped.ofTexture(pane).glass!;
      expect(glass.reflectance, inInclusiveRange(0.05, 0.25), reason: pane);
      expect(glass.refraction, inInclusiveRange(1, 8), reason: pane);
    }
  });

  test('a lamp painted on a sign gives no light', () {
    for (final sign in [
      'obj_decorationsFoundingDayAMeshAtlas',
      'obj_bannerFoundingDayI_torch',
      'obj_paintingsPrisonA',
      'obj_signA',
    ]) {
      final values = shipped.ofTexture(sign);
      expect(values.emissive, 0, reason: sign);
      expect(values.glows, isFalse, reason: sign);
    }
  });

  test('only light sources emit', () {
    for (final lamp in [
      'obj_lampRedstoneOn',
      'obj_torchGrassOverhangA',
      'tile_stoneGlowOnA',
      'tile_seaLanternSorenCourtyardA',
      'fx_lavaFlow08',
    ]) {
      expect(shipped.ofTexture(lamp).emissive, greaterThan(1), reason: lamp);
    }
    for (final block in [
      'tile_sandTownFair',
      'tile_quartz',
      'obj_bannerFoundingDayI_torch',
      'obj_torchRedstoneUnderRomeoChallOff',
      'obj_fireworkStarBlue201',
      'tile_goldA',
    ]) {
      expect(shipped.ofTexture(block).emissive, 0, reason: block);
    }
  });

  test('a mood without a sun keeps the baked light', () {
    // The moods of the shipped scenes change with the taste of who edits them.
    String read(String f) => f == 'scenes.yml'
        ? 'adv_lamps: {mood: lamp_room}\nadv_dusk: {mood: evening_forest}'
        : File('../../look/$f').readAsStringSync();
    BakedSceneLight? of(String scene) =>
        bakedSceneLight(VibrantValues.read(read, scene, displayValues: true));
    expect(of('adv_withoutAMood'), isNull);
    expect(of('adv_lamps')!.lampHue, isNegative);
    final light = of('adv_dusk')!;
    expect(light.sun.first, greaterThan(light.zenith.first));
    expect(light.toward, isNull);
    expect(light.cells, 16);
    expect(light.bounce, inInclusiveRange(0, 1));
  });
}
