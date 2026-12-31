// A mod that is a program of its own as an extension of the game. Its part
// `Game` (lectern_mod) runs on the thread of the game and shares memory with
// it (docs/areas/runtime.md "Mods as programs").
import 'dart:typed_data';

import 'package:lectern_mod/host.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_programs/host.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../../session/session.dart';
import '../extension.dart';
import '../ui_extension_view.dart';
import 'host_memory.dart';
import 'host_orders.dart';
import 'host_requests.dart';
import 'host_rows.dart';
import 'script_values.dart';

/// Makes the part [gamePart] of a mod, with the functions that serve it.
typedef JoinGame =
    HostPart Function({
      required int input,
      required int Function(int number) onAsk,
      required void Function(String text) onLog,
    });

/// Makes the part of [game] in this isolate, without a program.
JoinGame directGame(Game Function() game) =>
    ({required input, required onAsk, required onLog}) =>
        HostPart.direct(game, input: input, onAsk: onAsk, onLog: onLog);

/// Joins the part of the running program [handle].
JoinGame programGame(ProgramHandle handle) =>
    ({required input, required onAsk, required onLog}) =>
        handle.join(gamePart, input: input, onAsk: onAsk, onLog: onLog);

/// The extension of the mod [id], whose part [join] makes for each session in
/// which [applies].
final class GameProgram extends GameExtension {
  const GameProgram(
    this.id, {
    this.version = format,
    required this.join,
    this.applies = _always,
    this.hasScreen = false,
    this.folders = const ModFolders(own: '', data: '', cache: ''),
  });

  // alloc-cold: once per isolate that makes sessions.
  /// The mod [id] of Lectern whose part [game] is code of this isolate, for the
  /// tools and the tests. Lectern itself runs the mod's program.
  factory GameProgram.ofCode(String id, Game Function() game) => GameProgram(
    id,
    join: directGame(game),
    applies: whileOn(id),
    hasScreen: true,
    folders: ModFolders(
      own: '${mcsmRoot() ?? ''}/mods/$id',
      data: mcsmPath(id),
      cache: mcsmPath('cache'),
    ),
  );
  static bool _always(GameSession session) => true;

  // alloc-cold: once per isolate that makes sessions.
  /// Applies to the sessions in which the mod [id] of the Mods page is on.
  static bool Function(GameSession session) whileOn(String id) =>
      (session) => PlayerMods.active(session.slice.root).any((m) => m.id == id);

  /// The version of the section of a mod in a snapshot, for as long as all mods
  /// have the same rows before their own bytes.
  static const format = 2;

  @override
  final String id;
  @override
  final int version;
  final JoinGame join;
  final bool Function(GameSession session) applies;

  final ModFolders folders;

  /// Whether the mod sends the changes of a screen's model.
  final bool hasScreen;

  @override
  ExtensionView? newView() => hasScreen ? UiExtensionView() : null;

  @override
  GameExtensionState? attach(GameSession session) =>
      applies(session) ? GameProgramState(session, this) : null;

  @override
  void registerSnap(SnapRegistry reg) => reg.codec<GameProgramState>(
    'game.Program.$id',
    write: (w, s) => s.snapWrite(w),
    read: (r, s) => s.snapRead(r),
  );
}

/// The mod in one session.
final class GameProgramState extends GameExtensionState {
  // alloc-cold: once per session
  GameProgramState(this.session, this.program) {
    _begin();
  }

  final GameSession session;
  final GameProgram program;

  /// The mod's texts, which a mod that throws in each frame cannot flood.
  late final _log = ModLog(program.id, session.log);

  late HostMemory _memory;
  late HostRows rows;
  late HostOrders orders;
  late HostRequests _requests;
  late HostPart _part;

  /// Whether the mod runs no more calls.
  bool get isEnded => _isOver;
  bool _isOver = false;

  // alloc-cold: once per session and restore
  void _begin() {
    _memory = HostMemory();
    rows = HostRows(session, _memory);
    orders = HostOrders(session, rows, _log);
    _requests = HostRequests(session, rows, orders, program.folders);
    _part = program.join(input: 8, onAsk: _requests.serve, onLog: _log.add);
    _part.input
      ..ints[0] = _memory.address
      ..used = 8;
    _isOver = false;
    _call(bindCall);
  }

  /// Ends the part. The session goes on without the mod.
  void leave() {
    if (_isOver) return;
    _isOver = true;
    _part.leave();
    _memory.free();
  }

  /// Runs the call [number] and carries out its orders. False when the mod did
  /// not finish it.
  bool _call(int number) {
    if (_saved != null) _finishRestore();
    if (_isOver) return false;
    _running++;
    final end = number == 0 ? _part.step() : _part.call(number);
    _running--;
    if (end != ProgramCall.ended) {
      // Those before a throw count too, as they do for a script.
      orders.apply();
      return end == ProgramCall.done;
    }
    // A call around this one still reads the memory.
    if (_running == 0) _ended();
    return false;
  }

  /// The calls of the part that run inside one another.
  int _running = 0;

  // alloc-cold: a mod that was ended
  void _ended() {
    session.log('mod ${program.id}: stopped. ${_part.endReason}');
    orders.giveBack();
    leave();
  }

  // The hooks of the game.

  @override
  void bindLua(LuaContext ctx) {
    rows.functions.clear();
    if (!_call(luaCall)) return;
    final take = _memory.take..begin();
    final table = take.text(), names = take.texts();
    if (table.isEmpty) return;
    final t = LuaTable();
    for (final name in names) {
      // alloc-setup: once per Lua state
      t.set(name, LuaNative((L) => _function(ctx, L, name), name));
    }
    ctx.vm.globals.set(table, t);
  }

  // alloc-cold: a script calls the mod
  int _function(LuaContext ctx, LuaThread L, String name) {
    if (_saved != null) _finishRestore();
    if (_isOver) return 0;
    // The mod can be in a request, whose orders are carried out by now. The
    // script can have changed what the facts say.
    rows.readAll();
    final values = [for (var i = 1; i <= L.getTop(); i++) L.arg(i)];
    _memory.give
      ..begin()
      ..text(name);
    giveValue(rows, values, ctx);
    _memory.give.end();
    if (!_call(functionCall)) return 0;
    _memory.take.begin();
    final results = takeValue(ctx, rows)! as List<Object?>;
    for (final v in results) {
      L.push(luaOf(ctx, v, rows));
    }
    return results.length;
  }

  final _codes = Int64List(maxEvents);
  int _codeCount = 0;

  @override
  void tickStarted(GameSession s) {
    final waiting = s.input.queue;
    _codeCount = 0;
    for (var i = 0; i < waiting.length && i < maxEvents; i++) {
      _codes[_codeCount++] = waiting[i].code;
    }
  }

  @override
  void deliverInput(GameSession s) {
    if (_isOver) return;
    // Those of a frame that nobody took, as in a fast-forward.
    orders.sounds.clear();
    rows.letGoOfOver();
    _readFrame(s);
    rows.readAll();
    _call(0);
  }

  void _readFrame(GameSession s) {
    final f = _memory.frame.floats, i = _memory.frame.ints;
    orders.takeTravel();
    f
      ..[frameSeconds] = s.dt
      ..[frameClock] = s.clock
      ..[frameTravelRight] = orders.holdsPointer ? orders.travel.right : 0
      ..[frameTravelDown] = orders.holdsPointer ? orders.travel.down : 0;
    i[frameNumber] = s.frame;
    final pad = s.controls.pad;
    i[framePad] = pad == null ? 0 : 1;
    if (pad != null) {
      i
        ..[framePadButtons] = pad.buttons
        ..[framePadLeftX] = pad.lx
        ..[framePadLeftY] = pad.ly
        ..[framePadRightX] = pad.rx
        ..[framePadRightY] = pad.ry
        ..[framePadTriggers] = pad.z;
    }
    var n = 0;
    // alloc: an iterator, as a set has no other walk
    for (final key in s.controls.keysDown) {
      if (n < maxKeys) i[frameKeys + n++] = key;
    }
    i[frameKeyCount] = n;
    i[frameEventCount] = _codeCount;
    for (var k = 0; k < _codeCount; k++) {
      i[frameEvents + k] = _codes[k];
    }
  }

  @override
  void afterTick(GameSession s) {
    if (_isOver) return;
    rows.readAtEnd();
    _call(shownCall);
  }

  @override
  Uint8List? takeFrame() {
    final out = orders.screen;
    orders.screen = null;
    return out;
  }

  @override
  double get loudness => orders.loudness;

  @override
  void takeSounds(void Function(String event, double volume) play) {
    for (final (event, volume) in orders.sounds) {
      play(event, volume);
    }
    orders.sounds.clear();
  }

  // The snapshot: the rows with their objects, what the game holds for the
  // mod and the bytes of the mod itself.

  @override
  List<Object> get snapObjects => [this];

  void snapWrite(SnapWriter w) {
    final saved = _call(saveCall);
    w.boolean(saved);
    if (!saved) return;
    final bytes = (_memory.take..begin()).bytes();
    rows.snapWrite(w);
    orders.snapWrite(w);
    w.bytes(bytes);
  }

  /// Reads into a new part. The old one is left.
  void snapRead(SnapReader r) {
    leave();
    if (!r.boolean()) return;
    _begin();
    rows.snapRead(r);
    orders.snapRead(r);
    _saved = r.bytes();
  }

  /// The bytes of the mod until its first call after a restore. Only then
  /// does the game have all its objects again.
  Uint8List? _saved;

  // alloc-cold: once per restore
  void _finishRestore() {
    final saved = _saved!;
    _saved = null;
    rows.restored();
    orders.restored();
    // The functions are in the scripts already.
    _call(luaCall);
    _memory.give
      ..begin()
      ..bytes(saved)
      ..end();
    _call(restoreCall);
  }

  @override
  void dispose() => leave();
}
