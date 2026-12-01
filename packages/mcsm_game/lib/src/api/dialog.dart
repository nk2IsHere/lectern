// The Dlg* bindings over the flow executor, Game Logic and RulesExecute
// (see formats/telltale/engine-api/dialog.md and dialog-choices.md).
import 'package:mcsm_flow/mcsm_flow.dart' hide f32;
import 'package:mcsm_lua/mcsm_lua.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import '../lua/objects.dart';
import '../lua/script_manager.dart';
import '../lua/script_thread.dart';
import '../scenes/schedule.dart';
import '../scenes/season.dart';
import '../session/session.dart';
import '../session/session_flow_host.dart';

/// The class names node and child Symbols carry (ToolDialog.lua's keys).
String _className(FlowDoc d, int id) {
  final n = d.node(id);
  if (n != null) return n.kind.json;
  for (final c in [
    for (final f in d.folders) ...f.children,
    for (final n in d.nodes) ...nodeChildren(n),
  ]) {
    if (c.id != id) continue;
    return switch (c.kind) {
      ChildKind.choice => 'Choice',
      ChildKind.preChoice => 'Pre-Choice',
      ChildKind.postChoice => 'Post-Choice',
      ChildKind.sequenceElement => 'Element',
      ChildKind.conditionalCase => 'Case',
      ChildKind.folder => 'Folder Child',
      ChildKind.parallelElement => 'PElement',
    };
  }
  return '';
}

/// The Dlg* bindings, `GameLogicGet`/`GameLogicSetAgent`, `RulesExecute`.
// alloc-setup: binds once; its closures are what the scripts call.
void bindDialogApi(LuaContext ctx) {
  final s = ctx.session;
  final m = s.dlg;
  final b = ctx.api.bind;
  final props = (m.host as SessionFlowHost).properties;
  bool truthy(Object? v) => v != null && v != false;
  int idArg(LuaThread L, int i) => (L.toNumber(i) ?? 0).truncate();

  FlowDoc? dlgOf(Object? v) => ctx.dlgOf(v);
  DlgStart? startOf(Object? v) => ctx.dlgStartOf(v);

  LuaTable dlgTable(FlowDoc d) => ctx.objects.handleTable(
    ctx.objects.handleRef(symbolOfLua(d.dlog), d.dlog),
  );

  String nodeIdText(int id) => 'dlg_id: ${u64Decimal(id)}';

  /// The node table (see formats/telltale/engine-api/dialog.md, "Dialog
  /// bindings"): "Node ID", "NodeID", "Dlog" and "Type" (a
  /// Symbol of the class name).
  LuaTable nodeTable(FlowDoc d, int nodeId) {
    final id = nodeIdText(nodeId);
    return LuaTable()
      ..set('Node ID', id)
      ..set('NodeID', id)
      ..set('Dlog', dlgTable(d))
      ..set(
        'Type',
        ctx.objects.symbols.push(symbolOfLua(_className(d, nodeId))),
      );
  }

  /// A DlgWait on [id]'s finished callbacks.
  int waitOn(LuaThread L, int id) =>
      ctx.sm.yieldOn(L, ScriptThread.dlgWait, (t) {
        final wait = DlgWait(ctx.sm, t);
        t.detach = wait.detachFn;
        m.onFinished(id, wait.finishedFn);
      });

  int run(LuaThread L) {
    final d = dlgOf(L.arg(1));
    final start = startOf(L.arg(2));
    L.setTop(0);
    return d == null || start == null ? -1 : m.run(d, start);
  }

  b('DlgRun', (L) {
    L.push(run(L).toDouble());
    return 1;
  });
  b('DlgRunAndWait', (L) {
    final id = run(L);
    return id < 0 ? 0 : waitOn(L, id);
  });
  b('DlgWait', (L) {
    final id = idArg(L, 1);
    L.setTop(0);
    return m.isRunning(id) ? waitOn(L, id) : 0;
  });
  b('DlgStop', (L) {
    final n = L.getTop();
    final id = idArg(L, 1);
    final fire = n == 2 ? truthy(L.arg(2)) : true;
    L.setTop(0);
    m.stop(id, fire: fire);
    return 0;
  });
  b('DlgStopAfterNodeCompletes', (L) {
    final n = L.getTop();
    final id = idArg(L, 1);
    final on = n == 2 ? truthy(L.arg(2)) : true;
    L.setTop(0);
    m.stopAfterNodeCompletes(id, on);
    return 0;
  });
  b('DlgIsRunning', (L) {
    L.push(m.isRunning(idArg(L, 1)));
    return 1;
  });
  b('DlgPause', (L) {
    m.setPaused(idArg(L, 1), true);
    return 0;
  });
  b('DlgResume', (L) {
    m.setPaused(idArg(L, 1), false);
    return 0;
  });
  // Preload.lua's Preload_Dialog: the node chain's chores are parsed ahead
  // on the job pool; unknown dialogs or nodes do nothing.
  b('DlgPreload', (L) {
    final p = s.preloader, schedule = s.scheduler;
    if (p == null && schedule == null) {
      L.setTop(0);
      return 0;
    }
    final d = dlgOf(L.arg(1));
    final start = startOf(L.arg(2));
    L.setTop(0);
    if (d == null || start == null) return 0;
    final (node, child) = m.resolve(d, start);
    p?.dialog(d, node, child);
    if ((node?.id ?? child?.link.id) case final id?) {
      schedule?.node(d.dlog, id, s.clock, NeedSource.preload);
    }
    return 0;
  });
  b('DlgSelectChoice', (L) {
    m.selectChoice(idArg(L, 1), idArg(L, 2));
    L.setTop(0);
    return 0;
  });
  b('DlgGetChoices', (L) {
    final id = idArg(L, 1);
    final timed = truthy(L.arg(2));
    final t = LuaTable();
    var i = 1;
    for (final e in m.choices(id, timed: timed)) {
      final first = e.firstLineLangId;
      final c = LuaTable()
        ..set('Choice ID', (e.choiceId ?? 0).toDouble())
        ..set('Choice Object ID', e.objectId)
        ..set(
          'First Line',
          luaString(
            stripDirections(
              first == null ? '' : (s.slice.lineById(first)?.text ?? ''),
            ),
          ),
        )
        ..set('Dlog', dlgTable(e.dlg));
      for (final p in e.props.values) {
        final name = p.key.crc == kChoiceDisplayText
            ? 'Choice Display Text'
            : 'Choice Icon';
        c.set(name, ctx.objects.pushTyped(p.type, p.value));
      }
      if (timed) {
        c
          ..set('Total', f32(e.total ?? -1))
          ..set('Remaining', f32(e.remaining ?? 10000));
      }
      t.setInt(i++, c);
    }
    L.push(t);
    return 1;
  });
  b('DlgGetCurPlaybackController', (L) {
    final c = m.currentPlaybackController(idArg(L, 1));
    L.push(c is ExchangeController ? ctx.controllerTable(c.controller) : null);
    return 1;
  });
  b('DlgGetCurrentDialog', (L) {
    final d = m.currentDialog(idArg(L, 1));
    L.push(d == null ? null : dlgTable(d));
    return 1;
  });
  b('DlgGetCurrentNode', (L) {
    final n = m.currentNode(idArg(L, 1));
    L.push(n == null ? null : nodeIdText(n.id));
    return 1;
  });
  b('DlgGetObjUserPropsValue', (L) {
    final d = dlgOf(L.arg(1));
    final start = startOf(L.arg(2));
    final key = ctx.objects.symbols.luaToSymbol(L.arg(3));
    L.setTop(0);
    if (d == null || start == null || key == 0) return 0;
    final (node, child) = m.resolve(d, start);
    final op = node?.props ?? child?.props;
    final user = op?.user;
    if (op == null || op.flags & 1 == 0 || user == null) {
      // A Choices child shipped without user props reads the Choice class
      // defaults (module_dlgProps_Choice.prop → dialog_choice.prop), so
      // GameDialog's "Choice - Index" is 0 and the round builds, as the
      // shipped game offers that round; the exe's code as traced returns
      // nothing here, so the mechanism is open [INF] (see formats/telltale/
      // engine-api/dialog.md, "User props of an object").
      if (node != null || child?.kind != ChildKind.choice) return 0;
      final v = s.runtime.props.resource(kChoiceClassProps)?.get(key);
      L.push(v == null ? null : ctx.objects.pushTyped(v.type, v.value));
      return 1;
    }
    for (final p in user.props) {
      if (p.key.crc == key) {
        L.push(ctx.objects.pushTyped(p.type, p.value));
        return 1;
      }
    }
    for (final h in user.parents) {
      final f = h.file;
      final v = f == null ? null : s.runtime.props.resource(f)?.get(key);
      if (v != null) {
        L.push(ctx.objects.pushTyped(v.type, v.value));
        return 1;
      }
    }
    L.push(null);
    return 1;
  });
  // DlgExchangeGetChore(dlg, node): the node's chore by name
  // (the Chore's mName, its file name) when the node is an Exchange
  // (dynamic cast) whose chore handle loads; else nil. SceneLoader.lua
  // sums ChoreGetLength over a node chain's exchanges with it.
  b('DlgExchangeGetChore', (L) {
    final d = dlgOf(L.arg(1));
    final start = startOf(L.arg(2));
    L.setTop(0);
    final node = d == null || start == null ? null : m.resolve(d, start).$1;
    final file = node is ExchangeNode && !node.chore.isNull
        ? node.chore.file
        : null;
    L.push(file != null && s.slice.chore(file) != null ? file : null);
    return 1;
  });
  b('DlgIsObjVisible', (L) {
    final d = dlgOf(L.arg(1));
    final start = startOf(L.arg(2));
    L.setTop(0);
    L.push(d != null && start != null && m.isObjVisible(d, start));
    return 1;
  });
  b('DlgEvaluateToNode', (L) {
    final d = dlgOf(L.arg(1));
    final start = startOf(L.arg(2));
    final type = L.toStr(3) ?? '';
    final update = truthy(L.arg(4));
    L.setTop(0);
    final r = d == null || start == null
        ? null
        : m.evaluate(d, start, type, update: update);
    if (r == null) {
      L.push(null);
      return 1;
    }
    L.push(nodeTable(r.dlg, r.nodeId));
    return 1;
  });
  // DlgCollectNodesOfType(dlg, start, type, update): the evaluation without
  // stopping; a list of node tables in visit order, or nil (see formats/
  // telltale/dialog-choices.md, "Evaluation runs (modes 2 and 3)").
  b('DlgCollectNodesOfType', (L) {
    final d = dlgOf(L.arg(1));
    final start = startOf(L.arg(2));
    final type = L.toStr(3) ?? '';
    final update = truthy(L.arg(4));
    L.setTop(0);
    final r = d == null || start == null
        ? null
        : m.collect(d, start, type, update: update);
    if (r == null) {
      L.push(null);
      return 1;
    }
    final t = LuaTable();
    for (var i = 0; i < r.length; i++) {
      t.setInt(i + 1, nodeTable(r[i].$1, r[i].$2));
    }
    L.push(t);
    return 1;
  });
  // DlgNodeGetChildNodes(dlg, node [, visibleOnly]): the node's children as
  // node tables (1..n, PreChoice, PostChoice), or nil (see formats/telltale/
  // dialog-choices.md, "Child nodes and choice display props");
  // ToolDialog's VisibleChildren / reticle verbs.
  b('DlgNodeGetChildNodes', (L) {
    final d = dlgOf(L.arg(1));
    final start = startOf(L.arg(2));
    final visibleOnly = L.getTop() == 3 && truthy(L.arg(3));
    L.setTop(0);
    final r = d == null || start == null
        ? null
        : m.childNodes(d, start, visibleOnly: visibleOnly);
    if (r == null) {
      L.push(null);
      return 1;
    }
    final t = LuaTable();
    for (final (k, c) in r) {
      final v = nodeTable(d!, c.id);
      switch (k) {
        case final int i:
          t.setInt(i, v);
        case final String name:
          t.set(name, v);
      }
    }
    L.push(t);
    return 1;
  });
  // DlgNodeGetNextNode(dlg, node): the node table of the node after it, or
  // nil (formats/s2/bindings.md, "Past CaveWonders"). S2's
  // Dialog_GetTextInChain walks a text chain with it (the end of the
  // episode's stats); GameApp.exe's is not traced (S1's scripts call it
  // only from tools), so there it stays a stub.
  b('DlgNodeGetNextNode', tracedIn: GameExe.minecraft2, (L) {
    final d = dlgOf(L.arg(1));
    final start = startOf(L.arg(2));
    L.setTop(0);
    final node = d == null || start == null ? null : m.resolve(d, start).$1;
    final next = node == null ? null : d!.node(node.next.id);
    L.push(next == null ? null : nodeTable(d!, next.id));
    return 1;
  });
  // DlgChoicesGetDisplayProps(dlg, choicesNode): per included choice,
  // "dlg_id: <id>" → its presentation keys (module_dlg_choice_
  // presentation.prop), typed; nil when none (see formats/telltale/
  // dialog-choices.md, "Child nodes and choice display props").
  b('DlgChoicesGetDisplayProps', (L) {
    final d = dlgOf(L.arg(1));
    final start = startOf(L.arg(2));
    L.setTop(0);
    final r = d == null || start == null
        ? null
        : m.choiceDisplayProps(d, start, {kChoiceDisplayText, kChoiceIcon});
    if (r == null) {
      L.push(null);
      return 1;
    }
    final t = LuaTable();
    for (final MapEntry(key: id, value: props) in r.entries) {
      final c = LuaTable();
      for (final p in props.values) {
        c.set(
          p.key.crc == kChoiceDisplayText
              ? 'Choice Display Text'
              : 'Choice Icon',
          ctx.objects.pushTyped(p.type, p.value),
        );
      }
      t.set(nodeIdText(id), c);
    }
    L.push(t);
    return 1;
  });
  b('DlgSetCallbackNodeBegin', (L) {
    m.setNodeCallback(
      begin: true,
      type: L.toStr(2) ?? '',
      function: L.toStr(1),
    );
    L.setTop(0);
    return 0;
  });
  b('DlgSetCallbackNodeEnd', (L) {
    m.setNodeCallback(
      begin: false,
      type: L.toStr(2) ?? '',
      function: L.toStr(1),
    );
    L.setTop(0);
    return 0;
  });

  /// `LUAFunction` by name, resolved at registration (a non-function is a
  /// ref that is never called).
  Object? fnRef(LuaThread L) {
    final f = ctx.vm.globals.get(L.toStr(1) ?? '');
    L.setTop(0);
    return f is LuaFunction ? f : null;
  }

  b('DlgAddCallbackDialogBegin', (L) {
    m.addDialogBeginCallback(fnRef(L));
    return 0;
  });
  b('DlgAddCallbackDialogEnd', (L) {
    m.addDialogEndCallback(fnRef(L));
    return 0;
  });
  b('DlgAddCallbackChoicesAvailable', (L) {
    m.addChoicesAvailableCallback(fnRef(L));
    return 0;
  });
  b('DlgClearRuntimeState', (L) {
    m.state.clear();
    return L.getTop();
  });
  b('GameLogicGet', (L) {
    L.setTop(0);
    final a = props.gameLogicAgent;
    L.push(a == null ? null : ctx.objects.handleTable(ctx.namedPropsRef(a)));
    return 1;
  });
  b('GameLogicSetAgent', (L) {
    final a = ctx.toAgent(L.arg(1));
    if (a != null) props.gameLogicAgent = a.name;
    L.setTop(0);
    return 0;
  });
  b('RulesExecute', (L) {
    final name = L.toStr(1);
    L.setTop(0);
    // No .rules resource is converted yet (none on the treehouse path).
    s.log(
      'ScriptError: RulesExecute($name): rules resources are not in the slice',
    );
    return 0;
  });

  // Traced in Minecraft2.exe only (formats/s2/bindings.md); on another exe
  // the names keep the bindings above or their stubs.
  final mc2 = ctx.api.tracedIn(GameExe.minecraft2);
  // DlgEvaluateGetNextChore(dlg, node): nil with no node, as the use paths
  // call it; else the chore of the first chore, exchange or idle node
  // (type ids 3, 4, 6) a mode-2 evaluation from the node reaches, by name
  // when it loads, or nil (formats/s2/bindings.md, "Pathing and movers").
  mc2('DlgEvaluateGetNextChore', (L) {
    final d = dlgOf(L.arg(1));
    final start = L.arg(2) == null ? null : startOf(L.arg(2));
    L.setTop(0);
    final r = d == null || start == null
        ? null
        : m.evaluateTypes(d, start, const {3, 4, 6}, update: false);
    final node = r == null ? null : m.resolve(r.dlg, DlgStartId(r.nodeId)).$1;
    final h = switch (node) {
      ExchangeNode(:final chore) || ChoreNode(:final chore) => chore,
      IdleNode(:final idle) => idle,
      _ => null,
    };
    final file = h == null || h.isNull ? null : h.file;
    L.push(file != null && s.slice.chore(file) != null ? file : null);
    return 1;
  });

  // DlgPreSelectChoice(dialog, choice id): the reticle's verb, chosen before
  // its choices show (DialogChoices.lua's pre-selected path). The exe's is
  // DlgSelectChoice's selection followed by a pass over the instance's
  // pending and active choices, so the verb's child runs in that frame
  // (formats/s2/bindings.md, "Past CaveWonders"). Unbound, the dialog waited
  // on a choice no UI showed.
  mc2('DlgPreSelectChoice', (L) {
    final id = (L.toNumber(1) ?? 0).truncate();
    final choice = (L.toNumber(2) ?? 0).truncate();
    L.setTop(0);
    s.dlg.preSelectChoice(id, choice);
    return 0;
  });
}

/// The Choice class's module props (GameDialog's CreateAssets parents
/// dialog_choice.prop under it).
const kChoiceClassProps = 'module_dlgProps_Choice.prop';

/// A thread's wait on a dialog's end (`DlgWait`): live until released or
/// detached; its two callbacks carry recipes for snapshots.
class DlgWait {
  DlgWait(this.sm, this.thread);
  final ScriptManager sm;
  final ScriptThread thread;
  bool live = true;

  late final void Function() detachFn = snapFn(
    () => live = false,
    'game.dlgWaitDetach',
    [this],
  );
  late final void Function() finishedFn = snapFn(
    _finished,
    'game.dlgWaitFinished',
    [this],
  );

  void _finished() {
    if (!live) return;
    live = false;
    sm.release(thread, ScriptThread.dlgWait);
  }
}
