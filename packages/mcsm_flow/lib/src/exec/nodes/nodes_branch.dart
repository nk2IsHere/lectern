// Jump and Conditional nodes, and the jump target walk.
part of '../node_instances.dart';

/// `DlgNodeJump::GetTarget` (see formats/telltale/dialog-runtime.md,
/// "Target").
(FlowDoc, FlowNode)? jumpTarget(DlgManager m, FlowDoc dlg, JumpNode j) {
  switch (j.targetClass) {
    case 1:
      final d = j.jumpToDlg.isNull ? dlg : (m.host.dialog(j.jumpToDlg) ?? dlg);
      if (j.jumpToName.crc == 0) return null;
      final n = d.nodesNamed(j.jumpToName.crc).firstOrNull;
      return n == null ? null : (d, n);
    case 2:
      final p = parentOf(dlg, j);
      return p == null ? null : (dlg, p);
    case 3:
      final p = parentOf(dlg, j);
      var n = p == null ? null : dlg.node(p.next.id);
      for (var guard = 0; n != null && guard <= dlg.nodes.length; guard++) {
        if (n is WaitNode) {
          final t = dlg.node(n.next.id);
          return t == null ? null : (dlg, t);
        }
        n = dlg.node(n.next.id);
      }
      return null;
    default:
      return null;
  }
}

/// The node owning the child chain [n] is in: walk `prev` to the chain head
/// (a child id), then the node whose child it is. Minecraft2.exe returns
/// there whatever the child's `parent` link names: a choices node whose
/// children were copied from another keeps their links to the original, or
/// to no node of the dialog, and the return still lands after the owner
/// (BeaconTown's farewell choices [ORACLE2 ep201 BeaconTown cs_Enter], the
/// rival treasure room's sneak talk [ORACLE2 ep201 Rival Town]). No S1
/// dialog has such a child under a jump to its parent.
FlowNode? parentOf(FlowDoc dlg, FlowNode n) {
  var id = n.prev.id;
  for (var guard = 0; guard <= dlg.nodes.length; guard++) {
    final p = dlg.node(id);
    if (p == null) break;
    id = p.prev.id;
  }
  for (final o in dlg.nodes) {
    for (final c in nodeChildren(o)) {
      if (c.id == id) return o;
    }
  }
  return null;
}

class _Jump extends NodeInstance {
  _Jump(super.inst, super.dlg, JumpNode super.node);
  JumpNode get _j => node as JumpNode;
  Organizer? _nested;
  DlgCommand? _return;

  @override
  int step() {
    final j = _j;
    if (status == 1) {
      // Behaviours 1 and 3 count in every mode; 2 in modes 1, 3.
      if (j.behavior != 2 || mode != 2) count();
      if (mode == 1) m.noteExecuted(j.visibility, j.id);
      if (j.behavior == 3) {
        inst.ctx.queue.post(
          _return = DlgCommand(DlgCommandType.ret, owner: this),
        );
        return 2;
      }
      final t = jumpTarget(m, dlg, j);
      if (t == null) return 3;
      final (d, target) = t;
      if (j.visibilityBehavior == 2) {
        // A throw-away instance of the target, then its visibility.
        final probe = createNodeInstance(inst, d, target);
        final visible = m.isVisible(target.visibility, target.id);
        probe.release();
        if (!visible) return 3;
      }
      if (j.behavior == 2) {
        _nested = Organizer(inst.ctx, 1 | 4, d, target);
        return _nested!.step() ? 3 : 2;
      }
      if (j.behavior != 1) {
        host.warn(
          'jump behaviour ${j.behavior} at ${u64Decimal(j.id)} is unknown',
        );
        return 3;
      }
      inst.ctx.queue.post(
        DlgCommand(DlgCommandType.jump, dlg: d, target: target.id),
      );
      return 2;
    }
    if (_nested != null) return _nested!.step() ? 3 : 2;
    if (_return != null && identical(inst.ctx.queue.head, _return)) {
      inst.ctx.queue.pop();
      return 3;
    }
    return 2;
  }

  @override
  void stop() => _nested?.stop();

  @override
  NodeInstance get leaf => _nested?.inst.current?.leaf ?? this;
}

class _Conditional extends NodeInstance {
  _Conditional(super.inst, super.dlg, ConditionalNode super.node);
  Organizer? _nested;

  @override
  int step() {
    if (status == 1) {
      if (mode != 2) count();
      for (final c in (node as ConditionalNode).cases) {
        if (!m.isVisible(c.visibility, c.id, dlg: dlg)) continue;
        final first = dlg.node(c.link.id);
        if (first == null) continue;
        if (mode != 2) {
          m.callbacks.fireNode(
            host,
            begin: true,
            type: 23,
            dlg: dlg,
            objectId: c.id,
            instance: 0,
            count: 0,
          );
          m.noteExecuted(c.visibility, c.id);
        }
        inst.ctx.finder?.onVisitChild?.call(dlg, c);
        _nested = Organizer(inst.ctx, 0, dlg, first);
        return _nested!.step() ? 3 : 2;
      }
      return 3;
    }
    return (_nested?.step() ?? true) ? 3 : 2;
  }

  @override
  void stop() => _nested?.stop();

  @override
  NodeInstance get leaf => _nested?.inst.current?.leaf ?? this;
}
