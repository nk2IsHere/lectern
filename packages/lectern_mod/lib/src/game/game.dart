import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:prismarine_programs/program.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../space/scene_space.dart';
import '../walk/walk_triangles.dart';
import 'block.dart';
import 'layout.dart';

part 'agent.dart';
part 'link.dart';
part 'lua.dart';
part 'playing.dart';
part 'scene_cut.dart';

/// The keys, the pad and the mouse in a frame of the game.
final class GameInput {
  GameInput._(this._link);
  final GameLink _link;

  int _word(int at) => _link._frame.ints[at];

  /// The number of the held keys, and the code of the held key [i].
  int get keyCount => _word(frameKeyCount);
  int key(int i) => _word(frameKeys + i);

  /// Whether the key with [code] is held.
  bool isDown(int code) {
    for (var i = keyCount - 1; i >= 0; i--) {
      if (key(i) == code) return true;
    }
    return false;
  }

  /// The number of the events that wait for the scripts in this frame, and the
  /// code of the event [i], such as of a turn of the wheel.
  int get eventCount => _word(frameEventCount);
  int event(int i) => _word(frameEvents + i);

  /// The way of the mouse in widths of the view, to the right and down, while
  /// [Game.holdPointer] is on.
  double get right => _link._frame.floats[frameTravelRight];
  double get down => _link._frame.floats[frameTravelDown];

  /// Whether the player has a pad.
  bool get hasPad => _word(framePad) != 0;

  /// The buttons of the pad, a bit for each number.
  int get buttons => _word(framePadButtons);
  bool isPressed(int button) => buttons >> button & 1 != 0;

  /// The sticks, 0 to 65535 with 32767 at rest and y down. Both triggers share
  /// the last one, the left one up from the middle and the right one down.
  int get leftX => _word(framePadLeftX);
  int get leftY => _word(framePadLeftY);
  int get rightX => _word(framePadRightX);
  int get rightY => _word(framePadRightY);
  int get triggers => _word(framePadTriggers);
}

/// The part of a mod that takes part in the game. Lectern makes one for each
/// running game. It is a part of recordings and saves, thus the same input
/// has to give the same frames.
///
/// Its methods run on Lectern's own thread in the order in which Lectern
/// calls them. They cannot wait for a future. Take random numbers from [seed].
///
/// Lectern carries out the orders of the mod in their order when a method
/// returns and before it serves a request that reads the scene or starts a
/// script. A request is a call that returns something of the game, about a
/// microsecond each. The other values are read from shared memory.
abstract class Game extends ProgramPart {
  late final GameLink _link = GameLink._(ask);

  /// The input of this frame.
  late final GameInput controls = GameInput._(_link);

  double _fact(int word) => _link._frame.floats[word];

  /// The seconds of this frame in the game's time, 0 while it stands.
  double get seconds => _fact(frameSeconds);

  /// The game's clock in seconds.
  double get clock => _fact(frameClock);

  /// Runs at each frame of the game, after the input and before the scripts.
  void frame() {}

  /// Runs at the end of the frame, after the scripts and the scenes. A mod
  /// fills its screen here. It is not a part of recordings and changes nothing
  /// of the game.
  void shown() {}

  /// The table of the scripts that has [functions], or null for none.
  String? get functionTable => null;

  /// The mod's functions for the scripts of the game and of its own. Lectern
  /// asks for them at each new Lua state.
  Map<String, ScriptFunction> get functions => const {};
  Map<String, ScriptFunction> _functions = const {};

  /// The game started its scripts anew. The [ScriptCallback]s of before are
  /// gone.
  void scriptsStarted() {}

  /// Writes the state of the mod for a save of Lectern. Agents, chores, clips
  /// and callbacks go in as references.
  void save(SnapWriter to) {}

  /// Reads what [save] wrote, in a new part.
  void restore(SnapReader from) {}

  // The requests.

  int get seed => _link._send(GameRequest.seed);

  // alloc-cold: some times in a fight
  /// The agent [name], or null.
  Agent? agent(String name) {
    _link._give
      ..begin()
      ..text(name);
    return _link._request(GameRequest.agent) == 0 ? null : _link._readAgent();
  }

  // alloc-cold: the first use of an agent
  /// The agent [id] with its [name], for a mod in Lectern's own isolate that
  /// also has the game's objects.
  Agent agentOf(int id, String name) => _link._agent(id, name);

  // alloc-cold: as above
  /// The same for a function of the scripts, and the row and its use of what
  /// plays.
  ScriptCallback callbackOf(int id) => ScriptCallback._(_link, id);
  // alloc-cold: as above
  (int, int) rowOf(Playing p) => (p._id, p._use);

  // alloc-cold: once per fight
  /// The agents in the scene of [like].
  List<SceneAgent> agentsBeside(Agent like) {
    _link._give
      ..begin()
      ..integer(like.id);
    final count = _link._request(GameRequest.agentsOf);
    return [
      for (var i = 0; i < count; i++)
        (
          agent: _link._readAgent()!,
          kind: _link._take.text(),
          skeleton: _link._take.text(),
        ),
    ];
  }

  /// Carries out the orders so far and fills the facts of the watched agents
  /// again.
  void refresh() => _link._send(GameRequest.refresh);

  /// Carries out the orders so far and fills the facts of [agents] again. It is
  /// cheaper than [refresh] for a few of them.
  void readAgents(List<Agent> agents) =>
      _askFor(GameRequest.readAgents, agents);

  /// Reads whether the frame has each of [agents], into [Agent.isShown].
  void readShown(List<Agent> agents) => _askFor(GameRequest.readShown, agents);

  void _askFor(GameRequest which, List<Agent> agents) {
    final to = _link._give
      ..begin()
      ..integer(agents.length);
    for (var i = 0; i < agents.length; i++) {
      to.integer(agents[i].id);
    }
    _link._request(which);
  }

  /// Reads the pose of the first [count] of [bones] as the last frame had it.
  void readBones(List<Bone> bones, [int? count]) {
    final n = count ?? bones.length, to = _link._give;
    to
      ..begin()
      ..integer(n);
    for (var i = 0; i < n; i++) {
      to.integer(bones[i]._id);
    }
    _link._request(GameRequest.readBones);
  }

  // alloc-cold: some times in a fight
  /// Plays the chore [file] with the [priority], or returns null without it.
  /// [roles] gives the agents by the names in the chore, `__skip` for nobody.
  Chore? play(
    String file, {
    required int priority,
    Map<String, String> roles = const {},
  }) {
    final to = _link._give
      ..begin()
      ..text(file)
      ..integer(priority)
      ..integer(roles.length);
    for (final MapEntry(:key, :value) in roles.entries) {
      to
        ..text(key)
        ..text(value);
    }
    return _chore(_link._request(GameRequest.play));
  }

  // alloc-cold: some times in a fight
  /// The chore of the game that plays and whose file begins with [name] in
  /// lower case, or null.
  Chore? playing(String name) {
    _link._give
      ..begin()
      ..text(name);
    return _chore(_link._request(GameRequest.playing));
  }

  // alloc-cold: some times in a fight
  Chore? _chore(int row) =>
      row < 0 ? null : Chore._(_link, row, _link._take.integer());

  // alloc-cold: once per fight
  /// Puts the clip [name] on the [groups] of the body of [agent]. It begins
  /// with the weight 0 at the time 0, which the mod moves.
  Clip clip(
    Agent agent,
    String name, {
    required int priority,
    required List<BoneGroup> groups,
  }) {
    final to = _link._give
      ..begin()
      ..integer(agent.id)
      ..text(name)
      ..integer(priority)
      ..integer(groups.length);
    for (final g in groups) {
      to.integer(g.index);
    }
    final row = _link._request(GameRequest.clip), take = _link._take;
    return Clip._(_link, row, take.integer(), isFound: take.flag());
  }

  // alloc-cold: once per fight
  /// Turns the [joints] of [agent] by a [JointTurn.angle], of which each has
  /// its share.
  JointTurn turn(
    Agent agent,
    List<String> joints,
    List<double> shares, {
    required int priority,
  }) {
    _link._give
      ..begin()
      ..integer(agent.id)
      ..integer(priority)
      ..texts(joints)
      ..numbers(shares);
    final row = _link._request(GameRequest.turn), take = _link._take;
    return JointTurn._(_link, row, take.integer(), take.integer());
  }

  // alloc-cold: once per fight
  /// Gives the [joints] of [agent] a pose. It begins with the weight 0.
  JointPose pose(Agent agent, List<String> joints, {required int priority}) {
    _link._give
      ..begin()
      ..integer(agent.id)
      ..integer(priority)
      ..texts(joints);
    final row = _link._request(GameRequest.pose), take = _link._take;
    return JointPose._(
      _link,
      row,
      take.integer(),
      take.integer(),
      joints.length,
    );
  }

  // alloc-cold: once per clip
  /// The way of the root joint in the clip [name] of [agent] in [parts] even
  /// steps, or null without the clip.
  ClipPath? clipPath(Agent agent, String name, int parts) {
    _link._give
      ..begin()
      ..integer(agent.id)
      ..text(name)
      ..integer(parts);
    if (_link._request(GameRequest.clipPath) == 0) return null;
    return ClipPath._(_link._take.number(), _link._take.numbers());
  }

  // alloc-cold: once per clip
  /// The place and the turn of each joint of [Agent.skeleton] in the clip [name]
  /// at the time [seconds], as x, y, z and x, y, z, w against its parent. A joint
  /// that the clip does not move is at rest. Null without the clip.
  Float64List? clipPose(Agent agent, String name, [double seconds = 0]) {
    _link._give
      ..begin()
      ..integer(agent.id)
      ..text(name)
      ..number(seconds);
    return _link._request(GameRequest.clipPose) == 0
        ? null
        : _link._take.numbers();
  }

  // alloc-cold: some times in a fight
  /// Loads the chore [file] and the clip [clip] of [agent] ahead, since the
  /// first use of either can take some milliseconds.
  void readAhead(String file, {Agent? agent, String clip = ''}) {
    _link._give
      ..begin()
      ..text(file)
      ..integer(agent?.id ?? -1)
      ..text(clip);
    _link._request(GameRequest.readAhead);
  }

  // alloc-cold: once per mesh
  /// The lowest and then the highest corner of the mesh file [mesh], or null
  /// without it.
  List<double>? meshBox(String mesh) {
    _link._give
      ..begin()
      ..text(mesh);
    return _link._request(GameRequest.meshBox) == 0
        ? null
        : _link._take.numbers();
  }

  // alloc-cold: once per line
  /// The name of the clip of the mouth in the line [id] of the game's dialogs,
  /// or null without the line. Its chore is `say_<id>.chore`.
  String? lineClip(int id) {
    _link._give
      ..begin()
      ..integer(id);
    return _link._request(GameRequest.lineClip) == 0
        ? null
        : _link._take.text();
  }

  // alloc-cold: once per fight
  /// The walk boxes of the scene of [agent], or null. Whether a triangle is
  /// usable is a fact like those of the watched agents. Ask for them again in
  /// [restore].
  WalkTriangles? walkPlaces(Agent agent) {
    _link._give
      ..begin()
      ..integer(agent.id);
    if (_link._request(GameRequest.walkPlaces) == 0) return null;
    return _link._readWalks();
  }

  // alloc-cold: once per fight
  /// What the space of the shown scene is cut from, within [box], the lowest
  /// corner and then the highest one. An agent whose name begins with one of
  /// [take] counts in any case and one of [leave] never. Null without a scene.
  SceneCut? cutOf(
    List<double> box, {
    List<String> take = const [],
    List<String> leave = const [],
  }) {
    _link._give
      ..begin()
      ..numbers(box)
      ..texts(take)
      ..texts(leave);
    final id = _link._request(GameRequest.space);
    return id < 0 ? null : SceneCut._(_link, id, _link._take.bytes());
  }

  // alloc-cold: once per restore
  /// The cut with these [SceneCut.bytes].
  SceneCut cutOfBytes(Uint8List bytes) {
    _link._give
      ..begin()
      ..bytes(bytes);
    return SceneCut._(_link, _link._request(GameRequest.spaceOfBytes), bytes);
  }

  // The orders.

  /// Plays the sound [event] at the end of the frame with [volume].
  void sound(String event, double volume) {
    final text = _link._text(event);
    _link
      .._order(GameOrder.sound, 2)
      .._int(text)
      .._double(volume);
  }

  /// The factor of everything that the player hears.
  set loudness(double value) => _link
    .._order(GameOrder.loudness, 1)
    .._double(value);

  /// Keeps the pointer in the middle and gives the way of the mouse to
  /// [GameInput.right] and [GameInput.down].
  /// With [during] it is free while the scene of that agent is paused, as in a
  /// menu.
  void holdPointer(bool on, {Agent? during}) => _link
    .._order(GameOrder.holdPointer, 2)
    .._int(on ? 1 : 0)
    .._int(during?.id ?? -1);

  /// Says that the mod moves the camera now. The game then holds no frame for the
  /// camera of a chore that ends.
  void movesCamera(bool on) => _link
    .._order(GameOrder.movesCamera, 1)
    .._int(on ? 1 : 0);

  /// Sends the [changes] of the mod's screen, the bytes of its model.
  void screen(Uint8List changes) =>
      _link._bytesOrder(GameOrder.screen, changes);

  // alloc-cold: a line of the log
  /// Writes a line into the log.
  void log(String line) => _link._textOrder(GameOrder.log, line);

  // The calls of Lectern.

  @override
  void step() {
    _link._refresh();
    frame();
  }

  // alloc-cold: all calls but the one of [shown] come some times in a fight
  @override
  int call(int number) {
    if (number == bindCall) {
      _link._bind(input.ints[0]);
      _link._refresh();
      return 0;
    }
    _link._refresh();
    final give = _link._give, take = _link._take..begin();
    switch (number) {
      case shownCall:
        shown();
      case luaCall:
        scriptsStarted();
        _functions = functions;
        give
          ..begin()
          ..text(functionTable ?? '')
          ..texts(_functions.keys)
          ..end();
      case functionCall:
        final name = take.text();
        final values = ScriptValues._(this, _readValue(_link)! as List);
        final results = _functions[name]!(values);
        give.begin();
        _writeValue(give, results);
        give.end();
      case saveCall:
        final to = SnapWriter(_snaps);
        save(to);
        to.finish();
        give
          ..begin()
          ..bytes(to.takeBytes())
          ..end();
      case restoreCall:
        final from = SnapReader(_snaps, take.bytes());
        restore(from);
        from.finish();
      default:
        return super.call(number);
    }
    return 0;
  }

  /// The references that a save can hold.
  late final SnapRegistry _snaps = _codecs(SnapRegistry(), '', () => _link);

  // alloc-cold: once per app
  /// Adds these references to the registry of a game whose state holds the
  /// objects of a mod in Lectern's own isolate, the mod that [now] returns.
  static void addTo(SnapRegistry reg, String prefix, Game Function() now) =>
      _codecs(reg, prefix, () => now()._link);

  // alloc-cold: once per part
  static SnapRegistry _codecs(
    SnapRegistry reg,
    String prefix,
    GameLink Function() link,
  ) => reg
    ..codec<Agent>(
      '${prefix}agent',
      writeNew: (w, a) => w.uint(a.id),
      make: (r) => link()._known(r.uint())!,
    )
    ..codec<Chore>(
      '${prefix}chore',
      writeNew: _writePlaying,
      make: (r) => Chore._(link(), r.uint(), r.uint()),
    )
    ..codec<Clip>(
      '${prefix}clip',
      writeNew: (w, c) {
        _writePlaying(w, c);
        w.boolean(c.isFound);
      },
      make: (r) => Clip._(link(), r.uint(), r.uint(), isFound: r.boolean()),
    )
    ..codec<JointTurn>(
      '${prefix}turn',
      writeNew: (w, t) {
        _writePlaying(w, t);
        w.uint(t._turn);
      },
      make: (r) => JointTurn._(link(), r.uint(), r.uint(), r.uint()),
    )
    ..codec<JointPose>(
      '${prefix}pose',
      writeNew: (w, p) {
        _writePlaying(w, p);
        w
          ..uint(p._pose)
          ..uint(p.count);
      },
      make: (r) => JointPose._(link(), r.uint(), r.uint(), r.uint(), r.uint()),
    )
    ..codec<Watched>(
      '${prefix}watched',
      writeNew: (w, v) => w
        ..uint(v._row)
        ..uint(v.agent.id)
        ..str(v.property.name),
      make: (r) => Watched._(
        link(),
        r.uint(),
        link()._known(r.uint())!,
        Property(r.str()),
      ),
    )
    ..codec<ScriptCallback>(
      '${prefix}callback',
      writeNew: (w, c) => w.uint(c.id),
      make: (r) => ScriptCallback._(link(), r.uint()),
    );

  static void _writePlaying(SnapWriter w, Playing p) => w
    ..uint(p._id)
    ..uint(p._use);
}

/// An agent with its kind, such as `character` or `mesh`, and the file of its
/// skeleton or an empty text.
typedef SceneAgent = ({Agent agent, String kind, String skeleton});
