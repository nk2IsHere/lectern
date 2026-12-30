// The extensions attached to one session and the hooks that the session
// runs on them, in their order of registration.
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../session/session.dart';
import 'extension.dart';

/// The extensions that a session's game folder enables, with their states.
final class SessionExtensions {
  SessionExtensions._(this.extensions, this.states);

  // alloc-cold: once per session.
  /// Attaches every registered extension that the game folder of [s] at
  /// [slice] enables. A mod of the folder that carries Dart packages but
  /// attaches no extension is stated in [GameSession.log]. The game then
  /// runs without the mod's code.
  factory SessionExtensions.attach(GameSession s, String slice) {
    final extensions = <GameExtension>[];
    final states = <GameExtensionState>[];
    for (final e in GameExtensions.all) {
      if (e.attach(s) case final st?) {
        extensions.add(e);
        states.add(st);
      }
    }
    if (states.isEmpty) {
      for (final m in SliceOverlays.of(slice).mods) {
        if (Directory('$m/packages').existsSync()) {
          s.log(
            'the mod $m carries Dart packages that this program does not '
            'register: the game runs without its code',
          );
        }
      }
    }
    return SessionExtensions._(extensions, states);
  }

  final List<GameExtension> extensions;
  final List<GameExtensionState> states;

  bool get isEmpty => states.isEmpty;

  /// The id of the next Lua object that an extension makes. The
  /// extensions' objects take ids from a range of their own. The game's
  /// objects keep the ids that they have without the extensions.
  int nextLuaId = firstLuaId;

  /// The first id of the extensions' range, far above any id the game
  /// reaches.
  static const firstLuaId = 1 << 48;

  /// Runs [f] with new Lua objects taking ids from the extensions' range.
  T apart<T>(T Function() f) {
    final game = luaNextId;
    luaNextId = nextLuaId;
    try {
      return f();
    } finally {
      nextLuaId = luaNextId;
      luaNextId = game;
    }
  }

  /// The state of the extension [id], or null when it is not attached.
  GameExtensionState? stateOf(String id) {
    for (var i = 0; i < states.length; i++) {
      if (extensions[i].id == id) return states[i];
    }
    return null;
  }

  /// The attached extension [id], or null.
  GameExtension? extensionOf(String id) {
    for (final e in extensions) {
      if (e.id == id) return e;
    }
    return null;
  }

  // alloc-cold: once per Lua state.
  void bindLua(LuaContext ctx) {
    for (final st in states) {
      apart(() => st.bindLua(ctx));
    }
  }

  // alloc-cold: once per Lua state.
  void booted(LuaContext ctx) {
    for (final st in states) {
      st.booted(ctx);
    }
  }

  // alloc-cold: an error of a script.
  void scriptError(String message) {
    for (final st in states) {
      st.scriptError(message);
    }
  }

  // alloc-cold: once per recording.
  /// The extensions' entries of a route's header.
  Map<String, Object?> get routeHeader => {
    for (final st in states) ...?st.routeHeader,
  };

  // alloc-cold: once per replay.
  void routeStarted(Map<String, Object?> header) {
    for (final st in states) {
      st.routeStarted(header);
    }
  }

  void scriptRan(LuaContext ctx, String name) {
    for (final st in states) {
      st.scriptRan(ctx, name);
    }
  }

  void tickStarted(GameSession s) {
    for (var i = 0; i < states.length; i++) {
      states[i].tickStarted(s);
    }
  }

  void deliverInput(GameSession s) {
    for (var i = 0; i < states.length; i++) {
      states[i].deliverInput(s);
    }
  }

  void afterTick(GameSession s) {
    for (var i = 0; i < states.length; i++) {
      states[i].afterTick(s);
    }
  }

  /// The product of the states' [GameExtensionState.loudness].
  double get loudness {
    var all = 1.0;
    for (var i = 0; i < states.length; i++) {
      all *= states[i].loudness;
    }
    return all;
  }

  void takeSounds(void Function(String event, double volume) play) {
    for (var i = 0; i < states.length; i++) {
      states[i].takeSounds(play);
    }
  }

  /// The extensions' parts of the frame message by id, or null when none
  /// changed.
  Map<String, Uint8List>? takeFrame() {
    Map<String, Uint8List>? out;
    for (var i = 0; i < states.length; i++) {
      final part = states[i].takeFrame();
      // alloc: a frame whose extension parts changed
      if (part != null) (out ??= {})[extensions[i].id] = part;
    }
    return out;
  }

  /// True when an extension draws the scene [nameLower] in the renderer's
  /// place.
  bool replaces(String nameLower) {
    for (var i = 0; i < states.length; i++) {
      if (states[i].replacedScenes.contains(nameLower)) return true;
    }
    return false;
  }

  // alloc-cold: once per snapshot.
  /// The objects of the extensions' snapshot sections, this host first.
  List<Object> get snapObjects => [
    if (!isEmpty) this,
    for (final st in states) ...st.snapObjects,
  ];

  // alloc-cold: once per session.
  void dispose() {
    for (final st in states) {
      st.dispose();
    }
  }

  /// The id of extension [i] in a snapshot's header.
  String _snapId(int i) => states[i].snapId ?? extensions[i].id;

  // alloc-cold: once per snapshot.
  /// Writes the snapshot header's list of the extensions, each by its id
  /// and version.
  void writeHeader(SnapWriter w) {
    w.uint(extensions.length);
    for (var i = 0; i < extensions.length; i++) {
      w
        ..str(_snapId(i))
        ..uint(extensions[i].version);
    }
  }

  // alloc-cold: once per restore.
  /// Reads the list of [writeHeader] and throws when it is not the list of
  /// this session's extensions.
  void checkHeader(SnapReader r) {
    final n = r.uint();
    final theirs = [for (var i = 0; i < n; i++) (r.str(), r.uint())];
    final ids = [for (var i = 0; i < extensions.length; i++) _snapId(i)];
    for (final (id, version) in theirs) {
      final at = ids.indexOf(id);
      final e = at < 0 ? null : extensions[at];
      if (e == null) {
        throw SnapError(
          'the snapshot holds the extension $id, which this game folder '
          'or build does not have',
        );
      }
      if (e.version != version) {
        throw SnapError(
          'the snapshot holds version $version of the extension $id, this '
          'build reads ${e.version}',
        );
      }
    }
    for (final id in ids) {
      if (!theirs.any((t) => t.$1 == id)) {
        throw SnapError(
          'the snapshot was taken without the extension $id, which '
          'this game folder has',
        );
      }
    }
    if (theirs.indexed.any((t) => ids[t.$1] != t.$2.$1)) {
      throw SnapError('the snapshot holds the extensions in another order');
    }
  }
}

/// Registers the codec of the extensions' host and every registered
/// extension's codecs.
void registerExtensionSnap(SnapRegistry reg) {
  reg.codec<SessionExtensions>(
    'game.Extensions',
    write: (w, o) => w.int_(o.nextLuaId),
    read: (r, o) => o.nextLuaId = r.int_(),
  );
  for (final e in GameExtensions.all) {
    e.registerSnap(reg);
  }
}
