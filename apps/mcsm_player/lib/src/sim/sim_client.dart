// The player's handle on the game simulation: the same calls
// whether the SimHost runs in this isolate (inline: capture, headless, the
// --sim=inline fallback) or on its own (real time).
import 'dart:async';

import 'package:mcsm_audio/mcsm_audio.dart' show AudioSink;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show EventLog;

import '../app/debug/fast_forward.dart';
import '../app/debug/game_info.dart';
import 'sim_host.dart';

/// The game simulation as the player's UI side sees it.
abstract class SimClient {
  /// The sim runs in this isolate: [tick], [snapshot] and [after] answer at
  /// once (no await, as when the player stepped the game itself), and [post]
  /// applies an op at once.
  bool get inline;

  /// The sim's own event log when it is shared (inline), else null (the
  /// view's log is a replica fed by tails).
  EventLog? get sharedLog;

  /// An input op: applied now (inline) or before the next tick.
  void post(InputOp op);

  /// The game's state without a tick (after the open or a fast-forward).
  FutureOr<FrameSnapshot> snapshot();

  /// One game frame of [dt] seconds.
  FutureOr<FrameSnapshot> tick(double dt);

  /// After the scene hosts synced: the audio bridge; the sim sections timed
  /// and, with [trace], the run trace's game fields.
  FutureOr<AfterFrame> after({bool trace = false});

  /// Whether the run plays an input script (it passes the input gate).
  bool get scripted;

  /// The game's answers for drawing now (inline: at each apply, as the
  /// player read them in one isolate).
  FutureOr<DrawFrame> draw(DrawRequest req);

  /// The audio bridge into [output] (real time) or lockstep (capture).
  void startAudio(AudioSink? output);

  Future<FastForwardResult> fastForward(
    FastForwardTarget target, {
    void Function(double time)? onProgress,
  });
  Future<List<InfoSection>> info();
  Future<List<(String, String)>> gameSaves();
  Future<String?> routeLines();
  void recordTo(String path);
  Future<String> dump(
    String runDir, {
    List<int>? screenshot,
    List<String> notes,
  });
  Future<String?> saveHere(String runDir);
  Future<void> branch(String slot, String script);
  Future<List<String>> captureReport(String outDir);
  Future<int> engineProblems();
  Future<String> eventsJson();
  Future<void> close();
}

/// The sim in this isolate.
class InlineSim implements SimClient {
  InlineSim(this.host);
  final SimHost host;

  @override
  bool get inline => true;

  @override
  EventLog? get sharedLog => host.game.runtime.log;

  @override
  void post(InputOp op) => host.input([op]);

  @override
  FrameSnapshot snapshot() => host.snapshot();

  @override
  FrameSnapshot tick(double dt) => host.tick(dt);

  @override
  AfterFrame after({bool trace = false}) => host.after(trace: trace);

  @override
  bool get scripted => host.script != null;

  @override
  DrawFrame draw(DrawRequest req) => host.draw(req);

  @override
  void startAudio(AudioSink? output) => host.startAudio(output);

  @override
  Future<FastForwardResult> fastForward(
    FastForwardTarget target, {
    void Function(double time)? onProgress,
  }) => host.fastForward(target, onProgress: onProgress);

  @override
  Future<List<InfoSection>> info() async => host.info();

  @override
  Future<List<(String, String)>> gameSaves() async => host.gameSaves();

  @override
  Future<String?> routeLines() async => host.routeLines();

  @override
  void recordTo(String path) => host.recordTo(path);

  @override
  Future<String> dump(
    String runDir, {
    List<int>? screenshot,
    List<String> notes = const [],
  }) async => host.dump(runDir, screenshot: screenshot, notes: notes);

  @override
  Future<String?> saveHere(String runDir) async => host.saveHere(runDir);

  @override
  Future<void> branch(String slot, String script) async =>
      host.branch(slot, script);

  @override
  Future<List<String>> captureReport(String outDir) async =>
      host.captureReport(outDir);

  @override
  Future<int> engineProblems() async => host.engineProblems;

  @override
  Future<String> eventsJson() async => host.eventsJson();

  @override
  Future<void> close() async => host.close();
}
