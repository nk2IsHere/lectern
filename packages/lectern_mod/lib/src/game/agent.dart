part of 'game.dart';

/// A value of an agent by its name in the game, such as
/// `Render Constant Alpha`. Keep it in a final variable.
final class Property {
  const Property(this.name);
  final String name;
}

/// A value of an agent that Lectern reads before each frame.
final class Watched {
  Watched._(this._link, this._row, this.agent, this.property);
  final GameLink _link;
  final int _row;
  final Agent agent;
  final Property property;

  int get _kind => _link._values.ints[_row + valueKind];

  /// The number, or null for another value or none.
  double? get number => _kind == valueIsNumber ? _at : null;

  /// The value as a bool, or null for another value or none.
  bool? get flag => _kind == valueIsFlag ? _at != 0 : null;

  /// The number, or [otherwise]. It makes no garbage.
  double or(double otherwise) => _kind == valueIsNumber ? _at : otherwise;

  double get _at => _link._values.floats[_row + valueNumber];
}

/// A figure, a thing, a light or a camera of the game.
///
/// The facts are those that Lectern filled last: before each call of the mod
/// for a watched agent and at a request for the others. An order such as
/// [place] changes the game and not the facts, until [Game.refresh].
final class Agent {
  Agent._(this._link, this.id, this.name) : _row = id * agentWords;

  final GameLink _link;
  final int id;
  final int _row;

  /// The name that the game's scripts use.
  final String name;
  late final String nameLower = name.toLowerCase();

  Float64List get _facts => _link._agents.floats;
  int get _flags => _link._agents.ints[_row + agentFlags];

  /// Whether it is an agent of [game], for a test with several of them.
  bool isOf(Game game) => identical(_link, game._link);

  /// Whether the game still has it.
  bool get exists => _flags & agentExists != 0;

  /// Whether the scripts of the game hide it.
  bool get isHidden => _flags & agentHidden != 0;

  /// Whether the frame has it. [Game.readShown] reads it.
  bool get isShown => _flags & agentShown != 0;

  /// The place in the world.
  double get x => _facts[_row];
  double get y => _facts[_row + 1];
  double get z => _facts[_row + 2];

  /// Writes the place and the turn in the world into [out] as x, y, z and x, y,
  /// z, w.
  void worldInto(Float64List out, [int at = 0]) =>
      out.setRange(at, at + 7, _facts, _row + agentWorld);

  /// The same against [parent].
  void localInto(Float64List out, [int at = 0]) =>
      out.setRange(at, at + 7, _facts, _row + agentLocal);

  /// The speed of its scene, 0 while the game is paused.
  double get sceneSpeed => _facts[_row + agentSceneSpeed];

  /// The agent that holds this one, or null.
  Agent? get parent => _link._known(_link._agents.ints[_row + agentParent]);

  bool _isWatched = false, _isWatchedAtEnd = false;

  /// Lets Lectern fill the facts before each call of the mod. Before
  /// [Game.shown] it does so for one that is watched [atEnd] alone, as the
  /// others are read there seldom.
  void watch({bool atEnd = false}) {
    if (_isWatched && (_isWatchedAtEnd || !atEnd)) return;
    _isWatched = true;
    _isWatchedAtEnd |= atEnd;
    _link._give
      ..begin()
      ..integer(id)
      ..flag(atEnd);
    _link._request(GameRequest.watch);
  }

  /// Fills the facts now.
  void read() {
    _link._give
      ..begin()
      ..integer(id);
    _link._request(GameRequest.readAgent);
  }

  // alloc-cold: some times in a fight
  /// Lets Lectern read [property] before each call of the mod.
  Watched watchValue(Property property) {
    _link._give
      ..begin()
      ..integer(id)
      ..text(property.name);
    final row = _link._request(GameRequest.watchValue);
    return Watched._(_link, row * valueWords, this, property);
  }

  // alloc-cold: some times in a fight
  /// Reads [property] now. The answer is a number, a bool, a text, a list of
  /// these or null.
  Object? value(Property property) {
    _link._give
      ..begin()
      ..integer(id)
      ..text(property.name);
    _link._request(GameRequest.readValue);
    return _readValue(_link);
  }

  // alloc-cold: once per agent
  /// The agents that it holds.
  List<Agent> get children {
    _link._give
      ..begin()
      ..integer(id);
    final count = _link._request(GameRequest.children);
    return [for (var i = 0; i < count; i++) _link._readAgent()!];
  }

  // alloc-cold: once per agent
  /// The bone [joint] of its skeleton, or null without it.
  Bone? bone(String joint) {
    _link._give
      ..begin()
      ..integer(id)
      ..text(joint);
    final row = _link._request(GameRequest.bone);
    if (row < 0) return null;
    return Bone._(_link, row, this, _link._take.integer());
  }

  // alloc-cold: once per agent
  /// The joints of its skeleton, the root first, or none.
  List<Joint> get skeleton {
    _link._give
      ..begin()
      ..integer(id);
    final count = _link._request(GameRequest.skeleton), take = _link._take;
    return [
      for (var i = 0; i < count; i++)
        Joint._(take.text(), take.integer(), take.numbers()),
    ];
  }

  // alloc-cold: some times in a fight
  /// The file of its scene, such as `adv_beaconTown.scene`.
  String get scene {
    _link._give
      ..begin()
      ..integer(id);
    _link._request(GameRequest.sceneOf);
    return _link._take.text();
  }

  // alloc-cold: some times in a fight
  /// The texture that the scripts put on it, or its name.
  String get picture {
    _link._give
      ..begin()
      ..integer(id);
    _link._request(GameRequest.picture);
    return _link._take.text();
  }

  // The orders.

  /// Puts it at a place of the world with the turn [qx], [qy], [qz], [qw].
  void place(
    double x,
    double y,
    double z,
    double qx,
    double qy,
    double qz,
    double qw,
  ) => _placed(GameOrder.place, x, y, z, qx, qy, qz, qw);

  /// Puts it at a place against [parent].
  void placeLocal(
    double x,
    double y,
    double z,
    double qx,
    double qy,
    double qz,
    double qw,
  ) => _placed(GameOrder.placeLocal, x, y, z, qx, qy, qz, qw);

  void _placed(
    GameOrder order,
    double x,
    double y,
    double z,
    double qx,
    double qy,
    double qz,
    double qw,
  ) => _link
    .._order(order, 8)
    .._int(id)
    .._double(x)
    .._double(y)
    .._double(z)
    .._double(qx)
    .._double(qy)
    .._double(qz)
    .._double(qw);

  /// Sets [property] for as long as the mod runs, over the game's own value.
  void setNumber(Property property, double value) {
    final key = _link._text(property.name);
    _link
      .._order(GameOrder.setNumber, 3)
      .._int(id)
      .._int(key)
      .._double(value);
  }

  void setFlag(Property property, bool value) {
    final key = _link._text(property.name);
    _link
      .._order(GameOrder.setFlag, 3)
      .._int(id)
      .._int(key)
      .._int(value ? 1 : 0);
  }

  void setText(Property property, String value) {
    final key = _link._text(property.name), text = _link._text(value);
    _link
      .._order(GameOrder.setText, 3)
      .._int(id)
      .._int(key)
      .._int(text);
  }

  void setColour(
    Property property,
    double red,
    double green,
    double blue, [
    double alpha = 1,
  ]) {
    final key = _link._text(property.name);
    _link
      .._order(GameOrder.setColour, 6)
      .._int(id)
      .._int(key)
      .._double(red)
      .._double(green)
      .._double(blue)
      .._double(alpha);
  }

  void setVector(Property property, double x, double y, double z) {
    final key = _link._text(property.name);
    _link
      .._order(GameOrder.setVector, 5)
      .._int(id)
      .._int(key)
      .._double(x)
      .._double(y)
      .._double(z);
  }

  /// Gives [property] back to the game.
  void clear(Property property) {
    final key = _link._text(property.name);
    _link
      .._order(GameOrder.clear, 2)
      .._int(id)
      .._int(key);
  }

  /// Changes the game's own number [property], such as the health. The scripts
  /// of the game see it.
  void give(Property property, double value) {
    final key = _link._text(property.name);
    _link
      .._order(GameOrder.give, 4)
      .._int(id)
      .._int(key)
      .._int(valueIsNumber)
      .._double(value);
  }

  /// The same for a bool.
  void giveFlag(Property property, bool value) {
    final key = _link._text(property.name);
    _link
      .._order(GameOrder.give, 4)
      .._int(id)
      .._int(key)
      .._int(valueIsFlag)
      .._double(value ? 1 : 0);
  }

  /// Shows it or hides it.
  void show(bool on) => _flagged(GameOrder.show, on);

  /// Takes it and all that it holds out of the frame, or gives them back. A
  /// scene that shows it in each frame does not bring it back.
  void vanish(bool on) => _flagged(GameOrder.vanish, on);

  /// Keeps it where the mod places it, against the scenes of low priority
  /// that would move it, such as an idle in the middle of the scene.
  void keepPlace(bool on) => _flagged(GameOrder.keepPlace, on);

  void _flagged(GameOrder order, bool on) => _link
    .._order(order, 2)
    .._int(id)
    .._int(on ? 1 : 0);

  /// Lets the [share] of it and of all that it holds show, 1 for all of it.
  void fade(double share) => _link
    .._order(GameOrder.fade, 2)
    .._int(id)
    .._double(share);

  /// Lets the lights that reach [other] reach this one, and the light that comes
  /// back from the scene.
  void lightLike(Agent other) => _link
    .._order(GameOrder.lightLike, 2)
    .._int(id)
    .._int(other.id);

  /// Lets this light, which a script made, reach all that the lights in the scene
  /// of [figure] reach. It is off until the mod turns it on.
  void joinLights(Agent figure) => _link
    .._order(GameOrder.joinLights, 2)
    .._int(id)
    .._int(figure.id);

  /// Gives it the baked light [red], [green], [blue] of a scene everywhere, as
  /// a part of the scene.
  void bakedLight(double red, double green, double blue) =>
      _baked(true, red, green, blue);

  /// Makes it a loose thing again.
  void noBakedLight() => _baked(false, 0, 0, 0);

  void _baked(bool on, double red, double green, double blue) => _link
    .._order(GameOrder.bakedLight, 5)
    .._int(id)
    .._int(on ? 1 : 0)
    .._double(red)
    .._double(green)
    .._double(blue);

  @override
  String toString() => name;
}

/// A joint of a skeleton at rest.
final class Joint {
  Joint._(this.name, this.parent, this._rest);

  /// The name in the skeleton, which can be the symbol of a name.
  final String name;

  /// The place of its parent in the list, or -1.
  final int parent;
  final Float64List _rest;

  /// The place against the parent and the turn as x, y, z, w.
  double get x => _rest[0];
  double get y => _rest[1];
  double get z => _rest[2];
  double get qx => _rest[3];
  double get qy => _rest[4];
  double get qz => _rest[5];
  double get qw => _rest[6];
}

/// The bone of an agent. [Game.readBones] reads where it is.
final class Bone {
  Bone._(this._link, this._id, this.agent, this.index) : _row = _id * boneWords;
  final GameLink _link;
  final int _id, _row;
  final Agent agent;

  /// Its place in [Agent.skeleton].
  final int index;

  /// Whether it had a pose at the last read.
  bool get isKnown => _link._bones.floats[_row + 15] != 0;

  /// The number [i] of its matrix by columns, in the space of the agent.
  double operator [](int i) => _link._bones.floats[_row + i];

  /// Its place in the space of the agent.
  double get x => this[12];
  double get y => this[13];
  double get z => this[14];

  /// Writes the 16 numbers of the matrix into [out].
  void matrixInto(Float64List out) {
    final all = _link._bones.floats;
    for (var i = 0; i < 16; i++) {
      out[i] = all[_row + i];
    }
  }
}
