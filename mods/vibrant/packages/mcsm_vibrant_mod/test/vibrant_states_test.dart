import 'dart:convert';
import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';

/// The list of the look's pipeline states that the mod ships.
void main() {
  final list = PipelineStateList.fromJson(
    (jsonDecode(File('../../look/states.json').readAsStringSync()) as Map)
        .cast(),
  );
  List<PipelineState> all([int reflections = 1]) =>
      list.statesWith(reflections);

  test('holds the scenes of both seasons', () {
    expect(list.switches.toSet(), VibrantPlayer.switches.toSet());
    final scenes = list.scenesFor((_) => false)!;
    expect(
      scenes.keys,
      containsAll([
        'adv_foresttreehouse',
        'adv_beacontown',
        'adv_templehub204',
      ]),
    );
    for (final places in scenes.values) {
      expect(places.every((i) => i >= 0 && i < list.states.length), isTrue);
    }
  });

  test('its programs are among the sources of the app', () {
    const folders = [
      'shaders',
      '../../../../packages/mcsm_look_scene/shaders/effects',
      '../../../../packages/mcsm_look_scene/shaders/frame',
    ];
    final sources = <String, String?>{};
    for (final s in list.states) {
      for (final id in [s.vertex, s.pixel]) {
        final dot = id.indexOf('.');
        final file =
            '${id.substring(0, dot)}${id.substring(id.lastIndexOf('.'))}';
        final text = sources[file] ??= [
          for (final f in folders)
            if (File('$f/$file') case final f when f.existsSync())
              f.readAsStringSync(),
        ].firstOrNull;
        expect(text, isNotNull, reason: id);
        for (final m in RegExp(r'\.([A-Z]\w*?)_\d+(?=\.)').allMatches(id)) {
          expect(text, contains('// static ${m[1]}'), reason: id);
        }
      }
    }
  });

  test('each option has scenes of its own', () {
    Set<String> pixels({String? off, int reflections = 1}) {
      final scenes = list.scenesFor((o) => o == off)!;
      final states = all(reflections);
      return {
        for (final i in PipelineStateList.order(scenes))
          '${states[i].pixel} ${states[i].constants}',
      };
    }

    bool has(Set<String> of, String part) => of.any((p) => p.contains(part));
    final own = pixels();
    expect(has(own, 'BOUNCE'), isTrue);
    expect(has(own, 'mesh_lit.AIR'), isTrue);
    expect(has(own, 'mirror_trace'), isTrue);
    expect(has(pixels(off: vibrantBounceKey), 'BOUNCE'), isFalse);
    expect(has(pixels(off: vibrantShaftsKey), 'AIR'), isFalse);
    expect(has(pixels(off: vibrantReflectionsKey), 'mirror_trace'), isFalse);
    // High reflections change the constants alone.
    final long = pixels(reflections: 2);
    expect(long, hasLength(own.length));
    expect(has(own, 'mirror_trace.frag [32.0]'), isTrue);
    expect(has(long, 'mirror_trace.frag [64.0]'), isTrue);
    expect(has(long, 'mirror_trace.frag [32.0]'), isFalse);
  });
}
