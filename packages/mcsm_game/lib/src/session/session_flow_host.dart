// The dialog executor's engine side over a GameSession (FlowHost;
// docs/formats/dialog-runtime.md, REPORT-executor, REPORT-api-dialog).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart';
import 'package:mcsm_snap/mcsm_snap.dart';

import '../lua/script_thread.dart';
import 'session.dart';

/// An Exchange's PlaybackController.
class ExchangeController implements FlowController {
  ExchangeController(this.controller);
  final Controller controller;

  @override
  bool get finished => controller.finished;

  /// Stop, then Kill (0x96e5f0). The exe's Stop runs only +0x94 and the
  /// Kill its end callbacks, then +0x90 (the removal); the port removes at
  /// the stop, before the end callbacks, as it always has: nothing seen
  /// depends on it, the event log's order within the frame does.
  @override
  void stopAndKill() {
    controller
      ..stopNowAndRemove()
      ..kill();
  }

  @override
  void pause() => controller.pause();

  /// Played again if paused.
  @override
  void resume() {
    if (controller.paused) controller.play();
  }
}

/// Adds the codecs of the flow host's private objects to [reg].
void registerFlowHostSnap(SnapRegistry reg) => reg.codec<_Thread>(
  'game.FlowThread',
  writeNew: (w, o) => w.ref(o.thread),
  make: (r) => _Thread(r.ref<ScriptThread?>()),
);

class _Thread implements FlowThread {
  _Thread(this.thread);
  final ScriptThread? thread;
  @override
  bool get finished => thread?.finished ?? true;
}

class SessionFlowHost implements FlowHost {
  SessionFlowHost(this.session) : properties = SessionProperties(session);
  final GameSession session;

  @override
  final SessionProperties properties;

  @override
  double get clock => session.clock;

  @override
  double get timeScale => session.scenes.bottomScene?.timeScale ?? 1;

  @override
  FlowDoc? dialog(FlowHandle handle) => session.dialogs.byCrc(handle.crc);

  @override
  FlowController? playExchange(ExchangeNode node, int priority) {
    final file = node.chore.file;
    // A chore the exe can't load (a class it has no description for) goes
    // the null-chore way: Ep107 portalNetwork_16's exchange plays an
    // unnamed chore at 9900 for two frames and none of its two recorded
    // lines [ORACLE 2026-10-27, frames 4172 → 4174].
    if (file != null && session.slice.exeCannotLoad(file)) {
      if (!node.entries.any((e) => e.type == 1)) return null;
      return _generatedChore(node, choreFailed: true);
    }
    if (node.chore.isNull || file == null || file.isEmpty) {
      // The exe sets the node done (status 3, 0x96e1e3) before it looks for
      // a chore, and builds an "Exchange-generated chore" only from the
      // exchange's lines (0x96ddc0 returns nothing without one): an empty
      // exchange plays nothing and is done at once.
      if (!node.entries.any((e) => e.type == 1)) return null;
      return _generatedChore(node);
    }
    final c = session.playChore(file, priority: priority);
    return c == null ? null : ExchangeController(c);
  }

  /// An exchange with lines and no chore: the exe builds an "Exchange-
  /// generated chore" (0x96ddc0) and plays it at 9900 (controller flag
  /// 0x400000, 0x96e425). The S1 ones a named start reaches (Ep101's
  /// amb_callReuben and logic_checkPreCrafting, Ep106's IVOR "Hoo. Hoooo."
  /// in env_creepyMansionExterior cs_toTheWindow) have lines with no voice
  /// and no lipsync, and for those the chore is empty: the exe starts an
  /// unnamed chore at 9900, shows no subtitle and kills it two frames
  /// later, when its length-0 controller has finished and the exchange is
  /// done [ORACLE 2026-10-27, frames 763 → 765]. A line with a recording
  /// (only in unreached chains, Ep104 env_forestChasm) would need the
  /// generator's resource step traced (0x7c9140 per line), so it is named.
  static const generatedChoreName = 'Exchange-generated chore';

  FlowController? _generatedChore(
    ExchangeNode node, {
    bool choreFailed = false,
  }) {
    final slice = session.slice;
    for (final l
        in choreFailed
            ? const <ExchangeLine>[]
            : node.lines?.lines ?? const <ExchangeLine>[]) {
      final line = slice.lineById(l.langId);
      final voice = line?.voice ?? '${l.langId}';
      if (File('${slice.root}/audio/voice/$voice.mp3').existsSync() ||
          File('${slice.root}/audio/voice/$voice.ogg').existsSync()) {
        warn(
          'exchange ${node.id} builds a chore from line ${l.langId}, which '
          'has a recording (untraced: played empty)',
        );
      }
    }
    if (slice.cachedChore(generatedChoreName) == null) {
      slice.putChore(generatedChoreName, ChoreData.empty(generatedChoreName));
    }
    final c = session.playChore(generatedChoreName, priority: 9900);
    return c == null ? null : ExchangeController(c);
  }

  /// A Chore node (0x969730): looping per `mLooping` (controller flag
  /// 0x40); a chore with `mFlags & 2` fades in over 0.25 s (0x6eb480),
  /// otherwise it plays at once.
  @override
  FlowController? playChore(ChoreNode node, int priority) {
    final file = node.chore.file;
    if (node.chore.isNull || file == null || file.isEmpty) return null;
    final data = session.slice.chore(file);
    final c = session.playChore(file, priority: priority);
    if (c == null) return null;
    c.looping = node.looping;
    if (data != null && data.flags & 2 != 0) c.fadeIn(0.25);
    return ExchangeController(c);
  }

  @override
  void setIdle(
    String group,
    int slot,
    FlowHandle chore, {
    required int style,
    required double time,
  }) => session.runtime.idle.set(
    group,
    slot,
    chore.isNull ? null : chore.file,
    style: IdleStyle.of(style),
    time: time,
  );

  @override
  void clearIdleGroup(String group) => session.runtime.idle.clearGroup(group);

  @override
  void doString(String text) => session.lua.sm.doString(text);

  @override
  void callFunction(Object function, List<Object?> args) => session.lua.sm
      .start(function, [for (final a in args) a is int ? a.toDouble() : a]);

  /// 0x9708c0: `_ENV` = `{self = nil}` whose metatable sends `__index` and
  /// `__newindex` to the globals; started as a ScriptThread.
  @override
  FlowThread startScript(String text) {
    final lua = session.lua;
    final env = LuaTable()
      ..metatable = (LuaTable()
        ..set('__index', lua.vm.globals)
        ..set('__newindex', lua.vm.globals));
    final LuaClosure fn;
    try {
      fn = lua.vm.load(Uint8List.fromList(latin1.encode(text)), text, env: env);
    } on LuaLoadError catch (e) {
      warn('Script node: $e');
      return _Thread(null);
    }
    return _Thread(lua.sm.start(fn, const []));
  }

  @override
  List<String> visibilityResults(String chunk) =>
      session.lua.sm.doString(chunk);

  @override
  void warn(String message) => session.log('ScriptError: $message');
}

/// Rules' property access: agents by name, the Game Logic set when bound.
class SessionProperties implements PropertyAccess {
  SessionProperties(this.session);
  final GameSession session;

  /// `GameLogicSetAgent`'s agent name.
  String? gameLogicAgent;

  @override
  bool get hasGameLogic => gameLogicAgent != null;

  @override
  bool hasAgent(String agent) => session.scenes.findAgent(agent) != null;

  @override
  FlowProp? get(String? agent, int key) {
    final name = agent ?? gameLogicAgent;
    if (name == null) return null;
    final v = session.agentProps(name).get(key);
    return v == null ? null : FlowProp(FlowSym(key), v.type, v.value);
  }

  @override
  void set(String? agent, FlowProp value) {
    final name = agent ?? gameLogicAgent;
    if (name == null) return;
    final s = session.agentProps(name);
    // An existing key (here or in a parent) takes the value as a local
    // override, equivalence-guarded; a missing one is created.
    if (s.has(value.key.crc)) {
      s.set(value.key.crc, value.value);
    } else {
      s.setLocal(value.key.crc, value.type, value.value);
    }
  }
}
