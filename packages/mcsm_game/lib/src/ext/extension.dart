// The extension points of the game. A build-time mod's Dart registers a
// GameExtension once in each isolate that makes sessions or views of the
// game. A session attaches the extensions that its game folder enables and
// runs their hooks at fixed points of its Lua states, ticks, snapshots and
// frames (docs/areas/runtime.md "Extensions").
import 'dart:typed_data';

import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:prismarine_ui/prismarine_ui.dart' show UiReplica;

import '../session/session.dart';

/// A build-time mod's part of the game, registered with
/// [GameExtensions.register].
abstract class GameExtension {
  const GameExtension();

  /// The id of its snapshot section, its part of the frame message and its
  /// events in a route's frame lines, such as `ui`.
  String get id;

  /// The version of its snapshot section. A session refuses a snapshot
  /// whose section has another version.
  int get version;

  /// Its state in [session], or null when the session's game folder does
  /// not enable it. Runs while the session is made, before its first Lua
  /// state.
  GameExtensionState? attach(GameSession session);

  /// Adds the codecs of the objects that its state puts in a snapshot.
  void registerSnap(SnapRegistry reg) {}

  /// The bank folders, of any overlay, that the audio of a session at
  /// [slice] loads beside the slice's own banks, for the sounds of its
  /// state's [GameExtensionState.takeSounds].
  List<String> audioBanks(String slice) => const [];

  /// A new replica of its frame parts for a view of the game, or null for
  /// an extension that sends none.
  ExtensionView? newView() => null;

  /// Gives an event of its kind as the JSON of a route's frame line.
  Object? eventToJson(Object event) => event;

  /// Reads an event of its kind from the JSON of a route's frame line.
  Object eventFromJson(Object? json) => json!;
}

/// An extension's state in one session. It is sim state. A snapshot holds
/// its [snapObjects].
abstract class GameExtensionState {
  /// Binds the extension's Lua values in [ctx], a new Lua state, after the
  /// engine's bindings and before any script runs. The Lua objects made
  /// here take ids from the extensions' range
  /// ([SessionExtensions.apart]).
  void bindLua(LuaContext ctx) {}

  /// Runs when the boot scripts of [ctx] ran, before the script that the
  /// game loads into it.
  void booted(LuaContext ctx) {}

  /// Runs after the script [name] ran to its end in [ctx].
  void scriptRan(LuaContext ctx, String name) {}

  /// Runs at the start of each tick, after the game clock moved.
  void tickStarted(GameSession s) {}

  /// Takes an event that the host posted. [deliverInput] delivers it.
  void post(Object event) {}

  /// Delivers the events posted since the last tick at the tick's input
  /// step.
  void deliverInput(GameSession s) {}

  /// Reads the game as the tick left it, before the host takes the frame
  /// message. It changes no state of the game.
  void afterTick(GameSession s) {}

  /// Its part of the frame message since the last take, or null when it
  /// did not change.
  Uint8List? takeFrame() => null;

  /// Calls [play] with the event path and the volume of each sound that it
  /// starts at the frame that [afterTick] read last. The host plays them
  /// after the audio bridge's update of that frame and drops them in a
  /// fast-forward. A sound is no state of the game.
  void takeSounds(void Function(String event, double volume) play) {}

  /// The factor of the player's volumes in the frame that [afterTick] read last,
  /// from 0 to 1, for a moment in which everything is heard less.
  double get loudness => 1;

  /// The scenes that the extension draws in the renderer's place, by their
  /// lower-cased names. They keep running.
  Set<String> get replacedScenes => const {};

  /// Takes a script error that the session logged, with its `ScriptError`
  /// prefix.
  void scriptError(String message) {}

  /// The id that a snapshot's header gives the extension, for a state that
  /// depends on more than the extension's version, such as the player's
  /// mods. A session refuses a snapshot with another id. Null for the
  /// extension's own id.
  String? get snapId => null;

  /// The state's entries of a route's header, or null for none.
  Map<String, Object?>? get routeHeader => null;

  /// Runs before a replay's session boots, with the route's [header].
  void routeStarted(Map<String, Object?> header) {}

  /// The objects of its snapshot section, written in this order.
  List<Object> get snapObjects => const [];

  /// Its state as JSON for a debug dump, or null for none.
  Object? dump() => null;

  /// Runs at the end of the session, to free what is no Dart object.
  void dispose() {}
}

/// An extension's replica of its frame parts in a view of the game.
abstract class ExtensionView {
  /// Applies the frame [frame], whose part is [part], or null when the
  /// frame has none.
  void apply(Uint8List? part, int frame);

  /// Brings what the view shows to the frame [frame], whose picture the
  /// renderer paints now.
  void show(int frame) {}

  /// The scenes that the extension draws in the renderer's place, by their
  /// lower-cased names.
  Set<String> get replacedScenes;

  /// The UI model of the painted frame for the player's UI layer, or null
  /// for an extension without screens.
  UiReplica? get shownUi => null;
}

/// The extensions registered in this isolate, in their order of
/// registration.
abstract final class GameExtensions {
  static final _all = <GameExtension>[];

  /// The registered extensions in their order of registration.
  static List<GameExtension> get all => _all;

  /// Registers [e] in this isolate. A second extension with the id of a
  /// registered one is ignored.
  static void register(GameExtension e) {
    for (final x in _all) {
      if (x.id == e.id) return;
    }
    _all.add(e);
  }

  /// Registers [e] in the place of the one with its id, for the next session.
  static void replace(GameExtension e) {
    final at = _all.indexWhere((x) => x.id == e.id);
    at < 0 ? _all.add(e) : _all[at] = e;
  }

  /// Takes the extension [id] away again.
  static void unregister(String id) => _all.removeWhere((x) => x.id == id);

  // alloc-cold: once per audio output.
  /// The bank folders that the registered extensions ask the audio of a
  /// session at [slice] to load beside the slice's own banks.
  static List<String> audioBanksOf(String slice) => [
    for (final e in _all) ...e.audioBanks(slice),
  ];

  /// Removes every extension, for a test that runs the game without them.
  static void clear() => _all.clear();
}
