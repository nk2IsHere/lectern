// Exchange and Chore nodes: a chore played under the dialog.
part of '../node_instances.dart';

class ExchangeInstance extends NodeInstance {
  ExchangeInstance(super.inst, super.dlg, ExchangeNode super.node);
  FlowController? controller;

  @override
  int step() {
    if (mode != 1) return _evaluated(this);
    if (status == 1) {
      count();
      final n = node as ExchangeNode;
      // The priority truncates toward zero, as the exe converts it.
      // DlgManager+0x40 holds the instance only around the Chore::Play, so
      // the chore's lines are tagged with it.
      m.lastExchangeInstance = inst.ctx.id;
      controller = host.playExchange(n, n.priority.truncate());
      m.lastExchangeInstance = -1;
      if (controller == null) {
        // An exchange with neither a chore nor a line plays nothing in the
        // exe either. A chore handle with no name is
        // one no file of the install answers (the slicer names every one):
        // missing to the game too, so not warned (Ep108 env_arenaWalls
        // 64e4075af2bcdd37, chore e7c78a30f14d8471, no lines).
        if ((!n.chore.isNull && (n.chore.file ?? '').isNotEmpty) ||
            n.entries.any((e) => e.type == 1)) {
          host.warn(
            'exchange ${n.id.toRadixString(16)} played nothing (${n.chore})',
          );
        }
        return 3;
      }
      inst.ctx.controller = controller;
      final seen = m.onExchangePlayed;
      if (seen.isNotEmpty) {
        final last =
            !inst.nested &&
            identical(inst.current, this) &&
            inst.pending.isEmpty;
        for (var i = 0; i < seen.length; i++) {
          seen[i](dlg, n, inst.ctx.id, controller!, last: last);
        }
      }
      return 2;
    }
    return controller!.finished ? 3 : 2;
  }

  @override
  void stop() {
    final c = controller;
    if (c != null && !c.finished) c.stopAndKill();
  }

  @override
  void pause() => controller?.pause();

  @override
  void resume() => controller?.resume();
}

/// Chore: plays `mChore` like an Exchange plays its own. Mode 2: done at
/// once, uncounted; mode 3: counted, done. Run mode: counts; a chore that
/// doesn't load is done; otherwise it plays at `mPriority` and is done once
/// the controller finishes, so a looping chore holds the chain until a jump,
/// stop or `DlgStop` retires it (Stop + Kill, no fade; see
/// formats/telltale/dialog-runtime.md, "Chore").
class ChoreInstance extends NodeInstance {
  ChoreInstance(super.inst, super.dlg, ChoreNode super.node);
  FlowController? controller;

  @override
  int step() {
    if (mode == 2) return 3;
    if (mode == 3) {
      if (status == 1) count();
      return 3;
    }
    if (status == 1) {
      count();
      final n = node as ChoreNode;
      if (n.chore.isNull) return 3;
      m.lastExchangeInstance = inst.ctx.id;
      controller = host.playChore(n, n.priority);
      m.lastExchangeInstance = -1;
      if (controller == null) {
        host.warn('chore node ${u64Decimal(n.id)} played nothing (${n.chore})');
        return 3;
      }
      inst.ctx.controller = controller;
      return 2;
    }
    return controller!.finished ? 3 : 2;
  }

  @override
  void stop() {
    final c = controller;
    if (c != null && !c.finished) c.stopAndKill();
  }

  @override
  void pause() => controller?.pause();

  @override
  void resume() => controller?.resume();
}
