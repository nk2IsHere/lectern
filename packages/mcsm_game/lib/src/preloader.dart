// The preloader (docs/superpowers/specs/2026-10-13-performance-design.md R4
// B-c): it feeds the slice's job pool from S1's own preload signals, so the
// chores and clips a frame asks for are already parsed. Loading never
// changes the game's logic: the synchronous getters serve the same data,
// and a miss still loads in place (a counted hitch).
import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:mcsm_jobs/mcsm_jobs.dart';

class Preloader {
  Preloader(this.slice, this.dialogs, {this.budgetBytes = 2 << 30});

  final SliceIndex slice;
  final Iterable<FlowDoc> Function() dialogs;

  /// The background warm's budget: the source sizes of the chores it has
  /// enqueued. Signalled preloads ignore it; nothing is ever evicted.
  final int budgetBytes;
  int _warmBytes = 0;

  /// Chores enqueued so far (diagnostics).
  int requested = 0;
  final _seen = <String>{};

  /// The sound resources (kind soundEvent or languageRes) of the chores it
  /// reaches: S1's preload package queues their sound event data and opens
  /// their voice lines too (`QueueSoundEventDataForPreload` 0x523060, the
  /// SoundData pump 0x79f150; research/2026-10-13/REPORT-audio-loading.md
  /// §2). A chore reached again asks again (the audio cache is scene
  /// scoped). Null: no audio preload.
  void Function(ResourceData r)? onAudio;

  /// `DlgPreload` (Preload.lua `Preload_Dialog`): the chores of the node
  /// chain from [node] (or [child]), at most [limit] nodes along `next` and
  /// child links. The exe walks "Preload - Seconds of Content" (default 5);
  /// chore lengths aren't known before loading, so a node count stands in
  /// (INFERRED; it only affects what is loaded early).
  void dialog(
    FlowDoc doc,
    FlowNode? node,
    FlowChild? child, {
    int limit = 32,
    JobPriority priority = JobPriority.preload,
  }) {
    final queue = <int>[];
    if (node != null) queue.add(node.id);
    if (child != null && !child.link.isNull) queue.add(child.link.id);
    final seen = <int>{};
    while (queue.isNotEmpty && seen.length < limit) {
      final id = queue.removeAt(0);
      if (!seen.add(id)) continue;
      final n = doc.node(id);
      if (n == null) continue;
      for (final file in _choresOf(n)) {
        choreFile(file, priority: priority);
      }
      if (!n.next.isNull) queue.add(n.next.id);
      for (final c in _childrenOf(n)) {
        if (!c.link.isNull) queue.add(c.link.id);
      }
      // A jump by name within the dialog continues at its target
      // (`DlgNodeJump::GetTarget` 0x635440, class 1): the content after it
      // is the target's (whether the exe's preload walk follows jumps is
      // INFERRED; a cutscene's exchanges are often chained by jumps).
      if (n case JumpNode(
        targetClass: 1,
        :final jumpToDlg,
        :final jumpToName,
      ) when jumpToDlg.isNull && jumpToName.crc != 0) {
        if (doc.nodesNamed(jumpToName.crc).firstOrNull case final t?) {
          queue.add(t.id);
        }
      }
    }
  }

  /// A warm-up of every chore the slice's dialogs name, at background
  /// priority, until [budgetBytes] of source has been enqueued.
  void warm() {
    for (final doc in dialogs()) {
      for (final n in doc.nodes) {
        for (final file in _choresOf(n)) {
          if (_warmBytes >= budgetBytes) return;
          choreFile(file, priority: JobPriority.background);
        }
      }
    }
  }

  /// Enqueues [file]; false when it already was (or the background budget
  /// is spent: the warm and what it chains stop there).
  bool choreFile(String file, {JobPriority priority = JobPriority.preload}) {
    final bg = priority == JobPriority.background;
    if (bg && _warmBytes >= budgetBytes) return false;
    if (!_seen.add(file.toLowerCase())) {
      _audioOfCached(file);
      return false;
    }
    // Parsed already (no prefetch callback follows): its sounds now.
    if (_audioOfCached(file)) return false;
    requested++;
    if (bg) _warmBytes += _sizeOf(file);
    _safely(() => slice.prefetchChore(file, priority: priority));
    return true;
  }

  /// Preloading is best-effort: a failure here never reaches the game.
  static void _safely(Future<void> Function() f) {
    try {
      f().catchError((Object _) {});
    } catch (_) {}
  }

  /// A chore's contents: its nested chores and its agents' clips (the
  /// engine's resolution: the agent's skeleton stem, 0x7e04f6 area).
  void chore(ChoreData c, {JobPriority priority = JobPriority.preload}) {
    try {
      _chore(c, priority);
    } catch (_) {
      // Best-effort (see [_safely]).
    }
  }

  /// [file]'s sounds (and its nested chores') when it is parsed already.
  bool _audioOfCached(String file) {
    if (onAudio == null) return false;
    final c = slice.cachedChore(file);
    if (c == null) return false;
    try {
      _audio(c, Set.identity());
    } catch (_) {
      // Best-effort (see [_safely]).
    }
    return true;
  }

  void _audio(ChoreData c, Set<ChoreData> seen) {
    if (!seen.add(c)) return;
    final f = onAudio!;
    for (final r in c.resources) {
      if (r.embeddedChore case final e?) _audio(e, seen);
      switch (r.kind) {
        case ResourceKind.soundEvent || ResourceKind.languageRes:
          f(r);
        case ResourceKind.chore when r.file != null:
          if (slice.cachedChore(r.file!) case final n?) _audio(n, seen);
        default:
      }
    }
  }

  void _chore(ChoreData c, JobPriority priority) {
    if (priority == JobPriority.background && _warmBytes >= budgetBytes) {
      return;
    }
    for (final r in c.resources) {
      if (r.embeddedChore case final e?) _chore(e, priority);
      if (r.kind case ResourceKind.soundEvent || ResourceKind.languageRes) {
        onAudio?.call(r);
      }
      final file = r.file;
      if (file == null) continue;
      if (r.kind == ResourceKind.chore) choreFile(file, priority: priority);
    }
    for (final a in c.agents) {
      final stem = slice.agent(a.name)?.skeleton;
      if (stem == null) continue;
      for (final i in a.resources) {
        if (i < 0 || i >= c.resources.length) continue;
        final r = c.resources[i];
        if (r.kind == ResourceKind.animation && r.file != null) {
          _safely(() => slice.prefetchClip(stem, r.file!, priority: priority));
        }
      }
    }
  }

  static Iterable<String> _choresOf(FlowNode n) sync* {
    final h = switch (n) {
      ExchangeNode(:final chore) => chore,
      ChoreNode(:final chore) => chore,
      IdleNode(:final idle) => idle,
      _ => null,
    };
    if (h?.file case final String f when f.isNotEmpty) yield f;
  }

  static List<FlowChild> _childrenOf(FlowNode n) => switch (n) {
    ChoicesNode(:final choices, :final preChoice, :final postChoice) => [
      ...preChoice,
      ...choices,
      ...postChoice,
    ],
    ConditionalNode(:final cases) => cases,
    SequenceNode(:final elements) => elements,
    ParallelNode(:final elements) => elements,
    _ => const [],
  };

  int _sizeOf(String file) {
    final f = File('${slice.root}/json/chore/$file.json');
    return f.existsSync() ? f.lengthSync() : 0;
  }
}
