@Tags(['slicedata'])
library;

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// The option Quick Cuts on the converted chores of both seasons.
void main() {
  const slices = [
    'ep101_male', 'ep102_male', 'ep103_male', 'ep104_male', 'ep105_male', //
    'ep106_male', 'ep107_male', 'ep108_male', 'ep201_male', 'ep202_male',
    'ep203_male', 'ep204_male', 'ep205_male',
  ];
  String slice(String name) =>
      convertedSlice(name, season: name.startsWith('ep1') ? 's1' : 's2');

  // A switch that stays away from its cut, or a value that the track has
  // nowhere, shows for seconds. A character stood at the end of his way for
  // the whole shot in that way.
  test(
    'a chore is the same with quick cuts except just after its cuts',
    () {
      final found = <String>[];
      var changed = 0;
      for (final name in slices) {
        if (!SliceOverlays.playable(slice(name))) continue;
        final files = [...sliceFiles(slice(name), 'json/chore')]
          ..sort((a, b) => a.path.compareTo(b.path));
        // Each eighth chore has some hundred cuts of every episode.
        for (var i = 0; i < files.length; i += 8) {
          final had = ChoreData.load(files[i], fixes: true);
          final has = ChoreData.load(files[i], fixes: true, quickCuts: true);
          changed += _differences(had, has, files[i].baseName, found);
        }
      }
      expect(changed, greaterThan(500));
      expect(found, isEmpty);
    },
    skip: slices.any((s) => SliceOverlays.playable(slice(s)))
        ? false
        : 'no slice',
  );
}

/// Writes to [found] where the tracks of [game] and [quick] differ for longer than
/// a switch moves. Returns the number of tracks that differ at all.
int _differences(
  ChoreData game,
  ChoreData quick,
  String name,
  List<String> found,
) {
  var changed = 0;
  for (final (i, r) in game.resources.indexed) {
    final q = quick.resources[i];
    for (final (a, b) in [
      for (final e in r.controls.entries) (e.value, q.controls[e.key]!),
      if (r.targetedBlocking case final t?) (t, q.targetedBlocking!),
    ]) {
      final had = [for (final k in a.values.keys) k.time];
      final has = [for (final k in b.values.keys) k.time];
      if ('$had' == '$has') continue;
      changed++;
      // Between two keys of either track none of them switches.
      final times = <double>{...had, ...has}.toList()..sort();
      times
        ..insert(0, times.first - 60)
        ..add(times.last + 60);
      for (var k = 1; k < times.length; k++) {
        final from = times[k - 1], to = times[k];
        if (to - from < cutReach + 1e-3) continue;
        final x = _at(a, (from + to) / 2), y = _at(b, (from + to) / 2);
        if (_alike(a, x, y, r.resLength)) continue;
        found.add('$name #$i ${r.name} ${a.name} $from..$to: $x, $y');
      }
    }
    if (r.embeddedChore case final e?) {
      changed += _differences(e, q.embeddedChore!, '$name > ${e.name}', found);
    }
  }
  return changed;
}

Object? _at(Control c, double t) => c.floats?.evalFloat(t) ?? c.values.step(t);

/// Whether [a] and [b] are the same value of the track [c]. The slope of a fade
/// or of a clip's clock changes a little when it starts earlier, at the cut. The
/// clip has the length [length].
bool _alike(Control c, Object? a, Object? b, double length) => switch ((a, b)) {
  (final double x, final double y) when c.name == 'Time' =>
    (x - y).abs() * length < cutReach,
  (final double x, final double y) => (x - y).abs() < 0.13,
  (final Trs x, final Trs y) =>
    '${x.translation} ${x.rotation}' == '${y.translation} ${y.rotation}',
  _ => '$a' == '$b',
};
