// The way through the game for the tool beside it. Steps to the next cut run
// the game's own logic ahead. Scenes start from the episode's shipped debug
// menu, and the way back replays the run's own recording. A start ends the
// session and its widgets, so what the next one needs is kept here.
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PhysicalKeyboardKey;
import 'package:mcsm_game/mcsm_game.dart' show DebugMenuEntry;
import 'package:mcsm_ui/mcsm_ui.dart' show UiJump, UiJumps;

import '../debug/fast_forward.dart';

/// What the jumps need of the player.
abstract interface class JumpHost {
  /// The episode's points of its debug menu, or null while they are read.
  /// [onRead] runs once they are known.
  List<DebugMenuEntry>? points(VoidCallback onRead);

  /// The scene on the screen without its `.scene`, or null.
  String? get shownScene;

  /// Runs the game to [target] without drawing it.
  Future<FastForwardResult> runTo(FastForwardTarget target);

  /// The run's recording so far, or null for a run without one.
  Future<String?> recording();

  /// Brings a held game's frame up to the place it has reached.
  void showHeld();

  /// Starts the episode again at [point].
  void startAt(DebugMenuEntry point);

  /// Starts the episode again along [recording] to the game time [time].
  void replayTo(String recording, double time);
}

/// The way through the running game.
class LookJumps extends ChangeNotifier implements UiJumps {
  LookJumps(this._host) {
    if (!_carried) forget();
    _carried = false;
  }
  final JumpHost _host;

  /// The game times at which the run's shots began. A replay goes through the
  /// same ones.
  static final _cuts = <double>[];

  /// The point of the last start, in [_points].
  static int? _point;

  /// Whether the next session takes the fields above and opens the tool.
  static bool _carried = false;

  /// Whether the session before asked for the tool to open again.
  static bool get reopens => _reopens;
  static bool _reopens = false;

  /// Forgets the run before.
  static void forget() {
    _cuts.clear();
    _point = null;
  }

  /// Takes a cut at the game time [time]. The first frame after a run ahead
  /// shows its cut once more.
  void cut(double time) {
    if (_cuts.isNotEmpty && time - _cuts.last < cutGap) return;
    _cuts.add(time);
  }

  /// The step of the key [key], or null. The three keys lie side by side on
  /// every keyboard, whatever its layout prints on them. A laptop can lack
  /// Page Up and Page Down.
  static UiJump? stepOf(PhysicalKeyboardKey key, {required bool shift}) =>
      switch (key) {
        PhysicalKeyboardKey.comma => shift ? UiJump.lastScene : UiJump.lastCut,
        PhysicalKeyboardKey.period => shift ? UiJump.nextScene : UiJump.nextCut,
        PhysicalKeyboardKey.slash => shift ? UiJump.farAhead : UiJump.ahead,
        PhysicalKeyboardKey.pageUp => UiJump.lastScene,
        PhysicalKeyboardKey.pageDown => UiJump.nextScene,
        _ => null,
      };

  /// The tool is open again.
  void opened() => _reopens = false;

  @override
  Listenable get changes => this;

  List<DebugMenuEntry>? _all;
  List<DebugMenuEntry>? get _points => _all ??= _host
      .points(notifyListeners)
      ?.where((p) => p.script != null)
      .toList();

  @override
  List<String>? get scenes => switch (_points) {
    null => null,
    final all => [for (final p in all) p.text],
  };

  @override
  int? get at {
    final all = _points, scene = _host.shownScene;
    if (all == null || scene == null) return _point;
    final from = _point ?? 0;
    bool shows(int i) => i < all.length && isOf(all[i].script!, scene);
    if (_point != null && shows(from)) return _point;
    for (var k = 0; k < all.length; k++) {
      final i = (from + k) % all.length;
      if (shows(i)) return i;
    }
    return _point;
  }

  /// Whether the script [script] of a point runs the scene [scene].
  @visibleForTesting
  static bool isOf(String script, String scene) {
    String bare(String s) => s
        .toLowerCase()
        .replaceFirst(RegExp(r'^adv_'), '')
        .replaceFirst(RegExp(r'\.lua$'), '');
    return bare(script) == bare(scene);
  }

  @override
  String? get busy => _busy;
  String? _busy;
  @override
  String? get note => _note;
  String? _note;

  void _say({String? busy, String? note}) {
    _busy = busy;
    _note = note;
    notifyListeners();
  }

  @override
  void jump(UiJump step) {
    if (_busy != null) return;
    switch (step) {
      case UiJump.nextCut:
        _ahead('next:cut', 'Going to the next cut…');
      case UiJump.ahead:
        _ahead('next:+10', 'Going on by 10 seconds…');
      case UiJump.farAhead:
        _ahead('next:+60', 'Going on by a minute…');
      case UiJump.lastCut:
        _back();
      case UiJump.lastScene || UiJump.nextScene:
        final all = _points;
        if (all == null) return _say(note: 'The scenes are still being read.');
        if (all.isEmpty) {
          return _say(note: 'This episode has no list of its scenes.');
        }
        final next = step == UiJump.nextScene;
        final i = at == null ? 0 : at! + (next ? 1 : -1);
        if (i < 0) return _say(note: 'This is the first scene of the episode.');
        if (i >= all.length) {
          return _say(note: 'This is the last scene of the episode.');
        }
        start(i);
    }
  }

  Future<void> _ahead(String target, String busy) async {
    _say(busy: busy);
    final FastForwardResult r;
    try {
      r = await _host.runTo(FastForwardTarget.skim(target));
    } catch (e) {
      return _say(note: 'The jump failed: $e');
    }
    r.cuts.forEach(cut);
    _host.showHeld();
    _say(
      note: switch (r.why) {
        'choice' => 'This choice wants an answer of yours.',
        'control' => 'You have control here. Walk on or go to the next scene.',
        'stalled' => 'The game waits for you here.',
        'slice end' => 'The episode ends here.',
        'limit' => 'No cut within 20 minutes.',
        _ when r.answers == 1 => 'Took the first answer of a choice.',
        _ when r.answers > 1 =>
          'Took the first answer of ${r.answers} choices.',
        _ => null,
      },
    );
  }

  Future<void> _back() async {
    if (_cuts.length < 2) {
      return _say(note: 'This is the first shot since the start.');
    }
    _say(busy: 'Going back to the last cut…');
    final String? recording;
    try {
      recording = await _host.recording();
    } catch (e) {
      return _say(note: 'The jump failed: $e');
    }
    if (recording == null) {
      return _say(note: 'This run keeps no recording, so it cannot go back.');
    }
    _cuts.removeLast();
    _carry();
    _host.replayTo(recording, _cuts.last);
  }

  @override
  void start(int i) {
    final all = _points;
    if (_busy != null || all == null || i < 0 || i >= all.length) return;
    _cuts.clear();
    _point = i;
    _carry();
    _say(busy: 'Starting ${all[i].text}…');
    _host.startAt(all[i]);
  }

  static void _carry() => _carried = _reopens = true;
}
