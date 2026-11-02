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
      // cvttss2si: truncation toward zero (0x96e329). DlgManager+0x40 holds
      // the instance only around the Chore::Play (0x96e258 / 0x96e34d), so
      // the chore's lines are tagged with it (LanguageRes 0x626ef0).
      m.lastExchangeInstance = inst.ctx.id;
      controller = host.playExchange(n, n.priority.truncate());
      m.lastExchangeInstance = -1;
      if (controller == null) {
        // An exchange with neither a chore nor a line plays nothing in the
        // exe either (0x96e1e3, 0x96ddc0). A chore handle with no name is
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

/// Chore (0x969730): plays `mChore` like an Exchange plays its own, with
/// the ChorePlayer slots (tick 0x7d3fc0, Stop 0x7d4010, pause/resume
/// 0x7d3f90/0x7d3fa0). Mode 2: done at once, uncounted; mode 3: counted,
/// done. Run mode, status 1: count; a chore that doesn't load is done (status
/// 3 is set first, 0x96985e); otherwise `DlgManager+0x40` = the instance id
/// for the play and −1 after it [0x96991c, 0x9699d2], `Chore::Play` at
/// `mPriority` (an int, +0xe4), looping per `mLooping` (+0xe8), the
/// controller registered as current (0x7d4220), status 2. Done once the
/// controller's finished flag (0x1000) is set, as an Exchange: a looping
/// chore never finishes, so its node holds the chain until a jump, stop or
/// `DlgStop` retires it (Stop + Kill, no fade).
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
