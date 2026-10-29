// Subtitles: one per LanguageRes resource of a playing chore, with Lua
// callbacks on its active window (REPORT-api-dialog §C; Subtitle 0x6d9600,
// Update 0x6d9fe0, ClearController 0x6da4d0).
import 'package:mcsm_snap/mcsm_snap.dart';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_flow/mcsm_flow.dart' show stripDirections;

/// One subtitle: its id, the resource binding and line, and its state.
class Subtitle {
  Subtitle(
    this.id,
    this.binding,
    this.root,
    this.line, {
    this.dialogInstance = -1,
  });
  final int id;
  final ResourceBinding binding;
  final Controller root;
  final VoiceLine? line;

  /// The controller's "dialog_instance" (subtitle +0x28, 0x6daa64): the
  /// dialog instance whose Exchange or Chore node played the chore
  /// (`DlgManager+0x40` while the LanguageRes was added, 0x626ef0), else −1.
  /// GameDialog.lua's ActivateChoice waits for the current subtitle when it
  /// is the running dialog's, so a choice lets the line finish [EXE; ORACLE
  /// 2026-10-23: Ep102 cs_mapActivated, SubtitleGetDlgInstanceID = the
  /// dialog's id]. (The old Dialog System's `[0xdd5b10]` path, 0x62f6c9,
  /// never runs in S1.)
  final int dialogInstance;

  /// The resource's window is active (contribution > 0), and was at the
  /// last update.
  bool active = false, shown = false;

  int get _resFlags => binding.resource.flags;
  bool get beginsSequence => _resFlags & 0x100 != 0;
  bool get endsSequence => _resFlags & 0x200 != 0;

  /// The localized text.
  String get text => line?.text ?? '';
  String get speaker => line?.speaker ?? '';

  /// 0x6d9710: "Hide Subtitles" (4), or "Is Silent" (0x10) on a chore that
  /// isn't Exchange-generated (S1 plays none).
  bool get hidden {
    final f = line?.flags ?? 0;
    return f & 4 != 0 || f & 0x10 != 0;
  }

  /// The create/destroy gate: not hidden, and text left after the strip.
  bool get calls => !hidden && stripDirections(text).isNotEmpty;
}

/// The subtitles and their four callback slots.
class SubtitleManager {
  SubtitleManager(this.slice, this.call, {int Function()? dialogInstance})
    : _dialogInstance = dialogInstance ?? (() => -1);
  final SliceIndex slice;

  /// `DlgManager+0x40` now (−1 outside an Exchange or Chore node's play).
  final int Function() _dialogInstance;

  /// Runs a Lua callback as a new ScriptThread with the subtitle id.
  final void Function(Object fn, int id) call;

  /// Live subtitles by id, and newest first (the Periodic list's order).
  final byId = <int, Subtitle>{};
  final _order = <Subtitle>[];
  final _byBinding = <ResourceBinding, Subtitle>{};
  int _next = 1;
  final _speakers = <String>{};

  /// The callback slots (`SubtitleSet*Callback`: each replaces).
  Object? onCreate, onDestroy, onBeginSequence, onEndSequence;

  /// A snapshot of the live subtitles and the callback slots.
  void snapWrite(SnapWriter w) {
    w
      ..map(byId, w.int_, w.ref)
      ..list(_order, w.ref)
      ..map(_byBinding, w.ref, w.ref)
      ..int_(_next)
      ..strs(_speakers)
      ..value(onCreate)
      ..value(onDestroy)
      ..value(onBeginSequence)
      ..value(onEndSequence);
  }

  void snapRead(SnapReader r) {
    r.mapInto(byId, r.int_, r.ref<Subtitle>);
    r.listInto(_order, r.ref<Subtitle>);
    r.mapInto(_byBinding, r.ref<ResourceBinding>, r.ref<Subtitle>);
    _next = r.int_();
    r.setInto(_speakers, r.str);
    onCreate = r.value();
    onDestroy = r.value();
    onBeginSequence = r.value();
    onEndSequence = r.value();
  }

  /// A subtitle's death callback (a snapshot's recipe).
  void Function() snapDied(Subtitle s) =>
      snapFn(() => _died(s), 'game.subtitleDied', [this, s]);

  /// `Chore::Play` → LanguageRes AddToChoreInst (0x62f640): a subtitle per
  /// LanguageRes resource, ids from 1 skipping live ones.
  void chorePlayed(ChoreInst inst) {
    final dialog = _dialogInstance();
    for (final b in _bindings(inst)) {
      if (b.resource.kind != ResourceKind.languageRes) continue;
      final s = Subtitle(
        _allocate(),
        b,
        inst.controller,
        slice.line(b.resource.nameCrc),
        dialogInstance: dialog,
      );
      byId[s.id] = s;
      _order.insert(0, s);
      _byBinding[b] = s;
      // ClearController on the controller's death (+0x90, 0x6d93f0).
      inst.controller.onFinished.add(snapDied(s));
    }
  }

  static Iterable<ResourceBinding> _bindings(ChoreInst inst) sync* {
    for (final b in inst.bindings) {
      yield b;
      final n = b.nested;
      if (n != null) yield* _bindings(n);
    }
  }

  int _allocate() {
    while (true) {
      final id = _next;
      _next = _next >= 0x7fffffff ? 1 : _next + 1;
      if (!byId.containsKey(id)) return id;
    }
  }

  /// The chore engine's resource window events.
  void onEvent(ChoreEvent e) {
    if (e.kind != ResourceKind.languageRes) return;
    final s = _byBinding[e.binding];
    if (s != null) s.active = e is ResourceStarted;
  }

  /// The Subtitle Periodic (frame step 19, ahead of the DlgManager): the
  /// window's edges call create/destroy (and the sequence callbacks).
  void update() {
    for (final s in [..._order]) {
      if (!s.shown && s.active) {
        s.shown = true;
        if (s.beginsSequence) _beginSequence(s);
        if (s.calls) _call(onCreate, s);
      } else if (s.shown && !s.active) {
        s.shown = false;
        if (s.calls) _call(onDestroy, s);
        if (s.endsSequence) _endSequence(s);
      }
    }
  }

  void _died(Subtitle s) {
    if (s.shown) {
      s.shown = false;
      if (s.calls) _call(onDestroy, s);
      if (s.endsSequence) _endSequence(s);
    }
    byId.remove(s.id);
    _order.remove(s);
    _byBinding.remove(s.binding);
  }

  /// 0x6d9ed0: only when no speaker is active and the subtitle isn't hidden.
  void _beginSequence(Subtitle s) {
    if (_speakers.isEmpty && !s.hidden) _call(onBeginSequence, s);
    _speakers.add(s.speaker);
  }

  /// INFERRED as the mirror of begin: the speaker leaves; the callback when
  /// none is left.
  void _endSequence(Subtitle s) {
    _speakers.remove(s.speaker);
    if (_speakers.isEmpty && !s.hidden) _call(onEndSequence, s);
  }

  void _call(Object? fn, Subtitle s) {
    if (fn != null) call(fn, s.id);
  }

  /// A Lua reset drops the engine's callback refs.
  void clearCallbacks() =>
      onCreate = onDestroy = onBeginSequence = onEndSequence = null;
}
