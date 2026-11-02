// The node instances' snapshot codecs.
part of '../node_instances.dart';

// --- Snapshots ---------------------------------------------------------------

/// Adds the codecs of the node instances (and their organizers, choices,
/// commands) to [reg].
void registerNodeInstanceSnap(SnapRegistry reg) {
  _registerNodeKindSnaps(reg);
  _registerDialogObjectSnaps(reg);
}

/// The node kinds' codecs: each instance by its dialog and node, then its
/// status and its kind's own state.
void _registerNodeKindSnaps(SnapRegistry reg) {
  void node<T extends NodeInstance>(
    String tag,
    T Function(DlgInstance inst, FlowDoc dlg, FlowNode node, SnapReader r)
    make, {
    void Function(SnapWriter w, T o)? writeNew,
    void Function(SnapWriter w, T o)? write,
    void Function(SnapReader r, T o)? read,
  }) => reg.codec<T>(
    tag,
    writeNew: (w, o) {
      w
        ..ref(o.inst)
        ..ref(o.dlg)
        ..int_(o.node.id);
      writeNew?.call(w, o);
    },
    make: (r) {
      final inst = r.ref<DlgInstance>();
      final dlg = r.ref<FlowDoc>();
      return make(inst, dlg, flowNode(dlg, r.int_()), r);
    },
    write: (w, o) {
      w.int_(o.status);
      write?.call(w, o);
    },
    read: (r, o) {
      o.status = r.int_();
      read?.call(r, o);
    },
  );

  node<_Simple>('flow.Simple', (i, d, n, _) => _Simple(i, d, n));
  node<_Exit>('flow.Exit', (i, d, n, _) => _Exit(i, d, n));
  node<_Logic>('flow.Logic', (i, d, n, _) => _Logic(i, d, n as LogicNode));
  node<_Script>(
    'flow.Script',
    (i, d, n, _) => _Script(i, d, n as ScriptNode),
    write: (w, o) => w.ref(o._thread),
    read: (r, o) => o._thread = r.ref<FlowThread?>(),
  );
  node<_Idle>('flow.Idle', (i, d, n, _) => _Idle(i, d, n as IdleNode));
  node<ExchangeInstance>(
    'flow.Exchange',
    (i, d, n, _) => ExchangeInstance(i, d, n as ExchangeNode),
    write: (w, o) => w.ref(o.controller),
    read: (r, o) => o.controller = r.ref<FlowController?>(),
  );
  node<ChoreInstance>(
    'flow.Chore',
    (i, d, n, _) => ChoreInstance(i, d, n as ChoreNode),
    write: (w, o) => w.ref(o.controller),
    read: (r, o) => o.controller = r.ref<FlowController?>(),
  );
  node<_Wait>(
    'flow.Wait',
    (i, d, n, r) => _Wait._snap(
      i,
      d,
      n as WaitNode,
      ConditionSetInstance.snapRead(r, flowManager(r), n.conditions),
    ),
    writeNew: (w, o) => o._set.snapWrite(w),
  );
  node<_Jump>(
    'flow.Jump',
    (i, d, n, _) => _Jump(i, d, n as JumpNode),
    write: (w, o) {
      w.ref(o._nested);
      w.ref(o._return);
    },
    read: (r, o) {
      o._nested = r.ref<Organizer?>();
      o._return = r.ref<DlgCommand?>();
    },
  );
  node<_Conditional>(
    'flow.Conditional',
    (i, d, n, _) => _Conditional(i, d, n as ConditionalNode),
    write: (w, o) => w.ref(o._nested),
    read: (r, o) => o._nested = r.ref<Organizer?>(),
  );
  node<_Choices>(
    'flow.Choices',
    (i, d, n, _) => _Choices(i, d, n as ChoicesNode),
  );
  node<_Sequence>(
    'flow.Sequence',
    (i, d, n, _) => _Sequence._snap(i, d, n as SequenceNode),
    write: (w, o) {
      w
        ..ref(o._nested)
        ..int_(o._cycles)
        ..int_(o._index)
        ..int_(o._uses)
        ..boolean(o._finished)
        ..intOrNull(o._finalShuffle)
        ..list(o._elems, (e) {
          w.int_(e.id);
          w.int_(e.remaining);
        });
    },
    read: (r, o) {
      o
        .._nested = r.ref<Organizer?>()
        .._cycles = r.int_()
        .._index = r.int_()
        .._uses = r.int_()
        .._finished = r.boolean()
        .._finalShuffle = r.intOrNull();
      r.listInto(o._elems, () => _Elem(r.int_(), r.int_()));
    },
  );
  node<_Parallel>(
    'flow.Parallel',
    (i, d, n, _) => _Parallel._snap(i, d, n as ParallelNode),
    write: (w, o) {
      w.list(o._elements, (c) => w.int_(c.id));
      w.list(o._runs, w.ref);
    },
    read: (r, o) {
      r.listInto(o._elements, () => flowChild(o.dlg, r.int_()));
      r.listInto(o._runs, r.ref<Organizer>);
    },
  );
}

/// The codecs of nested runs, commands and choice registrations.
void _registerDialogObjectSnaps(SnapRegistry reg) {
  reg
    ..codec<Organizer>(
      'flow.Organizer',
      writeNew: (w, o) {
        w.ref(o.inst);
        w.int_(o.flags);
      },
      make: (r) => Organizer._snap(r.ref<DlgInstance>(), r.int_()),
      write: (w, o) => w.boolean(o.done),
      read: (r, o) => o.done = r.boolean(),
    )
    ..codec<DlgCommand>(
      'flow.Command',
      writeNew: (w, o) {
        w
          ..uint(o.type.index)
          ..ref(o.dlg)
          ..intOrNull(o.target)
          ..list(o.pending, (p) {
            w.ref(p.$1);
            w.int_(p.$2);
          })
          ..ref(o.owner);
      },
      make: (r) => DlgCommand(
        DlgCommandType.values[r.uint()],
        dlg: r.ref<FlowDoc?>(),
        target: r.intOrNull(),
        pending: r.list(() => (r.ref<FlowDoc>(), r.int_())),
        owner: r.ref<Object?>(),
      ),
    )
    ..codec<ChoiceRegistration>(
      'flow.ChoiceRegistration',
      writeNew: (w, o) {
        w.ref(o.dlg);
        w.int_(o.node.id);
      },
      make: (r) {
        final dlg = r.ref<FlowDoc>();
        return ChoiceRegistration(
          dlg,
          flowNode(dlg, r.int_()) as ChoicesNode,
          <ChoiceInstance>[],
        );
      },
      write: (w, o) => w.list(o.choices, w.ref),
      read: (r, o) => r.listInto(o.choices, r.ref<ChoiceInstance>),
    )
    ..codec<ChoiceInstance>(
      'flow.ChoiceInstance',
      writeNew: (w, o) {
        w
          ..ref(o.dlg)
          ..int_(o.child.id);
        final p = o.presentation;
        w.boolean(p != null);
        if (p != null) {
          // The dialog's own keys by their place (the live set shares them
          // with the dialog), anything else by value.
          w.map(p, w.int_, (fp) {
            final at = flowPropOrigin(o.dlg, fp);
            w.boolean(at != null);
            if (at != null) {
              w
                ..boolean(at.node)
                ..int_(at.id)
                ..uint(at.set)
                ..uint(at.index);
            } else {
              w
                ..int_(fp.key.crc)
                ..strOrNull(fp.key.name)
                ..str(fp.type)
                ..value(fp.value);
            }
          });
        }
        o.conditions.snapWrite(w);
      },
      make: (r) {
        final dlg = r.ref<FlowDoc>();
        final child = flowChild(dlg, r.int_());
        final presentation = r.boolean()
            ? r.map(
                r.int_,
                () => r.boolean()
                    ? flowPropAt(dlg, (
                        node: r.boolean(),
                        id: r.int_(),
                        set: r.uint(),
                        index: r.uint(),
                      ))
                    : FlowProp(
                        FlowSym(r.int_(), r.strOrNull()),
                        r.str(),
                        r.value(),
                      ),
              )
            : null;
        return ChoiceInstance.snapNew(
          dlg,
          child,
          ConditionSetInstance.snapRead(r, flowManager(r), child.conditions),
          presentation,
        );
      },
    );
}
