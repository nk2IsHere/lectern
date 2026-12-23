// The pipeline states of a look made ahead of play, those of the scene that
// comes next first.
import 'dart:async';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:mcsm_look/mcsm_look.dart';

import 'frame_programs.dart';
import 'state_maker.dart';

/// Makes the states of a look's scenes a few at a time, off the UI thread. A
/// state that the driver has in its cache is ready at once.
final class LookStates extends ChangeNotifier {
  /// Asks for states with [ask] every [tick].
  LookStates(
    this._ask, {
    this.tick = const Duration(milliseconds: 8),
    Stopwatch? clock,
  }) : _clock = clock ?? Stopwatch();

  /// The states of this run of the player, made with [FramePrograms.loaded],
  /// which has to be there before [start].
  static final shared = LookStates(
    (states) => (_maker ??= StateMaker(FramePrograms.loaded!)).ask(states),
  );
  static StateMaker? _maker;

  final List<StateProgress> Function(List<PipelineState> states) _ask;
  final Duration tick;

  /// Receives a line with the counts and the time of each finished work.
  void Function(String line)? log;

  /// The most states that the engine makes at a time in the menu and in play.
  /// The engine has four threads for them, which a scene in play shares.
  static const inMenu = 8, inPlay = 2;

  /// True while a session plays.
  bool playing = false;

  /// The calls of [ready] that wait, during which nothing plays.
  int _holds = 0;

  List<PipelineState> _states = const [];
  Map<String, List<int>> _scenes = const {};

  /// The places of the states that wait, the next one last, and of those in the
  /// making.
  final _waiting = <int>[], _making = <int>[];
  final _done = <int>{};
  int _all = 0, _refused = 0;
  Timer? _timer;

  /// The time of this work so far.
  final Stopwatch _clock;
  int _shown = -1;

  /// True while states wait or are in the making.
  bool get busy => _timer != null;

  /// The time after which work counts as long. The states of a driver's cache
  /// take less.
  static const long = Duration(seconds: 1);

  /// The count of the states made and of all while the work takes long, else
  /// null.
  ({int done, int all})? get progress =>
      !busy || _clock.elapsed < long ? null : (done: _done.length, all: _all);

  /// Makes the states of [scenes], places in [states] by scene. The states made
  /// before count when [states] is the same list.
  void start(List<PipelineState> states, Map<String, List<int>> scenes) {
    if (!identical(states, _states)) {
      _states = states;
      _done.clear();
      _making.clear();
      _refused = 0;
    }
    _scenes = scenes;
    _clock.reset();
    _line(const []);
  }

  /// Ends the work, such as when the look is switched off. The engine finishes
  /// what it began.
  void stop() {
    _waiting.clear();
    _scenes = const {};
    _end();
  }

  /// Puts the states of [scenes] before the others, in their order.
  void first(Iterable<String> scenes) {
    if (busy) _line(scenes);
  }

  /// Completes when the states of [scene] are made or after [limit].
  Future<void> ready(String scene, {required Duration limit}) async {
    final wanted = _scenes[scene];
    if (wanted == null || !busy) return;
    first([scene]);
    final clock = Stopwatch()..start();
    _holds++;
    while (busy && clock.elapsed < limit && !wanted.every(_done.contains)) {
      await Future<void>.delayed(tick);
    }
    _holds--;
  }

  void _line(Iterable<String> first) {
    final order = PipelineStateList.order(_scenes, first: first);
    _all = order.length;
    _waiting
      ..clear()
      ..addAll(
        order.reversed.where((i) => !_done.contains(i) && !_making.contains(i)),
      );
    if (_waiting.isEmpty && _making.isEmpty) {
      _end();
    } else {
      _clock.start();
      _timer ??= Timer.periodic(tick, (_) => _step());
    }
  }

  void _step() {
    final most = playing && _holds == 0 ? inPlay : inMenu;
    while (_making.length < most && _waiting.isNotEmpty) {
      _making.add(_waiting.removeLast());
    }
    final got = _ask([for (final i in _making) _states[i]]);
    for (var k = got.length - 1; k >= 0; k--) {
      if (got[k] == StateProgress.making) continue;
      if (got[k] == StateProgress.refused) _refused++;
      _done.add(_making.removeAt(k));
    }
    if (_waiting.isEmpty && _making.isEmpty) {
      log?.call(
        'look states: ${_done.length} of $_all made, $_refused refused, '
        '${_clock.elapsedMilliseconds} ms',
      );
      _end();
    } else if (progress case (:final done, :final all)) {
      // The listeners see whole percents.
      final percent = done * 100 ~/ all;
      if (percent == _shown) return;
      _shown = percent;
      notifyListeners();
    }
  }

  void _end() {
    _timer?.cancel();
    _timer = null;
    _clock.stop();
    if (_shown < 0) return;
    _shown = -1;
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}
