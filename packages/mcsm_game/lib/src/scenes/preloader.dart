// The preloader: it feeds the slice's job pool from S1's own preload signals,
// so the chores and clips a frame asks for are already parsed. Loading never
// changes the game's logic: the synchronous getters serve the same data, and a
// miss still loads in place (a counted hitch).
import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_flow/mcsm_flow.dart' hide symbolOf;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_runtime/mcsm_runtime.dart' show Runtime;
import 'package:prismarine_jobs/prismarine_jobs.dart';

import '../lua/objects.dart' show symbolOfLua;

class Preloader {
  Preloader(
    this.slice,
    this.dialogs, {
    this.budgetBytes = 2 << 30,
    this.lookAheadBytes = 64 << 20,
  });

  final SliceIndex slice;
  final Iterable<FlowDoc> Function() dialogs;

  /// The background warm's budget: the source sizes of the chores it has
  /// enqueued. Signalled preloads ignore it; nothing is ever evicted.
  final int budgetBytes;
  int _warmBytes = 0;

  /// Whether [warm] ran: the budget bounds its background chores only; a
  /// scene read far ahead of its open asks at background priority too, and
  /// play's budget is 0.
  bool _warming = false;

  /// The dialog lookahead's memory budget per dialog instance: the chores
  /// ahead it keeps parsed, nearest first, total at most this many bytes of
  /// chore files (their clips come along).
  int lookAheadBytes;

  /// Whether the lookahead frees a choice's outcomes not taken
  /// (diagnostics turn it off to measure what it saves).
  bool freeing = true;

  /// Chores enqueued so far, and entries the lookahead freed (diagnostics).
  int requested = 0, evicted = 0;
  final _seen = <String>{};

  /// Chores some signal other than the lookahead asked for (S1's
  /// DlgPreload and ScenePreload, played chores and what they chain): never
  /// freed.
  final _pinned = <String>{};

  /// The chores each dialog instance's lookahead wants (lower-case).
  final _ahead = <int, Set<String>>{};

  /// The sound resources (kind soundEvent or languageRes) of the chores it
  /// reaches: S1's preload package queues their sound event data and opens
  /// their voice lines too (`QueueSoundEventDataForPreload` and the
  /// SoundData pump; see formats/telltale/sound-runtime.md, "Preloading").
  /// A chore reached again asks again (the audio cache is scene scoped).
  /// Null: no audio preload.
  void Function(ResourceData r)? onAudio;

  /// `DlgPreload` (Preload.lua `Preload_Dialog`): the chores of the node
  /// chain from [node] (or [child]), at most [limit] nodes along `next` and
  /// child links. The exe walks "Preload - Seconds of Content" (default 5);
  /// chore lengths aren't known before loading, so a node count stands in
  /// ([INF]; it only affects what is loaded early).
  ///
  /// [scene]: the scene whose agents play the chores when it is not added
  /// yet ([choreFile]).
  void dialog(
    FlowDoc doc,
    FlowNode? node,
    FlowChild? child, {
    int limit = 32,
    JobPriority priority = JobPriority.preload,
    String? scene,
  }) => _walk(
    doc,
    node,
    child,
    limit,
    (f) => choreFile(f, priority: priority, scene: scene),
  );

  /// The chores of the node chain from [node] (or [child]), nearest first.
  void _walk(
    FlowDoc doc,
    FlowNode? node,
    FlowChild? child,
    int limit,
    void Function(String file) visit, {
    List<int> then = const [],
    bool namedByLogic = false,
  }) {
    final queue = <int>[];
    if (node != null) queue.add(node.id);
    if (child != null && !child.link.isNull) queue.add(child.link.id);
    queue.addAll(then);
    final seen = <int>{};
    while (queue.isNotEmpty && seen.length < limit) {
      final id = queue.removeAt(0);
      if (!seen.add(id)) continue;
      final n = doc.node(id);
      if (n == null) continue;
      _choresOf(n).forEach(visit);
      if (!n.next.isNull) queue.add(n.next.id);
      for (final c in _childrenOf(n)) {
        if (!c.link.isNull) queue.add(c.link.id);
      }
      // A jump by name within the dialog continues at its target
      // (`DlgNodeJump::GetTarget`, class 1): the content after it is the
      // target's (whether the exe's preload walk follows jumps is [INF]; a
      // cutscene's exchanges are often chained by jumps).
      if (n case JumpNode(
        targetClass: 1,
        :final jumpToDlg,
        :final jumpToName,
      ) when jumpToDlg.isNull && jumpToName.crc != 0) {
        if (doc.nodesNamed(jumpToName.crc).firstOrNull case final t?) {
          queue.add(t.id);
        }
      }
      // A Logic node that sets a key to the name of a node in this dialog
      // (`Combat Enemy - Dialog On Death By Damage`, `QTE - On Failure
      // Play Dialog`, `Script - Dialog Node`): the scripts run that node by
      // name when the event comes (Game_RunDialog), often in the frame the
      // key is read, too late for a signal then.
      if (namedByLogic && n is LogicNode) {
        for (final crc in _logicNames[n] ??= _ruleStrings(n.rule)) {
          if (doc.nodesNamed(crc).firstOrNull case final t?) queue.add(t.id);
        }
      }
    }
  }

  /// The dialog lookahead, against hitches at cuts: each time a running
  /// dialog instance [id] moves to a new [node], the chores of every branch
  /// ahead of it (next links, choice outcomes, conditional cases, sequence
  /// and parallel elements, jumps by name), the nearest first, as [dialog]
  /// walks them for `DlgPreload`; S1's own DlgPreload calls only reach the
  /// chain where a script asks. Within [lookAheadBytes]; a choice's outcomes
  /// not taken are freed again ([choiceTaken]).
  ///
  /// A [node] inside a child chain (a case, a choice, a sequence element)
  /// also reaches what follows its owners: when the chain ends, the owner
  /// moves on to its `next` (Ep102 cs_arrival → timer_runJesseRun).
  void lookAhead(int id, FlowDoc doc, FlowNode node, {int limit = 32}) {
    final want = <String>{};
    var bytes = 0;
    _walk(
      doc,
      node,
      null,
      limit,
      (file) {
        final key = file.toLowerCase();
        if (bytes >= lookAheadBytes || !want.add(key)) return;
        bytes += _bytes[key] ??= _sizeOf(file);
        choreFile(file, pin: false);
      },
      then: _continuations(doc, node),
      namedByLogic: true,
    );
    _ahead[id] = want;
  }

  /// `ScenePreload` ([scene]): what the scene's setup reads, parsed ahead
  /// (perf: an Ep102 recap scene's setup read ~150 `.prop` records and its
  /// agents' skeletons from disk in its first frame): each agent's prop
  /// records (their parents follow as they land), its skeleton, and the
  /// chores and clips of its base layers (the walk animator's idle, face
  /// and eyes, as the scene data sets them; resolved on a worker).
  /// [priority]: a scene read ahead long before its open goes behind the
  /// shown scene's own loads (JobPriority.background).
  void scene(String scene, {JobPriority priority = JobPriority.preload}) =>
      _defer(() => _scene(scene, priority));

  void _scene(String scene, JobPriority priority) {
    try {
      final agents = [...slice.sceneAgents(scene)];
      // The entries decode on a worker first (they stay bytes until read).
      slice.prefetchAgentJson(
        agents,
        priority: priority,
        then: () => _sceneAgents(agents, priority),
      );
    } catch (_) {
      // Best-effort (see [_safely]).
    }
  }

  void _sceneAgents(List<SliceAgent> agents, JobPriority priority) {
    try {
      for (final a in agents) {
        if (a.skeleton case final stem?) {
          slice.prefetchSkeleton(stem, priority: priority);
        }
        final props = a.json['parents'] ?? a.json['props'];
        for (final p in (props as List? ?? const [])) {
          if (p is String && p.isNotEmpty) {
            slice.prefetchPropRecord(p, priority: priority);
          }
        }
      }
      slice
          .agentValuesOnWorker(agents, const [
            ...Runtime.baseLayerKeys,
            // The walk animator's forward, synced at its setup.
            'Walk Animation - Forward',
          ], priority: priority)
          ?.then((values) {
            for (var i = 0; i < agents.length && i < values.length; i++) {
              for (final v in values[i]) {
                _baseLayer(v, agents[i].name, agents[i].skeleton, priority);
              }
            }
          })
          .catchError((Object _) {});
    } catch (_) {
      // Best-effort (see [_safely]).
    }
  }

  /// A base layer's chore or clip for [agent] of skeleton [stem]: a chore
  /// plays with `default` remapped to the agent, so its clips are the
  /// agent's skeleton's ([_nestedStem]), and so are those of its agent of
  /// [agent]'s own name ([_ownStem]).
  void _baseLayer(
    Object? value,
    String agent,
    String? stem,
    JobPriority priority,
  ) {
    if (Runtime.baseLayerAnim(value) case final anm?) {
      _safely(
        () => stem != null
            ? slice.prefetchClip(stem, anm, priority: priority)
            : slice.prefetchPropClip(anm, priority: priority),
      );
    } else if (Runtime.baseLayerChore(value) case final file?) {
      // Its `default` agent is this agent: the chain binds its clips, look-
      // at axes and nested chores to this skeleton.
      _nestedStem(file, stem, priority);
      _ownStem(file, agent, stem, priority);
      choreFile(file, priority: priority);
    }
  }

  // alloc-cold: once per base layer chore, agent and skeleton.
  /// Base layer chore [file] plays on [agent] of skeleton [stem]: its chore
  /// agent of that name binds this skeleton's clips. The chain resolves a
  /// named chore agent by name, to the live agent: an agent of the same
  /// name in a scene added behind the shown one can have another skeleton.
  /// Ep201's treasure room's Axel, Lukas and Olivia are on their 201
  /// skeletons behind the recap's 100 ones, and `skM1_idle_axel.chore`
  /// names `Axel`: their idle, face mood and eye clips loaded in the
  /// treasure room's first tick.
  void _ownStem(String file, String agent, String? stem, JobPriority priority) {
    final key = lowerName(file);
    if (!((_ownStems[key] ??= {})[lowerName(agent)] ??= {}).add(stem)) return;
    final c = slice.cachedChore(file);
    if (c != null) _ownClips(c, agent, stem, priority);
  }

  /// [c]'s clips for its agent named [agent] on skeleton [stem].
  void _ownClips(
    ChoreData c,
    String agent,
    String? stem,
    JobPriority priority,
  ) {
    final low = lowerName(agent);
    for (final a in c.agents) {
      if (lowerName(a.name) == low) _agentClips(c, a, stem, priority);
    }
  }

  /// The skeletons each base layer chore (by lower-case name) plays on, by
  /// its agent of that name (lower-case) ([_ownStem]).
  final _ownStems = <String, Map<String, Set<String?>>>{};

  /// A UI scene ([scene], `ui_*.scene`) was added: its own chores (the
  /// slice's `<stem>_*.chore`, at most [limit]), which its scripts play by
  /// names they build when the moment comes (QuickTimeEvent_UI.lua's
  /// `ui_action_promptShowKeyboardDown` on a QTE's first frame).
  /// A scene's runtime preload package (`<scene>.preloadpackagerts`, which
  /// lists the chores and clips its open loads: the recap's has the
  /// beacon beams' idle, which starts when they show at 50.5 s), its
  /// chores parsed ahead (their clips follow); S2 slices only have them.
  /// [added]: added next, or read far ahead with memory to spare: its
  /// chores' agents are its own ([choreFile]'s scene), their clips read
  /// too; else they wait for the open (held long, they cost paging).
  void scenePackage(
    String scene, {
    JobPriority priority = JobPriority.preload,
    bool added = false,
  }) => _defer(() {
    final f = File(
      sliceFile(
        slice.root,
        'json/preloadpackagerts/$scene.preloadpackagerts.json',
      ),
    );
    if (!f.existsSync()) return;
    final root = (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map;
    for (final r in (root['mResources'] as List? ?? const []).cast<Map>()) {
      final name = (r['mResourceName'] as Map?)?['name'];
      if (name is String && name.toLowerCase().endsWith('.chore')) {
        choreFile(name, priority: priority, scene: added ? scene : null);
      }
    }
  });

  void uiScene(String scene, {int limit = 64}) {
    final name = scene.toLowerCase();
    if (!name.startsWith('ui_') || !name.endsWith('.scene')) return;
    final stem = name.substring(0, name.length - '.scene'.length);
    final files = slice.choresWithPrefix('${stem}_');
    if (files.length > limit) return;
    for (final f in files) {
      choreFile(f);
    }
  }

  /// A Logic node of [doc] ran (DlgManager.onLogicRan): the nodes of [doc]
  /// its actions name by a String value (`Combat Enemy - Dialog On Death
  /// By Damage`, `QTE - On Failure Play Dialog`, `Script - Dialog Node`),
  /// which the scripts run by name when the event comes (Game_RunDialog),
  /// are preloaded as DlgPreload would ([limit] nodes each). Ep102's
  /// cs_killedGhastWithArrow starts the next QTE's timer chore.
  void logicRan(FlowDoc doc, LogicNode node, {int limit = 8}) {
    for (final crc in _logicNames[node] ??= _ruleStrings(node.rule)) {
      if (doc.nodesNamed(crc).firstOrNull case final t?) {
        dialog(doc, t, null, limit: limit);
      }
    }
  }

  /// The `next` of each node owning [node]'s chain, innermost first.
  static List<int> _continuations(FlowDoc doc, FlowNode node) {
    final out = <int>[];
    var n = node;
    for (var depth = 0; depth < 8; depth++) {
      final p = parentOf(doc, n);
      if (p == null) break;
      if (!p.next.isNull) out.add(p.next.id);
      n = p;
    }
    return out;
  }

  /// Instance [id]'s choice pass took [choices]' [taken]
  /// (DlgManager.onChoiceTaken):
  /// the other outcomes' chores (their first [limit] nodes) are freed with
  /// what they chained, unless the outcome taken reaches them within
  /// [reach] nodes (a hub's choices loop back), the game used them, or
  /// another signal or a live lookahead wants them.
  void choiceTaken(
    int id,
    FlowDoc doc,
    List<FlowChild> choices,
    int taken, {
    int limit = 32,
    int reach = 256,
  }) {
    final other = <String>{};
    for (final (i, c) in choices.indexed) {
      if (i == taken || c.link.isNull) continue;
      _walk(doc, null, c, limit, (f) => other.add(f.toLowerCase()));
    }
    if (other.isEmpty) return;
    // Instance [id]'s own lookahead still holds every outcome; its next
    // lookahead starts from the one taken.
    _ahead.remove(id);
    if (taken >= 0 && taken < choices.length) {
      _walk(
        doc,
        null,
        choices[taken],
        reach,
        (f) => other.remove(f.toLowerCase()),
      );
    }
    _free(other);
  }

  /// Chore file sizes (the lookahead's budget).
  final _bytes = <String, int>{};

  /// Dialog instance [id] ended. A dialog often runs again (a hub's use
  /// nodes, an ambient loop), so what it wanted stays parsed: freeing it
  /// then cost more loads than it saved (preload_check over run 185315:
  /// about 150 more misses for 15 MB less).
  void endLookAhead(int id) {
    _ahead.remove(id);
  }

  // alloc-cold: once per let-go of clips and chores.
  /// Chores the slice let go (SliceIndex.loosenClips) and the collector
  /// took are prefetched again when a lookahead reaches them.
  void forgetCollected() =>
      _seen.removeWhere((k) => slice.cachedChore(k) == null);

  // alloc-cold: once per scene close.
  /// A shown scene closed (SliceIndex.loosenClips counted it): what the
  /// lookahead prefetched before the close before and the game never asked
  /// for goes (a closed scene's dialogs' branches not taken; within a scene
  /// an ended dialog's stay, as it often runs again), but pinned chores and
  /// what a live lookahead or a pinned chore not played yet reaches. How
  /// many went.
  int dropStale() {
    forgetCollected();
    final stale = slice.unusedBefore(slice.closeCount - 1);
    if (stale.isEmpty) return 0;
    final keep = <String>{};
    for (final s in _ahead.values) {
      for (final k in s) {
        _chain(k, keep);
      }
    }
    for (final k in _pinned) {
      if (slice.isUnused('chore', k)) _chain(k, keep);
    }
    var n = 0;
    for (final item in stale) {
      if (keep.contains(item)) continue;
      final space = item.indexOf(' ');
      final kind = item.substring(0, space), key = item.substring(space + 1);
      if (kind == 'chore' && _pinned.contains(key)) continue;
      if (!slice.evict(kind, key)) continue;
      n++;
      evicted++;
      if (kind == 'chore') _seen.remove(key);
    }
    return n;
  }

  /// Frees the [dropped] lookahead chores and what they chained, keeping
  /// anything the game used (the slice never drops those), anything pinned
  /// and anything a live lookahead (or a pinned chore not played yet)
  /// still reaches.
  void _free(Set<String> dropped) {
    if (!freeing) return;
    final live = {for (final s in _ahead.values) ...s};
    final gone = [
      for (final k in dropped)
        if (!live.contains(k) && !_pinned.contains(k)) k,
    ];
    if (gone.isEmpty) return;
    final keep = <String>{};
    for (final k in live) {
      _chain(k, keep);
    }
    // A pinned chore the game hasn't played yet still wants its chain.
    for (final k in _pinned) {
      if (slice.isUnused('chore', k)) _chain(k, keep);
    }
    final drop = <String>{};
    for (final k in gone) {
      _chain(k, drop);
    }
    for (final item in drop.difference(keep)) {
      final space = item.indexOf(' ');
      final kind = item.substring(0, space), key = item.substring(space + 1);
      if (kind == 'chore' && _pinned.contains(key)) continue;
      if (!slice.evict(kind, key)) continue;
      evicted++;
      if (kind == 'chore') _seen.remove(key);
    }
  }

  /// The items (`chore <key>`, `clip <key>`) [choreKey] chained as [_chore]
  /// chains them, from its parsed data (nothing more when it isn't parsed).
  void _chain(String choreKey, Set<String> out) {
    if (!out.add('chore $choreKey')) return;
    final c = slice.cachedChore(choreKey);
    if (c == null) return;
    void chore(ChoreData c) {
      for (final r in c.resources) {
        if (r.embeddedChore case final e?) chore(e);
        if (r.kind == ResourceKind.chore && r.file != null) {
          _chain(SliceIndex.choreKey(r.file!), out);
        }
      }
      for (final a in c.agents) {
        final entry = slice.agent(a.name);
        if (entry == null) continue;
        final stem = entry.skeleton;
        for (final i in a.resources) {
          if (i < 0 || i >= c.resources.length) continue;
          final r = c.resources[i];
          final file = r.file;
          switch (r.kind) {
            case ResourceKind.animation when file != null:
              out.add(
                'clip ${stem != null ? SliceIndex.clipKey(stem, file) : SliceIndex.propClipKey(file)}',
              );
            case ResourceKind.languageRes when stem != null:
              if (r.flags & 0x402 != 0) break;
              if (slice.line(r.nameCrc) case final line?) {
                out.add('clip ${SliceIndex.clipKey(stem, '${line.clip}.anm')}');
              }
            default:
          }
        }
      }
    }

    chore(c);
  }

  /// A warm-up of every chore the slice's dialogs name, at background
  /// priority, until [budgetBytes] of source has been enqueued.
  void warm() {
    _warming = true;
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
  ///
  /// [scene]: the scene whose agents play it, when no live agent may have
  /// their names yet (a scene read ahead of its open): its agents' clips
  /// are that scene's agents' skeletons' ([_chore]).
  bool choreFile(
    String file, {
    JobPriority priority = JobPriority.preload,
    bool pin = true,
    String? scene,
  }) {
    final bg = priority == JobPriority.background;
    if (bg && _warming && _warmBytes >= budgetBytes) return false;
    if (scene != null) _sceneOf[lowerName(file)] ??= scene;
    if (pin) _pinned.add(file.toLowerCase());
    if (!_seen.add(file.toLowerCase())) {
      _audioOfCached(file);
      return false;
    }
    // Parsed already (no prefetch callback follows): its sounds now.
    if (_audioOfCached(file)) return false;
    requested++;
    if (bg && _warming) _warmBytes += _sizeOf(file);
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
  /// engine's resolution: the agent's skeleton stem).
  ///
  /// [pin]: the chore was played, or a signal other than the lookahead
  /// reached it ([pinned]); its nested chores are then never freed.
  ///
  /// Its sounds are asked for now; the rest of the chain runs from the
  /// event loop, outside the frame ([_defer]).
  void chore(
    ChoreData c, {
    JobPriority priority = JobPriority.preload,
    bool pin = true,
  }) {
    try {
      if (onAudio != null) _audio(c, Set.identity());
    } catch (_) {
      // Best-effort (see [_safely]).
    }
    _defer(() => _chore(c, priority, pin, audio: false));
  }

  /// Chain work waiting for the event loop (perf: chaining a played
  /// chore's nested chores and clips took 13 ms of an Ep102 recap switch
  /// frame). Preloading only changes what is parsed ahead, never the game,
  /// so when it runs doesn't matter as long as it runs soon.
  final _work = Queue<void Function()>();
  bool _pumping = false;

  /// Whether chain work is waiting ([_defer]).
  bool get pending => _work.isNotEmpty || _pumping;

  /// Runs [f] from the event loop, outside the frame, in the pump's
  /// slices (preload work of the session's own: T3 material reads).
  void defer(void Function() f) => _defer(f);

  void _defer(void Function() f) {
    _work.add(f);
    if (_pumping) return;
    _pumping = true;
    Timer.run(_pump);
  }

  /// Runs queued work for at most ~2 ms, then yields to the event loop
  /// (the sim isolate's next frame) and goes on.
  void _pump() {
    final sw = Stopwatch()..start();
    while (_work.isNotEmpty && sw.elapsedMicroseconds < 2000) {
      try {
        _work.removeFirst()();
      } catch (_) {
        // Best-effort (see [_safely]).
      }
    }
    if (_work.isEmpty) {
      _pumping = false;
    } else {
      Timer.run(_pump);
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

  /// The scene a chore enqueued for a scene not open yet plays in
  /// ([choreFile]'s scene), by lower-case name, until its chain runs.
  final _sceneOf = <String, String>{};

  /// Whether a signal other than the lookahead asked for [file].
  bool pinned(String file) => _pinned.contains(file.toLowerCase());

  void _chore(
    ChoreData c,
    JobPriority priority,
    bool pin, {
    bool audio = true,
    String? scene,
  }) {
    if (priority == JobPriority.background &&
        _warming &&
        _warmBytes >= budgetBytes) {
      return;
    }
    scene ??= _sceneOf.remove(lowerName(c.name));
    for (final r in c.resources) {
      if (r.embeddedChore case final e?) {
        _chore(e, priority, pin, audio: audio, scene: scene);
      }
      if (audio &&
          (r.kind == ResourceKind.soundEvent ||
              r.kind == ResourceKind.languageRes)) {
        onAudio?.call(r);
      }
      final file = r.file;
      if (file == null) continue;
      if (r.kind == ResourceKind.chore) {
        choreFile(file, priority: priority, pin: pin, scene: scene);
      }
    }
    for (final a in c.agents) {
      // The coming scene's agent of that name, else the live one.
      final entry = scene != null
          ? slice.agent(a.name, scene: scene)
          : slice.agent(a.name);
      // A nested chore's agent (`default`, or a name through the remap)
      // drives its parent chore agent's scene agent (ChoreInst._nest): the
      // skeletons its parents' agents have.
      final stems = entry != null
          ? [entry.skeleton]
          : [...?_nestedStems[lowerName(c.name)]];
      for (final stem in stems) {
        _agentClips(c, a, stem, priority);
      }
    }
    // A base layer's agents of their own names on the skeletons they were
    // reached with, which the live agents of those names may not have.
    if (_ownStems[lowerName(c.name)] case final own?) {
      for (final MapEntry(key: agent, value: stems) in own.entries) {
        for (final stem in stems) {
          _ownClips(c, agent, stem, priority);
        }
      }
    }
  }

  /// The skeletons (null: none) of the agents a nested chore was reached
  /// from, by its lower-case name (perf: its `default` agent's clips).
  final _nestedStems = <String, Set<String?>>{};

  /// Nested chore [file] is reached from an agent of skeleton [stem]: a
  /// chore parsed already (and so chained already, for other skeletons)
  /// gets that skeleton's clips now.
  void _nestedStem(String file, String? stem, JobPriority priority) {
    if (!(_nestedStems[lowerName(file)] ??= {}).add(stem)) return;
    final c = slice.cachedChore(file);
    if (c == null) return;
    for (final a in c.agents) {
      if (slice.agent(a.name) == null) _agentClips(c, a, stem, priority);
    }
  }

  /// The clips agent [a] of [c] binds on skeleton [stem] (null: a prop
  /// clip), and the hints for its nested chores.
  void _agentClips(
    ChoreData c,
    AgentData a,
    String? stem,
    JobPriority priority,
  ) {
    for (final i in a.resources) {
      if (i < 0 || i >= c.resources.length) continue;
      final r = c.resources[i];
      final file = r.file;
      if (r.kind == ResourceKind.chore && file != null) {
        _nestedStem(file, stem, priority);
      }
      switch (r.kind) {
        // The clips the engine binds (ChoreEngine's resource pass): the
        // skeleton's, or a skeleton-less agent's prop clip.
        case ResourceKind.animation when file != null:
          _safely(
            () => stem != null
                ? slice.prefetchClip(stem, file, priority: priority)
                : slice.prefetchPropClip(file, priority: priority),
          );
        // A voice line's lip-sync clip (resource mFlags & 0x402 skip it; see
        // formats/telltale/chore-mixing.md, "Voice lines").
        case ResourceKind.languageRes when stem != null:
          if (r.flags & 0x402 != 0) break;
          final line = slice.line(r.nameCrc);
          if (line == null) break;
          _safely(
            () => slice.prefetchClip(
              stem,
              '${line.clip}.anm',
              priority: priority,
            ),
          );
        // A Procedural_LookAt's axis chores (their agent drives this agent:
        // its skeleton's clips) or axis clips (ChoreInst._lookAtAxes).
        case ResourceKind.lookAt:
          for (final name in const ['X Axis Chore', 'Y Axis Chore']) {
            final p = r.properties;
            final axis = AxisSource.fromJson(p[name] ?? p[symbolOf(name)]);
            if (axis?.chore case final f?) {
              _nestedStem(f, stem, priority);
              choreFile(f, priority: priority);
            }
            if (axis?.anim case final anm?) {
              _safely(
                () => stem != null
                    ? slice.prefetchClip(stem, anm, priority: priority)
                    : slice.prefetchPropClip(anm, priority: priority),
              );
            }
          }
        default:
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
    // A Logic node's actions set agent keys to chores (a crowd's `Walk
    // Animation - Idle`, which its walk animator then plays).
    if (n is LogicNode) yield* _logicChores[n] ??= _ruleChores(n.rule);
  }

  static final _logicChores = Expando<List<String>>('logic node chores');
  static final _logicNames = Expando<List<int>>('logic node string values');

  /// The symbols of the non-empty String values a rule's actions set.
  static List<int> _ruleStrings(FlowRule rule) {
    final out = <int>[];
    void group(LogicGroup g) {
      for (final i in g.items) {
        for (final p in i.props.props) {
          if (p.value case final String v
              when p.type == 'String' && v.isNotEmpty) {
            out.add(symbolOfLua(v));
          }
        }
      }
      g.groups.forEach(group);
    }

    group(rule.actions);
    group(rule.elseActions);
    return out;
  }

  static List<String> _ruleChores(FlowRule rule) {
    final out = <String>[];
    void value(Object? v) {
      switch (v) {
        case {'file': final String f} when f.toLowerCase().endsWith('.chore'):
          out.add(f);
        case Map():
          v.values.forEach(value);
        case List():
          v.forEach(value);
      }
    }

    void group(LogicGroup g) {
      for (final i in g.items) {
        for (final p in i.props.props) {
          value(p.value);
        }
      }
      g.groups.forEach(group);
    }

    group(rule.actions);
    group(rule.elseActions);
    return out;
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
    final f = File(sliceFile(slice.root, 'json/chore/$file.json'));
    return f.existsSync() ? f.lengthSync() : 0;
  }
}
