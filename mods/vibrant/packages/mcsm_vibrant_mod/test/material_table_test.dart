import 'dart:io';

import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';

void main() {
  final shipped = MaterialTable.read(
    File('../../look/materials.yml').readAsStringSync(),
  );

  test('the first entry that matches takes a texture', () {
    final t = MaterialTable.read('''
fallback: {roughness: 0.9, relief: 0.5}
materials:
  - {match: [tile_ironOre*], roughness: 0.6}
  - {match: [tile_iron*, '*Metal'], metalness: 1}
''');
    expect(t.ofTexture('tile_ironOre').roughness, 0.6);
    expect(t.ofTexture('tile_ironOre').metalness, 0);
    final iron = t.ofTexture('tile_ironA');
    expect((iron.metalness, iron.roughness, iron.relief), (1, 0.9, 0.5));
    expect(t.ofTexture('obj_doorMetal').metalness, 1);
    expect(t.ofTexture('obj_doorMetalB').listed, isFalse);
  });

  test('a wrong value gives its place', () {
    for (final (yaml, text) in [
      ('materials: 1', 'materials is not a list'),
      ('materials: [{metalness: 1}]', 'entry 1'),
      ('materials: [{match: [a], rough: 1}]', 'rough of entry 1'),
      ('{fallback: {relief: high}, materials: []}', 'relief of fallback'),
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
    expect(shipped.ofTexture('tile_ironA').metalness, greaterThan(0.8));
    expect(
      shipped.ofTexture('tile_goldSorenCourtyardB').metalness,
      greaterThan(0.5),
    );
    expect(shipped.ofTexture('tile_quartz').roughness, lessThan(0.3));
    expect(shipped.ofTexture('tile_leavesBirch').subsurface, greaterThan(0.5));
    expect(shipped.ofTexture('tile_glassWhiteB').listed, isTrue);
    expect(shipped.ofTexture('env_beaconTown_meshesGHousesAtlas').split, true);
    expect(shipped.ofTexture('obj_skydomeSunset').glows, isFalse);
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
}
