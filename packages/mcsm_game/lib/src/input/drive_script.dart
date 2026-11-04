// A comparison run's drive script: the game's own Lua run at conditions
// (free walk's paths and uses, a struggle's presses), the same entries the
// oracle's reference runs after each of its frames, so both take the same
// branch on the same frames (areas/s2.md "Episode 201"). Never in play:
// only a run start's `drive` sets it.
import '../session/session.dart';

/// One step: once [at] (a Lua expression) is true after a frame, [run]
/// (Lua code) runs then, before the next frame.
class DriveStep {
  DriveStep(this.at, this.run);
  final String at;
  final String run;
}

/// A run start's `drive`: a list of `{"at": <expr>, "do": <code>}`, taken
/// in order on the main state.
class DriveScript {
  DriveScript(this.steps);

  factory DriveScript.fromJson(Object? json) => DriveScript([
    for (final s in (json! as List).cast<Map>())
      DriveStep('${s['at'] ?? 'true'}', '${s['do'] ?? ''}'),
  ]);

  final List<DriveStep> steps;

  /// The next step's index.
  int next = 0;

  /// After a frame: the next step, if its condition holds now.
  void afterTick(GameSession g) {
    if (next >= steps.length) return;
    final s = steps[next];
    final r = g.lua.sm.doString('return tostring(${s.at})');
    if (r.isEmpty || r.first != 'true') return;
    next++;
    g.lua.sm.doString(s.run);
    g.log('drive: step $next (${s.at})');
  }
}
