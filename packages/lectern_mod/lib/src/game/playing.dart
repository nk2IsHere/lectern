part of 'game.dart';

/// Something that plays on the game's figures: a chore, which is a scene of
/// the game, or a clip, a turn or a pose that the mod put on a body.
///
/// The mod changes its values at any time. Lectern takes them over before the
/// game goes on.
base class Playing {
  Playing._(this._link, this._id, this._use) : _row = _id * playWords;

  final GameLink _link;
  final int _id, _use, _row;

  Float64List get _facts => _link._playing.floats;

  /// Whether the row still belongs to it. Lectern gives the row of one that is
  /// over to another one some frames later.
  bool get _isMine => _link._playing.ints[_row + playUse] == _use;
  int get _flags =>
      _isMine ? _link._playing.ints[_row + playFlags] : playFinished;

  /// Whether it plays now.
  bool get isActive => _flags & playActive != 0;

  /// Whether it is over.
  bool get isFinished => _flags & playFinished != 0;

  double _get(int word) => _isMine ? _facts[_row + word] : 0;

  void _set(int word, double value) {
    if (!_isMine) return;
    _facts[_row + word] = value;
    final ints = _link._playing.ints, was = ints[_row + playChanged];
    ints[_row + playChanged] = was | 1 << word;
    if (was == 0) _link._changed(changedPlaying, _id);
  }

  /// The seconds from its beginning.
  double get time => _get(playTime);
  set time(double value) => _set(playTime, value);
  double get length => _get(playLength);

  /// The factor of its speed.
  double get speed => _get(playSpeed);
  set speed(double value) => _set(playSpeed, value);

  /// The share with which it covers what plays below it.
  double get weight => _get(playWeight);
  set weight(double value) => _set(playWeight, value);

  /// The factor of its sounds.
  double get volume => _get(playVolume);
  set volume(double value) => _set(playVolume, value);

  void _end(GameOrder order, double a, double b) => _link
    .._order(order, 4)
    .._int(_id)
    .._int(_use)
    .._double(a)
    .._double(b);

  /// Goes to the weight [to] in [seconds].
  void fadeTo(double to, double seconds) => _end(GameOrder.fadeTo, to, seconds);

  /// Fades out in [seconds] and ends.
  void fadeOut(double seconds) => _end(GameOrder.fadeOut, seconds, 0);

  /// Ends at once.
  void end() => _end(GameOrder.end, 0, 0);

  /// Lets go of a clip, a turn or a pose, which plays on and fades out in
  /// [seconds].
  void letGo(double seconds) => _end(GameOrder.letGo, seconds, 0);
}

/// The parts of a body.
enum BodyPart { upper, upperAndLegs }

/// A chore that plays.
final class Chore extends Playing {
  Chore._(super._link, super._id, super._use) : super._();

  /// Lets it begin anew at its end, or not.
  void loops(bool on) => _end(GameOrder.loops, on ? 1 : 0, 0);

  /// Lets it reach only a [part] of the body of [agent] and not its place.
  void onPart(Agent agent, BodyPart part) => _link
    .._order(GameOrder.onPart, 4)
    .._int(_id)
    .._int(_use)
    .._int(agent.id)
    .._int(part.index);
}

/// The groups of the bones of a figure.
enum BoneGroup { root, legs, trunk }

/// A clip on a body whose time and weight the mod gives.
final class Clip extends Playing {
  Clip._(super._link, super._id, super._use, {required this.isFound})
    : super._();

  /// Whether the game has the clip. One that it lacks plays nothing.
  final bool isFound;
}

/// A turn of some joints on top of what plays on a body.
final class JointTurn extends Playing {
  JointTurn._(super._link, super._id, super._use, this._turn) : super._();
  final int _turn;

  void _put(int word, double value) {
    final at = _turn * turnWords, block = _link._turns;
    block.floats[at + word] = value;
    if (block.ints[at + turnChanged] != 0) return;
    block.ints[at + turnChanged] = 1;
    _link._changed(changedTurn, _turn);
  }

  /// The angle in radians, of which each joint takes its share.
  double get angle => _link._turns.floats[_turn * turnWords + turnAngle];
  set angle(double value) => _put(turnAngle, value);

  /// The unit axis in the frame of each joint.
  void axis(double x, double y, double z) {
    _put(turnX, x);
    _put(turnY, y);
    _put(turnZ, z);
  }
}

/// A pose of some joints over what plays on a body.
final class JointPose extends Playing {
  JointPose._(super._link, super._id, super._use, this._pose, this.count)
    : super._();
  final int _pose;

  /// The number of its joints.
  final int count;

  /// The turn of the joint [i] in the frame of its parent.
  void setTurn(int i, double x, double y, double z, double w) {
    final block = _link._poses, at = _pose + poseWords * (i + 1);
    block.floats
      ..[at] = x
      ..[at + 1] = y
      ..[at + 2] = z
      ..[at + 3] = w;
    if (block.ints[_pose] != 0) return;
    block.ints[_pose] = 1;
    _link._changed(changedPose, _pose);
  }
}

/// The way of the root joint of a clip, in even steps over its length.
final class ClipPath {
  ClipPath._(this.length, this._values);

  /// The length of the clip in seconds.
  final double length;
  final Float64List _values;

  /// The number of the samples.
  int get count => _values.length ~/ 7;

  /// Writes the sample [i] into [out] as x, y, z and x, y, z, w.
  void at(int i, Float64List out) => out.setRange(0, 7, _values, 7 * i);
}
