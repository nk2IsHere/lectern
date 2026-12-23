import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_vibrant_mod/mcsm_vibrant_mod.dart';
import 'package:test/test.dart';

/// The list of the look's pipeline states that the mod ships.
void main() {
  final states = VibrantStates.read('../..')!;
  const on = {FrameLooks.key: vibrantId};

  test('holds the scenes of both seasons', () {
    expect(states.statesFor(const {}), isNull);
    final (states: all, :scenes) = states.statesFor(on)!;
    expect(
      scenes.keys,
      containsAll([
        'adv_foresttreehouse',
        'adv_beacontown',
        'adv_templehub204',
      ]),
    );
    for (final places in scenes.values) {
      expect(places.every((i) => i >= 0 && i < all.length), isTrue);
    }
  });

  test('its programs are among the sources of the app', () {
    const folders = [
      'shaders',
      '../../../../packages/mcsm_look_scene/shaders/effects',
      '../../../../packages/mcsm_look_scene/shaders/frame',
    ];
    final sources = <String, String?>{};
    for (final s in states.statesFor(on)!.states) {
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
    Set<String> pixels(Map<String, Object?> prefs) {
      final (states: all, :scenes) = states.statesFor({...on, ...prefs})!;
      return {
        for (final i in PipelineStateList.order(scenes))
          '${all[i].pixel} ${all[i].constants}',
      };
    }

    bool has(Set<String> of, String part) => of.any((p) => p.contains(part));
    final own = pixels(const {});
    expect(has(own, 'BOUNCE'), isTrue);
    expect(has(own, 'mesh_lit.AIR'), isTrue);
    expect(has(own, 'mirror_trace'), isTrue);
    expect(has(pixels(const {vibrantBounceKey: 'off'}), 'BOUNCE'), isFalse);
    expect(has(pixels(const {vibrantShaftsKey: 'off'}), 'AIR'), isFalse);
    expect(
      has(pixels(const {vibrantReflectionsKey: 'off'}), 'mirror_trace'),
      isFalse,
    );
    // High reflections change the constants alone.
    final long = pixels(const {vibrantReflectionsKey: 'high'});
    expect(long, hasLength(own.length));
    expect(has(own, 'mirror_trace.frag [32.0]'), isTrue);
    expect(has(long, 'mirror_trace.frag [64.0]'), isTrue);
    expect(has(long, 'mirror_trace.frag [32.0]'), isFalse);
  });
}
