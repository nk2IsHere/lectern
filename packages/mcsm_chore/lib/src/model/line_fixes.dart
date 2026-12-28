// The rule of the mod Original Game Fixes for the voice lines of a chore. A
// chore is timed for the recordings of one Jesse, and the other Jesse has
// recordings of other lengths.
import 'dart:math' as math;

import 'curve.dart';
import 'model.dart';

/// The most of a recording, in seconds, that plays on after its line went
/// silent. The game cuts a longer rest off.
const cutRest = 0.5;

/// The longest time, in seconds, for which a line that is given its whole
/// recording goes on under the line after it or after the end of its chore.
const lineOverlap = 0.8;

/// The time in which a line that has to stop before its end fades out.
const _fade = 0.15;

/// The largest difference between a line's time in the chore and the length of
/// the recording that the chore was timed for, when all of it was meant to
/// play.
const _whole = 0.1;

// alloc-cold: a chore's load with the mod.
/// Gives each line of [chore] and of the chores that it embeds the time of its
/// recording when the game would cut off more than [cutRest] of it and the
/// chore was timed for all of a shorter one
/// (docs/quirks/Q-voice-male-lines-cut-at-block-end.md). [recording] returns
/// the length of the recording of a line by the name of its resource, null for
/// a line without words. Returns the number of lines.
int giveLinesTheirRecordings(
  ChoreData chore,
  double? Function(String nameCrc) recording,
) {
  var fitted = 0;
  final speakers = <int, String>{
    for (final a in chore.agents)
      for (final i in a.resources) i: a.name.toLowerCase(),
  };
  for (final (i, r) in chore.resources.indexed) {
    if (r.embeddedChore case final e?) {
      fitted += giveLinesTheirRecordings(e, recording);
    }
    if (!_spoken(r) || r.blocks.length != 1) continue;
    final (from, to) = r.blocks.first;
    if (from >= chore.length || to - from < r.resLength - _whole) continue;
    final time = r.controls['Time'], weight = r.controls['contribution'];
    if (time == null || weight == null || !_runsOnce(time, from, to)) continue;
    final silent = _silentFrom(weight);
    if (silent == null || (silent - to).abs() > 1e-3) continue;
    final length = recording(r.nameCrc);
    if (length == null || length - (to - from) <= cutRest) continue;
    var end = from + length;
    for (final (k, next) in chore.resources.indexed) {
      if (k == i || !_spoken(next) || next.blocks.isEmpty) continue;
      final at = next.blocks.first.$1;
      if (at < to - _whole || at <= from) continue;
      end = math.min(end, speakers[k] == speakers[i] ? at : at + lineOverlap);
    }
    if (end - to < _whole) continue;
    final by = end - to, whole = (end - from - length).abs() < 1e-6;
    chore.resources[i] = r.withSound(
      playsOut: true,
      length: length,
      blocks: [(from, end)],
      controls: {
        ...r.controls,
        'Time': time.withKeys([
          time.values.keys.first,
          Key(from + length, 1.0, time.values.tangentAt(1)),
        ]),
        'contribution': weight.withKeys([
          for (var k = 0; k < weight.values.length; k++)
            if (weight.values.timeAt(k) < to - _whole)
              weight.values.keys.elementAt(k)
            else if (whole || weight.values.valueAt(k) == 0)
              Key(
                weight.values.timeAt(k) + by,
                weight.values.valueAt(k),
                weight.values.tangentAt(k),
              )
            else
              Key(end - _fade, weight.values.valueAt(k), 2),
        ]),
      },
    );
    fitted++;
  }
  return fitted;
}

bool _spoken(ResourceData r) =>
    r.enabled && r.kind == ResourceKind.languageRes && r.blocks.isNotEmpty;

/// Whether [time] plays a recording once from [from] to [to].
bool _runsOnce(Control time, double from, double to) {
  final c = time.floats;
  return c != null &&
      c.length == 2 &&
      c.valueAt(0) == 0 &&
      c.valueAt(1) == 1 &&
      (c.timeAt(0) - from).abs() < 1e-3 &&
      (c.timeAt(1) - to).abs() < 1e-3;
}

/// The time at which [weight] falls to 0 for good, or null.
double? _silentFrom(Control weight) {
  final c = weight.floats;
  if (c == null || c.length < 2) return null;
  final last = c.length - 1;
  if (c.valueAt(last) != 0 || c.valueAt(last - 1) <= 0) return null;
  return c.timeAt(last);
}
