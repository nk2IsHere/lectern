// The body of an enemy, which shows its steps and its turns on the agent. A
// person walks by clips, and an animal with many legs has poses of its own.
import 'package:lectern_mod/game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'body.dart';
import 'foe.dart';
import 'gait.dart';
import 'impact.dart' show SoundPick;
import 'target.dart' show FoeView;

/// The body of one enemy.
abstract class FoeBody {
  bool get isOn;

  /// The way in the world in which the agent stands, and the one in which the
  /// enemy looks and strikes.
  double get yaw;
  double get faces;

  /// The place of the agent off the feet of the enemy, in metres.
  double get offX => 0;
  double get offY => 0;
  double get offZ => 0;

  /// The sounds of its steps and leaps in this frame and their loudness, for the
  /// fight to play.
  List<SoundPick>? says;
  double loud = 1;

  /// Whether its poses show a hit, a stumble and the death, so that no clip of
  /// the game does.
  bool get isOwn => false;

  /// Puts its layers on the agent.
  void start(Game game);

  /// Reads the clips again after a restore.
  void restored(Game game);

  /// Takes the layers off. They fade out over [seconds].
  void stop(double seconds);

  /// Stands at once, looking along [yaw].
  void stand(double yaw);

  /// Goes on by [dt] seconds. The enemy looks along [look] and wants to go at
  /// the speed [wants]. It fights the one of [v].
  void update(double dt, double look, double wants, FoeView v);

  /// Sets the pose for the place at which the enemy stands now.
  void pose() {}

  /// A hit struck it along [dx], [dz] with the strength [part] of a whole one.
  void struck(double dx, double dz, double part) {}

  void snapWrite(SnapWriter w);
  void snapRead(SnapReader r);
}

/// The body of a person, which walks by the clips of its values.
final class WalkingBody extends FoeBody {
  WalkingBody(this._foe) : gait = Gait(_foe.values.steps) {
    _layers = BodyLayers(gait, stances: [?_foe.leap?.low]);
  }
  final Foe _foe;
  final Gait gait;
  late final BodyLayers _layers;

  @override
  bool get isOn => _layers.isOn;
  @override
  double get yaw => _layers.yaw;
  @override
  double get faces => gait.trunk;

  // alloc-cold: once per fight
  @override
  void start(Game game) => _layers.start(game, _foe.agent);

  // alloc-cold: once per restore
  @override
  void restored(Game game) => _layers.restored(game, _foe.agent);

  @override
  void stop(double seconds) => _layers.stop(seconds);

  @override
  void stand(double yaw) => gait.stand(yaw);

  @override
  void update(double dt, double look, double wants, FoeView v) {
    gait.update(dt, _foe.vx, _foe.vz, look, look, wants: wants);
    _layers.apply();
  }

  @override
  void snapWrite(SnapWriter w) {
    gait.snapWrite(w);
    _layers.snapWrite(w);
  }

  @override
  void snapRead(SnapReader r) {
    gait.snapRead(r);
    _layers.snapRead(r);
  }
}
