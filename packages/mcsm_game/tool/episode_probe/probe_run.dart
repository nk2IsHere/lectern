import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:mcsm_flow/mcsm_flow.dart' show DlgChoiceEntry, ExchangeNode;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'probe_lua.dart';

part 'probe_drive.dart';
part 'probe_freewalk.dart';
part 'probe_human.dart';
part 'probe_log.dart';
part 'probe_out.dart';
part 'probe_person.dart';
part 'probe_person_lua.dart';
part 'probe_steer.dart';
part 'probe_watch.dart';

/// One probe run: the options, the game and what the driver keeps between
/// frames (held keys, tries, choice rounds, stall and watch state).
class ProbeRun {
  ProbeRun(this.args);
  final List<String> args;

  late final String out;
  late final double limit;
  final log = <String>[], timedLog = <String>[];
  late final bool allEvents;
  late final InputReplay? replay;
  late final String? record;
  late final GameSession s;
  late final String? scene;
  late final InputRecorder? recorder;
  final chunkIds = <String, int>{};
  final probeActions = <(int, Object)>[];
  late final InputScriptRunner script;
  late final Autopilot pilot;
  final marks = <String>[];
  var progress = 0.0;
  var activity = 0.0;
  final startedChores = <String>{};
  var seen = 0;
  var stalled = false;
  late final Stopwatch sw;
  late final String? watch;
  late final double watchEvery;
  final watched = <String>[];
  late double nextWatch;
  late final bool god;
  late final bool combat;
  late bool replaying;
  var combatSince = -1.0, lastSwitch = -1e9, lastDeflect = -1e9;
  var nextClick = 0;
  final release = <InputEvent>[];
  late final double? freewalk;
  final tried = <String, int>{};
  late final List<(String, String?)> prefer;
  final preferUsed = <(String, String?)>[];

  /// `--stand=<trigger prefix>`: in a fight with --person, the enabled
  /// triggers whose names start so to stand on in turn (a puzzle fought on
  /// plates: Ep204's Romeo challenge drops its waterfall where one is
  /// stepped on, and the golem following Jesse walks into it).
  late final String? stand;
  late final Map<String, List<String>> avoid;
  int? heldKey;
  var moveKey = 0;
  var heldSince = 0.0, heldAt = 0.0;
  var choicesUp = false;
  var lastChoices = <String>[];
  var lastDeathPress = -1e9;
  var lastCraft = -1e9;
  var lastQteSeen = -1e9, lastQteCheck = -1e9;
  final takenSinceOpen = <(String, String)>[];
  final deadly = <String>{};
  var roundKey = '';
  var roundOptions = <(int, String)>[];
  double? pickRoundAt;
  var roundToPick = false;
  final releaseAt = <(double, InputEvent)>[];
  late final int qteShowingKey;
  var lastPick = -1e9;

  /// When the free walk first saw the open peek's directions, and the last
  /// direction it peeked.
  double? peekSince;
  String? peekLast;

  /// The views a timed peek has shown so far.
  final peekViewed = <String>{};

  /// The main dialog's chore clock at the stall check's last look.
  var stallClock = '';
  var lastPopupCheck = -1e9, lastPopupPress = -1e9;
  int? steerKey;
  var lastSteer = -1e9;
  double? popupSince;
  double? buildSince, statsSince;
  var mainMenu = false;
  final watchdog = _Watchdog();
  final pause = _Pause();
  final human = _Human();
  final person = _Person();
  var lastPauseLook = -1e9;

  /// Choice rounds shown so far (a new round can follow a taken one in
  /// the same frame).
  var choiceRound = 0;
  late final bool watchdogOn, pauseOn, humanOn, personOn, personKeys;
  late final String? savesDir;
  late final int? untilOpens;

  /// The game time of the frame just ticked.
  double t = 0;

  void run() {
    final positional = [
      for (final a in args)
        if (!a.startsWith('--')) a,
    ];
    final slice = positional[0], out = positional[2];
    final limit = positional.length > 3 ? double.parse(positional[3]) : 7200.0;
    final allEvents = args.contains('--all-events');
    final replay = switch (opt('route')) {
      final String p => InputReplay.file(p),
      _ => null,
    };
    // --record=<route.jsonl[.gz]>: write the run as a route (corpus.dart).
    final record = opt('record');
    if (record != null && (replay != null || opt('logic') != null)) {
      stderr.writeln('--record takes a new game or a --command entry');
      exit(2);
    }
    final seed = switch (opt('seed')) {
      final String v => int.parse(v),
      null => fixedTimeSeed,
    };
    if (seed == 0 && replay == null) {
      stderr.writeln('--seed=0 leaves the engine RNG stuck at 0 (see --seed)');
      exit(2);
    }
    // --saves=<dir>: the game's saves go to <dir>/live, copied at each new
    // save (probe_human.dart). --continue=<store>: Continue from a copy of
    // that store (the route's start keeps an untouched copy), saving into
    // <dir>/live with --saves.
    final continueFrom = opt('continue');
    savesDir = opt('saves');
    final writableStore = savesDir != null
        ? '$savesDir/live'
        : continueFrom != null
        ? '$out/store'
        : null;
    if (continueFrom != null) {
      _copyDir(Directory(continueFrom), Directory('$out/start_store'));
      _copyDir(Directory(continueFrom), Directory(writableStore!));
    }
    late final GameSession s;
    s = GameSession(
      slice,
      log: (m) {
        log.add(m);
        if (allEvents) timedLog.add('${s.runtime.time.toStringAsFixed(2)} $m');
      },
      // os.time as a replay of the route gives it: the seed (the route's,
      // else --seed) plus the game clock's whole seconds.
      time: () => (replay?.seed ?? seed) + s.clock.floor(),
      // A new game's route holds no store (it starts from none); --saves
      // and --continue give the game one to save into.
      store: switch (replay?.start?['store']) {
        final String st => UserStore(st, writable: false),
        _ => switch (writableStore) {
          final String st => UserStore(st),
          null => null,
        },
      },
    );
    final scene = opt('scene');
    final set = s.bootEpisodeSet;
    if (replay != null) {
      replay.bootWindow(s);
      final start = replay.start!;
      switch (start['kind']) {
        case 'debug':
          s.bootDebugEntry(
            set,
            start['script']! as String,
            start['command'] as String?,
          );
        case 'continue':
          s.bootContinue(set, save: start['save'] as String?);
        default:
          s.bootEpisode(set, choices: start['choices'] as String? ?? 'random');
      }
    } else if (continueFrom != null) {
      s.bootContinue(set);
    } else if (scene == null) {
      // --choices: the earlier episodes' choices a later episode reads
      // (GameSession.bootEpisode).
      s.bootEpisode(set, choices: opt('choices') ?? 'random');
    } else if (opt('command') case final String command) {
      // --command: the button's own command text, run as the menu runs it
      // (bootDebugEntry: DoString, then Callback_DebugMenuLoadScript).
      s.bootDebugEntry(set, scene, command);
    } else {
      final logic = <String, Object>{
        for (final kv
            in (opt('logic') ?? '').split(',').where((x) => x.contains('=')))
          kv.substring(0, kv.indexOf('=')): switch (kv.substring(
            kv.indexOf('=') + 1,
          )) {
            'true' => true,
            'false' => false,
            final v => double.tryParse(v) ?? v,
          },
      };
      s.bootDebugScene(set, scene, logic: logic);
    }
    s.controls.focused = true;
    // --record: the input the run gives the game (InputRecorder: dt, keys,
    // cursor, posted events), plus the driver's own calls into the game
    // (every Lua chunk it runs, reads included, and its direct choice
    // selections) under each frame's `probe`, made before that frame in a
    // replay (corpus.dart). Chunks are interned in the header's
    // `probeChunks`.
    final recorder = record == null
        ? null
        : InputRecorder(
            s,
            seed: seed,
            slice: slice,
            start: continueFrom != null
                ? {'kind': 'continue', 'store': '$out/start_store'}
                : scene == null
                ? {'kind': 'episode', 'choices': opt('choices') ?? 'random'}
                : {'kind': 'debug', 'script': scene, 'command': opt('command')},
          );

    final script = InputScriptRunner(
      s,
      InputScript.parse(File(positional[1]).readAsStringSync()),
    );
    // --human: the autopilot at a player's pace, answering only prompts it
    // can see, and choices clicked (probe_human.dart).
    humanOn = args.contains('--human');
    pauseOn = args.contains('--pause');
    personKeys = args.contains('--person-keys');
    personOn = args.contains('--person') || personKeys;
    watchdogOn = humanOn || pauseOn || args.contains('--watchdog');
    untilOpens = int.tryParse(opt('until-opens') ?? '');
    final pilot = humanOn
        ? Autopilot(
            s,
            // Prompt answered at a reaction time, not late in its window
            // (the patient autopilot's late answers lose the shooting
            // gallery's overlapping targets).
            shownOnly: true,
            reaction: 0.4,
            mashInterval: 0.15,
            qteInterval: 0.4,
          )
        : Autopilot(s, patient: args.contains('--patient'));
    // The last progress or new dialog chore (stall detection only).
    final sw = Stopwatch()..start();
    // --watch=<Lua chunk returning a value>: sampled every --watch-every
    // seconds (default 0.5) from --watch-from (default 0) into watch.txt.
    final watch = opt('watch');
    final watchFrom = double.parse(opt('watch-from') ?? '0');
    final watchEvery = double.parse(opt('watch-every') ?? '0.5');
    final nextWatch = watchFrom;
    final god = args.contains('--god'), combat = args.contains('--combat');
    final replaying = replay != null;
    final freewalk = switch ([
      for (final a in args)
        if (a == '--freewalk' || a.startsWith('--freewalk=')) a,
    ].firstOrNull) {
      null => null,
      '--freewalk' => 8.0,
      final a => double.parse(a.substring(11)),
    };
    // --prefer=<agent>[@<scene>][:<verb>],…: free-walk uses to make first, in order
    // (a puzzle's sequence: Ep105's levers East, North, East, West).
    final prefer = <(String, String?)>[
      for (final p
          in (opt('prefer') ?? '').split(',').where((x) => x.isNotEmpty))
        p.contains(':')
            ? (p.substring(0, p.indexOf(':')), p.substring(p.indexOf(':') + 1))
            : (p, null),
    ];
    // --avoid=<agent>[:<item>|<item>…],…: free-walk uses not to make, or
    // not until the inventory holds one of the items (Ep202's item frames,
    // whose Look At soft-locks the game without a diamond or a spider eye).
    avoid = {
      for (final p
          in (opt('avoid') ?? '').split(',').where((x) => x.isNotEmpty))
        p.contains(':') ? p.substring(0, p.indexOf(':')) : p: p.contains(':')
            ? p.substring(p.indexOf(':') + 1).split('|')
            : const <String>[],
    };
    // Choice rounds taken since the last scene open: (round, option), the
    // option's text or "default"; the rounds a death followed.
    // Keys to release at a game time (a held tap: a key's begin and end in
    // consecutive frames can both reach the input map before a script thread
    // reads the state they set).
    final qteShowingKey = symbolOfLua('QTE - Showing Next Prompt');
    // The free-run steering key held (65 A, 68 D) and when it was decided.
    // Game_EndEpisode("Menu", "Menu_Main") after the credits: the main menu
    // opens, and the episode has ended.
    this.out = out;
    this.limit = limit;
    this.allEvents = allEvents;
    this.replay = replay;
    this.record = record;
    this.s = s;
    this.scene = scene;
    this.recorder = recorder;
    this.script = script;
    this.pilot = pilot;
    this.sw = sw;
    this.watch = watch;
    this.watchEvery = watchEvery;
    this.nextWatch = nextWatch;
    this.god = god;
    this.combat = combat;
    this.replaying = replaying;
    this.freewalk = freewalk;
    this.prefer = prefer;
    stand = opt('stand');
    this.qteShowingKey = qteShowingKey;
    while (s.runtime.time < limit && s.sliceEnded == null && !mainMenu) {
      final dt = _beforeTick();
      s.tick(dt ?? 1 / 30);
      t = s.runtime.time;
      _watchAndLog();
      // The main menu: the episode is over (and Game.lua's names are gone).
      if (mainMenu) break;
      // Game_EndEpisode has switched to the Menu project: Game.lua's names are
      // gone a few frames before the main menu's scene opens.
      final inGame = lua('return tostring(Game_GetMode ~= nil)');
      if (inGame.isEmpty || inGame.first != 'true') continue;
      // A dialog exchange still playing (its node stays current until its
      // chore ends) is not a free walk waiting for the player.
      // An ambient exchange (`_amb_` chore) is a timed beat the player acts
      // in (the lab's douse-a-friend reticle), not a cut to wait out — unless
      // it is a QTE run (a prompt showed in the last 10 s: Ep107's swiftness
      // dash, where a use would cut the prompts short).
      if (t - lastQteCheck >= 0.25) {
        lastQteCheck = t;
        if (qteShowing()) lastQteSeen = t;
      }
      _watchdogStep();
      if (untilOpens case final n? when human.opens > n) {
        marks.add('${t.toStringAsFixed(1)} END after $n scene opens');
        break;
      }
      if (!replaying) {
        if (pauseOn) _pauseStep();
        if (humanOn && pause.step == 0) _humanChoice();
        if (personOn && pause.step == 0) _personStep();
        _saveCopies();
      }
      _retryChoice();
      if (pause.step > 0) continue;
      _craft();
      if (_freeWalk()) continue;
      if (_stall()) break;
    }
    _write();
  }

  String? opt(String k) => [
    for (final a in args)
      if (a.startsWith('--$k=')) a.substring(k.length + 3),
  ].firstOrNull;

  List<Object?> lua(String chunk) {
    final recorder = this.recorder;
    if (recorder != null) {
      final id = chunkIds.putIfAbsent(chunk, () => chunkIds.length);
      probeActions.add((recorder.frames, id));
    }
    return s.lua.sm.doString(chunk);
  }

  void selectChoice(int id, int choice) {
    final recorder = this.recorder;
    if (recorder != null) {
      probeActions.add((recorder.frames, ['select', id, choice]));
    }
    s.dlg.selectChoice(id, choice);
  }

  // A QTE showing a prompt is the autopilot's (an agent prompt waits for
  // the reticle to select the agent): the free-walk driver keeps off.
  bool qteShowing() {
    for (final sc in s.scenes.active) {
      for (final a in sc.agents) {
        if (a.alive && s.propsOf(a).get(qteShowingKey)?.value == true) {
          return true;
        }
      }
    }
    return false;
  }

  final ambQte = <String, bool>{};

  bool _choreHasQteAgent(String file) {
    final r = lua(
      'if rawget(_G, "ChoreGetAgentNames") == nil then return "false" end '
      'for _, n in ipairs(ChoreGetAgentNames("$file") or {}) do '
      'if AgentExists(n) and AgentHasProperty(n, "QTE - Showing Next Prompt") '
      'then return "true" end end return "false"',
    );
    return r.isNotEmpty && r.first == 'true';
  }

  bool exchangePlaying() {
    for (final (id, _) in [...s.dlg.instances]) {
      final n = s.dlg.currentNode(id);
      if (n is! ExchangeNode) continue;
      final file = '${n.chore.file}';
      if (!file.contains('_amb_') || t - lastQteSeen < 10) return true;
      // An ambient beat whose chore plays a QTE agent (Ep202's leap of
      // faith: its prompt comes late in the chore) is one too: a use's
      // dialog would stop it before the prompt shows.
      if (ambQte[file] ??= _choreHasQteAgent(file)) return true;
    }
    return false;
  }

  // Free walk only: a timed beat (a QTE timer's exchanges, a struggle)
  // runs with play mode off, and a pick there would cut it short; nor
  // while Jesse still walks to the last pick (a new pick stops the path).
  /// Free play: a play mode, or S2's station (Station.lua's eModeStation,
  /// whose logical objects are used as in a free walk), and no path.
  bool playMode() {
    final r = lua(
      // A play mode that disables the reticle (S2's crafting and free
      // build) offers no agent to use: their own drivers play them.
      'return tostring((Game_IsPlayMode() or (rawget(_G, "eModeStation") '
      '~= nil and Game_GetMode() == eModeStation)) '
      'and not Game_GetMode().bDisablesReticle '
      'and not Navigate_IsPathing())',
    );
    return r.isNotEmpty && r.first == 'true';
  }

  /// The player walking or free: a play mode, a station, or Navigate
  /// (Jesse walking to a use).
  bool playerMoving() {
    final r = lua(
      'return tostring(Game_IsPlayMode() or Navigate_IsPathing() or '
      'Game_GetMode() == eModeNavigate or (rawget(_G, "eModeStation") '
      '~= nil and Game_GetMode() == eModeStation))',
    );
    return r.isNotEmpty && r.first == 'true';
  }
}
