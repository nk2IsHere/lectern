// The episode probe (episode M0+): a new game on the episode slice — or a
// scene entered as the shipped debug menu enters it — with a route and the
// autopilot, until the episode ends or the game stalls; reports scene opens,
// stalls (no line, choice, chore or scene event for a while), unbound /
// unimplemented calls and engine problems.
//
// dart run tool/episode_probe.dart <slice> <route.json> <outDir> [maxSeconds]
//     [--scene=<Script> [--logic=<key>=<value>,...]] [--lines]
//     [--watch=<Lua returning a value> [--watch-from=s] [--watch-every=s]]
//     [--choices=random|A|B|save] [--route=<route.jsonl>] [--god] [--combat]
//     [--freewalk[=s]] [--prefer=<agent>[:<verb>],…] [--all-events]
//     [--record=<route.jsonl[.gz]>] [--seed=<n>]
//
// --seed: the run's time() seed (default fixedTimeSeed, 1793318400,
// 2026-10-30 00:00:00 UTC): os.time and RandomSeed(0) (Project.lua's, every
// boot) read it plus the game clock's whole seconds, as a replay of a route
// with that seed does. The exe's time() is never 0, and seed 0 left the engine RNG in its
// all-zero state, stuck at 0 (every random idle at time 0 and speed 0.85,
// every math.random the same), so 0 is refused.
//
// --record: write the run as a route that tool/corpus.dart replays exactly
// (the input frames plus the driver's own calls under each frame's
// `probe`).
// --route: replay a recorded run (its start, store and frames) first, then
// carry on with the route script and the autopilot. --god: the debug god
// mode. --combat: while ui_combat is up, a 1.5 s left-button hold every
// 2 s (a bow shot or a sword swing), and a right click (weapon switch)
// every 20 s of the same fight.
// --freewalk[=s]: when nothing has progressed for s seconds (default 8),
// select the next untried registered choice of a running dialog directly
// (DlgSelectChoice, as Reticle_OnChoicesAvailable does after the walk-to
// and use, or walks into the least-tried enabled dialog trigger; an
// untimed dialog choice on screen takes the least-tried option):
// free-walk hubs and untimed choices advance without a route.
// Chored movement: W, D, S or A held in turn until the chore advances.
// Peek (Peek.lua, eModePeek): the least-tried shown direction is tapped
// (its arrow key) like a reticle use. A voice line in a play mode (a nag
// such as the maze's "Quickly, Jesse!") is no progress, and an ambient
// exchange (an `_amb_` chore: a timed beat the player acts in, e.g. the
// lab's douse-a-friend reticle) doesn't hold the driver back.
// InventorySelection (a station that asks for an inventory item): Down
// selects the next item, a click presents it.
// Crafting (Crafting.lua, eModeCrafting): the open recipe (the first one
// Crafting_AddRecipe gave, read from Crafting.lua's upvalue) is laid out
// as the cursor does it, Crafting_CursorSelect grabbing a matching
// inventory button's item and placing it in each slot the recipe fills.
// Death (Death.lua): Enter on the death screen (Death_OnButtonPress →
// SaveLoad_AutoLoad, the last checkpoint), and the attempt goes on with
// the uses and choices it has tried least: a timed choice round taken
// since the last scene open before a death is answered from then on with
// its least-tried option (one second in) instead of waiting for its
// default.
// The episode's end (Menu_EndEpisode): a click on a splash popup's first
// button (the offline stats notice) once it has shown 1.5 s; the probe
// ends when the main menu opens (Game_EndEpisode("Menu", "Menu_Main")
// after the credits).
// --prefer=<agent>[:<verb>],…: in a free walk, use these first, in order,
// each when it is on offer (the verb by its reticle text, e.g. Use).
// --all-events: also write the whole runtime event log (events.jsonl) and
// the log in order with game times (log_timed.txt).
//
// --scene: Episode.lua's debug-menu entry (DebugMenu_OnPressButton: the
// button's LogicSet command, OnDebugMenuLoadScript's `Script - Previous` =
// "DebugMenu", then LoadScript(<Script>.lua)); --logic values are the
// button's LogicSet pairs (numbers, true/false, else strings), e.g.
// --scene=TownFair --logic=Act=2. --command=<Lua>: instead of --logic, the
// button's command as the menu runs it (GameSession.bootDebugEntry), e.g.
// --scene=SkylandThroneRoomNight --command='LogicSet(kAct, 2);
// Inventory_AddItem("Inventory - Lever")'.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_flow/mcsm_flow.dart' show DlgChoiceEntry, ExchangeNode;
import 'package:mcsm_game/mcsm_game.dart';

void main(List<String> args) {
  final positional = [
    for (final a in args)
      if (!a.startsWith('--')) a,
  ];
  String? opt(String k) => [
    for (final a in args)
      if (a.startsWith('--$k=')) a.substring(k.length + 3),
  ].firstOrNull;
  final slice = positional[0], out = positional[2];
  final limit = positional.length > 3 ? double.parse(positional[3]) : 7200.0;
  final log = <String>[], timedLog = <String>[];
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
    store: replay == null
        ? null
        : UserStore(replay.start!['store']! as String, writable: false),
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
          start: scene == null
              ? {'kind': 'episode', 'choices': opt('choices') ?? 'random'}
              : {'kind': 'debug', 'script': scene, 'command': opt('command')},
        );
  final chunkIds = <String, int>{};
  final probeActions = <(int, Object)>[];
  List<Object?> lua(String chunk) {
    if (recorder != null) {
      final id = chunkIds.putIfAbsent(chunk, () => chunkIds.length);
      probeActions.add((recorder.frames, id));
    }
    return s.lua.sm.doString(chunk);
  }

  void selectChoice(int id, int choice) {
    if (recorder != null) {
      probeActions.add((recorder.frames, ['select', id, choice]));
    }
    s.dlg.selectChoice(id, choice);
  }

  final script = InputScriptRunner(
    s,
    InputScript.parse(File(positional[1]).readAsStringSync()),
  );
  final pilot = Autopilot(s);
  final marks = <String>[];
  var progress = 0.0;
  // The last progress or new dialog chore (stall detection only).
  var activity = 0.0;
  final startedChores = <String>{};
  var seen = 0;
  var stalled = false;
  final sw = Stopwatch()..start();
  // --watch=<Lua chunk returning a value>: sampled every --watch-every
  // seconds (default 0.5) from --watch-from (default 0) into watch.txt.
  final watch = opt('watch');
  final watchFrom = double.parse(opt('watch-from') ?? '0');
  final watchEvery = double.parse(opt('watch-every') ?? '0.5');
  final watched = <String>[];
  var nextWatch = watchFrom;
  final god = args.contains('--god'), combat = args.contains('--combat');
  var replaying = replay != null;
  var combatSince = -1.0, lastSwitch = -1e9;
  var nextClick = 0;
  final release = <InputEvent>[];
  final freewalk = switch ([
    for (final a in args)
      if (a == '--freewalk' || a.startsWith('--freewalk=')) a,
  ].firstOrNull) {
    null => null,
    '--freewalk' => 8.0,
    final a => double.parse(a.substring(11)),
  };
  final tried = <String, int>{};
  // --prefer=<agent>[:<verb>],…: free-walk uses to make first, in order
  // (a puzzle's sequence: Ep105's levers East, North, East, West).
  final prefer = <(String, String?)>[
    for (final p in (opt('prefer') ?? '').split(',').where((x) => x.isNotEmpty))
      p.contains(':')
          ? (p.substring(0, p.indexOf(':')), p.substring(p.indexOf(':') + 1))
          : (p, null),
  ];
  int? heldKey;
  var moveKey = 0;
  var heldSince = 0.0, heldAt = 0.0;
  var choicesUp = false;
  var lastChoices = <String>[];
  var lastDeathPress = -1e9;
  var lastCraft = -1e9;
  var lastQteSeen = -1e9, lastQteCheck = -1e9;
  // Choice rounds taken since the last scene open: (round, option), the
  // option's text or "default"; the rounds a death followed.
  final takenSinceOpen = <(String, String)>[];
  final deadly = <String>{};
  var roundKey = '';
  var roundOptions = <(int, String)>[];
  double? pickRoundAt;
  var roundToPick = false;
  // Keys to release at a game time (a held tap: a key's begin and end in
  // consecutive frames can both reach the input map before a script thread
  // reads the state they set).
  final releaseAt = <(double, InputEvent)>[];
  final qteShowingKey = symbolOfLua('QTE - Showing Next Prompt');
  var lastPick = -1e9;
  var lastPopupCheck = -1e9, lastPopupPress = -1e9;
  // The free-run steering key held (65 A, 68 D) and when it was decided.
  int? steerKey;
  var lastSteer = -1e9;
  double? popupSince;
  // Game_EndEpisode("Menu", "Menu_Main") after the credits: the main menu
  // opens, and the episode has ended.
  var mainMenu = false;
  while (s.runtime.time < limit && s.sliceEnded == null && !mainMenu) {
    double? dt;
    if (replaying) {
      dt = replay!.beforeTick(s);
      if (dt == null) {
        replaying = false;
        marks.add('${s.runtime.time.toStringAsFixed(1)} route ended');
        s.controls.hostCursor = null;
        s.controls.keysDown.clear();
      }
    }
    if (!replaying) {
      if (god) s.godMode = true;
      s.controls.focused = true;
      script.beforeTick();
      pilot.beforeTick();
      release.forEach(s.post);
      release.clear();
      releaseAt.removeWhere((r) {
        if (s.runtime.time < r.$1) return false;
        s.post(r.$2);
        return true;
      });
      // Chored movement (ChoredMovement.lua: Jesse moves along a chore
      // while a direction relative to the camera is held): hold W, D, S or
      // A in turn until the chore's time advances.
      if (freewalk != null) {
        final r = lua(
          'local c = ChoredMovement_IsActive and ChoredMovement_IsActive() '
          'and Game_IsPlayMode() '
          'and not SceneIsActive("ui_combat") '
          'and ChoredMovement_GetController() '
          'if c then return tostring(ControllerGetTime(c)) end return ""',
        );
        final cm = r.isEmpty ? null : double.tryParse(r.first.toString());
        final t = s.runtime.time;
        if (cm == null) {
          if (heldKey case final k?) {
            s.controls.keysDown.remove(k);
            s.post(InputEvent(k, 1));
            heldKey = null;
          }
        } else if (heldKey == null || t - heldSince > 1.0) {
          if (heldKey != null && cm <= heldAt + 0.01) {
            s.controls.keysDown.remove(heldKey);
            s.post(InputEvent(heldKey, 1));
            moveKey = (moveKey + 1) % 4;
            heldKey = null;
          }
          if (heldKey == null) {
            heldKey = const [0x57, 0x44, 0x53, 0x41][moveKey];
            s.controls.keysDown.add(heldKey);
            s.post(InputEvent(heldKey, 0));
          }
          heldSince = t;
          heldAt = cm;
        }
      }
      if (combat) {
        final r = lua('return tostring(SceneIsActive("ui_combat"))');
        final t = s.runtime.time;
        if (r.isNotEmpty && r.first == 'true') {
          if (combatSince < 0) {
            combatSince = t;
            nextClick = 0;
          }
          // A 1.5 s hold, then 0.5 s up: the bow fires on release only
          // once its charge chore end-pauses (WeaponRanged:AttackRelease;
          // a short click rewinds it), the sword swings on the press.
          const cycle = [(0.0, 0), (1.5, 1)];
          const period = 2.0;
          // nextClick counts the cycle's events played so far.
          while (true) {
            final (at, type) = cycle[nextClick % cycle.length];
            if (t - combatSince < (nextClick ~/ cycle.length) * period + at) {
              break;
            }
            nextClick++;
            s.post(InputEvent(0x1080, type, x: 0.5, y: 0.5));
          }
          if (t - combatSince > 20 && t - lastSwitch > 20) {
            lastSwitch = t;
            s.post(InputEvent(0x1081, 0, x: 0.5, y: 0.5));
            release.add(InputEvent(0x1081, 1, x: 0.5, y: 0.5));
          }
        } else {
          combatSince = -1;
        }
      }
    }
    // Death.lua's screen: Enter (Death.imap → Death_OnButtonPress, which
    // reloads the last checkpoint through SaveLoad_AutoLoad).
    if (freewalk != null && !replaying) {
      final t = s.runtime.time;
      final r = lua(
        'return tostring(Death_InProgress ~= nil and Death_InProgress() '
        'and SceneIsActive("ui_death"))',
      );
      if (r.isNotEmpty && r.first == 'true' && t - lastDeathPress > 2) {
        if (t - lastDeathPress > 10) {
          for (final (round, option) in takenSinceOpen) {
            deadly.add(round);
            tried['choice:$option'] = (tried['choice:$option'] ?? 0) + 1;
          }
          takenSinceOpen.clear();
        }
        lastDeathPress = t;
        marks.add('${t.toStringAsFixed(1)} death: Enter');
        s.post(InputEvent(13, 0));
        releaseAt.add((t + 0.3, InputEvent(13, 1)));
      }
    }
    // The end of an episode (Menu_EndEpisode): a splash popup (the offline
    // stats notice, PlatformIsConnectedToInternet being false) waits for its
    // first button: a click on it, as a mouse player does (the keyboard has
    // no key for it in WidgetInputHandler.imap).
    if (freewalk != null && !replaying) {
      final t = s.runtime.time;
      if (t - lastPopupCheck >= 0.5) {
        lastPopupCheck = t;
        final r = lua(
          'return tostring(SceneIsActive("ui_popupSplash.scene") '
          'and not SceneIsHidden("ui_popupSplash.scene"))',
        );
        if (r.isNotEmpty && r.first == 'true') {
          popupSince ??= t;
          if (t - popupSince > 1.5 && t - lastPopupPress > 3) {
            lastPopupPress = t;
            final p = agentScreenPos(s, 'ui_popupSplash_popupOption1_button');
            if (p != null) {
              marks.add('${t.toStringAsFixed(1)} popup: click');
              s.controls.hostCursor = (x: p.$1, y: p.$2);
              final at = s.pick(p.$1, p.$2);
              s.post(InputEvent(0x1080, 0, x: p.$1, y: p.$2, agent: at));
              releaseAt.add((
                t + 0.2,
                InputEvent(0x1080, 1, x: p.$1, y: p.$2, agent: at),
              ));
            }
          }
        } else {
          popupSince = null;
        }
      }
    }
    // A free run (Chase.lua: the QTE agent's "QTE - Player Movement
    // Script" Chase_Move, A/D move Jesse sideways): steer clear of the
    // enabled fail triggers ahead (Ep108's lava race: lava falls and the
    // hopscotch's missing stones), toward the nearest free lane.
    if (freewalk != null && !replaying) {
      final t = s.runtime.time;
      if (t - lastSteer >= 0.1) {
        lastSteer = t;
        final r = lua(_steerLua);
        final want = switch (r.isEmpty ? '' : r.first.toString()) {
          'A' => 65,
          'D' => 68,
          _ => null,
        };
        if (want != steerKey) {
          if (steerKey case final k?) {
            s.controls.keysDown.remove(k);
            s.post(InputEvent(k, 1));
          }
          if (want != null) {
            s.controls.keysDown.add(want);
            s.post(InputEvent(want, 0));
            marks.add('${t.toStringAsFixed(1)} steer ${r.first}');
          }
          steerKey = want;
        }
      }
    }
    s.tick(dt ?? 1 / 30);
    final t = s.runtime.time;
    if (watch != null && t >= nextWatch) {
      nextWatch = t + watchEvery;
      final r = lua(watch);
      watched.add('${t.toStringAsFixed(2)} ${r.isEmpty ? '' : r.first}');
    }
    final lines = s.runtime.log.lines;
    for (var i = seen; i < lines.length; i++) {
      final l = lines[i];
      final type = l['type'];
      // An untimed choice on screen (choices shown, none taken yet).
      if (type == 'choices') {
        choicesUp = true;
        lastChoices = [
          for (final c in (l['choices'] as List? ?? const []))
            '${(c as Map)['text']}',
        ];
      }
      if (type == 'choices') {
        roundOptions = [
          for (final c in (l['choices'] as List? ?? const []))
            if ((c as Map)['text'] case final String text)
              ((c['index'] as num).toInt(), text),
        ];
        roundKey = roundOptions.map((o) => o.$2).join('|');
        pickRoundAt = freewalk != null && deadly.contains(roundKey)
            ? t + 1.0
            : null;
        roundToPick = pickRoundAt != null;
      }
      if (type == 'choice') {
        choicesUp = false;
        pickRoundAt = null;
        roundToPick = false;
        final i = (l['index'] as num?)?.toInt();
        final text = l['default'] == true
            ? 'default'
            : roundOptions.where((o) => o.$1 == i).firstOrNull?.$2 ?? '$i';
        takenSinceOpen.add((roundKey, text));
      }
      if (type == 'scene_open' && '${l['scene']}'.startsWith('adv_')) {
        takenSinceOpen.clear();
      }
      // (With the free-walk driver: a scripted run may go on in the menus.)
      if (type == 'scene_open' &&
          l['scene'] == 'ui_menuMain.scene' &&
          freewalk != null) {
        marks.add('${t.toStringAsFixed(1)} END main menu');
        mainMenu = true;
      }
      if (type == 'scene_open' && '${l['scene']}'.startsWith('adv_')) {
        marks.add(
          '${t.toStringAsFixed(1)} OPEN ${l['scene']} '
          '(wall ${sw.elapsed.inSeconds} s)',
        );
      }
      // A dialog chore never started before (an amb_ timed beat, a chored
      // move): the game is busy, though the driver may still act.
      if (type == 'chore_start' &&
          ((l['priority'] as num?) ?? 0) >= 9800 &&
          startedChores.add('${l['file']}')) {
        activity = t;
        if (stalled) {
          marks.add('${t.toStringAsFixed(1)} resumed');
          stalled = false;
        }
      }
      // A line in a play mode (a free walk's nag) is no progress.
      if (type == 'line_start' && freewalk != null) {
        final pm = lua('return tostring(Game_IsPlayMode())');
        if (pm.isNotEmpty && pm.first == 'true') continue;
      }
      if (type == 'line_start' ||
          type == 'choices' ||
          type == 'scene_open' ||
          (type == 'chore_start' && '${l['file']}'.contains('cs_'))) {
        progress = t;
        if (activity < t) activity = t;
        if (stalled) {
          marks.add('${t.toStringAsFixed(1)} resumed');
          stalled = false;
        }
      }
    }
    seen = lines.length;
    // The main menu: the episode is over (and Game.lua's names are gone).
    if (mainMenu) break;
    // Game_EndEpisode has switched to the Menu project: Game.lua's names are
    // gone a few frames before the main menu's scene opens.
    final inGame = lua('return tostring(Game_GetMode ~= nil)');
    if (inGame.isEmpty || inGame.first != 'true') continue;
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
    bool exchangePlaying() {
      for (final (id, _) in [...s.dlg.instances]) {
        final n = s.dlg.currentNode(id);
        if (n is! ExchangeNode) continue;
        if (!'${n.chore.file}'.contains('_amb_') || t - lastQteSeen < 10) {
          return true;
        }
      }
      return false;
    }

    // Free walk only: a timed beat (a QTE timer's exchanges, a struggle)
    // runs with play mode off, and a pick there would cut it short; nor
    // while Jesse still walks to the last pick (a new pick stops the path).
    bool playMode() {
      final r = lua(
        'return tostring(Game_IsPlayMode() and not Navigate_IsPathing())',
      );
      return r.isNotEmpty && r.first == 'true';
    }

    // A timed round a death followed: its least-tried option.
    if (pickRoundAt case final at? when t >= at && choicesUp) {
      // Dialog_ActivateChoice acts only once the choice UI is up (the
      // Dialog mode).
      final m = lua('return tostring(Game_GetMode() == eModeDialog)');
      pickRoundAt = m.isNotEmpty && m.first == 'true' ? null : t + 0.5;
    }
    if (pickRoundAt == null && roundToPick) {
      roundToPick = false;
      var best = roundOptions.firstOrNull;
      var n = 1 << 30;
      for (final o in roundOptions) {
        final c = tried['choice:${o.$2}'] ?? 0;
        if (c < n) {
          n = c;
          best = o;
        }
      }
      if (best != null) {
        tried['choice:${best.$2}'] = n + 1;
        marks.add('${t.toStringAsFixed(1)} retry choice ${best.$2}');
        lua('Dialog_ActivateChoice(${best.$1 + 1})');
      }
    }
    // Crafting: lay the open recipe out (once per stall).
    if (freewalk != null &&
        !replaying &&
        t - progress > freewalk &&
        t - lastCraft > 30) {
      final r = lua(_craftLua);
      final res = r.isEmpty ? '' : r.first.toString();
      if (res.isNotEmpty) {
        lastCraft = t;
        lastPick = t;
        marks.add('${t.toStringAsFixed(1)} craft $res');
      }
    }
    if (freewalk != null &&
        !replaying &&
        t - progress > freewalk &&
        t - lastPick > freewalk &&
        !exchangePlaying() &&
        !qteShowing() &&
        (choicesUp || playMode())) {
      // An untimed dialog choice on screen: the least-tried option through
      // the choice UI (GameDialog.lua Dialog_ActivateChoice), which tears
      // the UI down and leaves the Dialog mode as a click does.
      final inDialog = lua('return tostring(Game_GetMode() == eModeDialog)');
      if (choicesUp &&
          lastChoices.isNotEmpty &&
          inDialog.isNotEmpty &&
          inDialog.first == 'true') {
        var k = 0, n = 1 << 30;
        for (var i = 0; i < lastChoices.length; i++) {
          final c = tried['choice:${lastChoices[i]}'] ?? 0;
          if (c < n) {
            n = c;
            k = i;
          }
        }
        tried['choice:${lastChoices[k]}'] = n + 1;
        lastPick = t;
        marks.add('${t.toStringAsFixed(1)} choice ${k + 1} ${lastChoices[k]}');
        lua('Dialog_ActivateChoice(${k + 1})');
        continue;
      }
      // The least-tried registered choice of any running dialog.
      (int, DlgChoiceEntry)? best;
      var bestN = 1 << 30;
      for (final (id, _) in [...s.dlg.instances]) {
        for (final e in s.dlg.choices(id)) {
          if (e.choiceId == null) continue;
          final n = tried['${e.dlg.dlog}/${e.child.name}'] ?? 0;
          if (n < bestN) {
            bestN = n;
            best = (id, e);
          }
        }
      }
      if (best case (final id, final e)) {
        lastPick = t;
        final key = '${e.dlg.dlog}/${e.child.name}';
        tried[key] = bestN + 1;
        marks.add('${t.toStringAsFixed(1)} freewalk pick $key');
        selectChoice(id, e.choiceId!);
      } else {
        // A free walk: the selectable, useable agents of the game scene
        // with their reticle verbs; the least-tried (agent, verb) is
        // used as the reticle does (ReticleVerbs_SetActiveVerb, then
        // Navigate_PathToAndUseAgent: Jesse walks there and uses it).
        final r = lua(r'''
          if not Game_IsPlayMode() then return "" end
          local out = {}
          for _, a in ipairs(SceneGetAgents(Game_GetScene())) do
            if a.mProps["Game Selectable"]
                and Game_GetUseNodeName(a) then
              ReticleVerbs_BuildVerbData(a)
              local texts = {}
              for _, v in ipairs(ReticleVerbs_GetAvailableVerbs()) do
                table.insert(texts, (string.gsub(tostring(v.Text), "[|,=]", " ")))
              end
              if table.getn(texts) > 0 then
                table.insert(out, AgentGetName(a) .. "=" .. table.concat(texts, "|"))
              end
            elseif a.mProps["Trigger Enabled"]
                and string.find(AgentGetName(a), "^trigger_dialog") then
              table.insert(out, AgentGetName(a) .. "=0")
            end
          end
          ReticleVerbs_BuildVerbData(nil)
          return table.concat(out, ",")
        ''');
        final cands = <String>[];
        final verbs = <String, String>{};
        // Peek: the shown directions (logic_peek's "Peek - Chore <dir>"),
        // unless a transition is under way.
        final pk = lua(r'''
          if Game_GetMode() ~= eModePeek or Peek_IsTransitioning() then
            return ""
          end
          local out = {}
          for _, d in ipairs({"Up", "Down", "Left", "Right"}) do
            if AgentGetProperty("logic_peek", "Peek - Chore " .. d) then
              table.insert(out, d)
            end
          end
          return table.concat(out, ",")
        ''');
        for (final d in (pk.isEmpty ? '' : pk.first.toString()).split(',')) {
          if (d.isNotEmpty) cands.add('peek#$d');
        }
        // InventorySelection (Ep108's choose-a-weapon station): Down picks
        // the next inventory item (SelectionDown: LogicSet of the item),
        // then the select button presents it (InventorySelection.imap 0x300
        // → InventorySelection_ButtonPress → the dialog's present node).
        if (s.input.active.contains('inventoryselection.imap') ||
            s.input.pending.contains('inventoryselection.imap')) {
          cands.add('inventory#present');
        }
        for (final c in (r.isEmpty ? '' : r.first.toString()).split(',')) {
          final i = c.lastIndexOf('=');
          if (i < 0) continue;
          final v = c.substring(i + 1);
          // A dialog trigger (=0): walk into it.
          if (v == '0') cands.add('${c.substring(0, i)}#0');
          if (v == '0') continue;
          final texts = v.split('|');
          for (var k = 1; k <= texts.length; k++) {
            cands.add('${c.substring(0, i)}#$k');
            verbs['${c.substring(0, i)}#$k'] = texts[k - 1];
          }
        }
        String? pick;
        // --prefer: the next "agent:Verb" in the queue when it is on offer.
        if (prefer.isNotEmpty) {
          final (agent, verb) = prefer.first;
          for (final c in cands) {
            if (c.startsWith('$agent#') &&
                (verb == null ||
                    verbs[c]?.toLowerCase() == verb.toLowerCase())) {
              pick = c;
              bestN = tried[c] ?? 0;
              prefer.removeAt(0);
              break;
            }
          }
        }
        for (final c in pick != null ? const <String>[] : cands) {
          final n = tried[c] ?? 0;
          if (n < bestN) {
            bestN = n;
            pick = c;
          }
        }
        if (pick != null) {
          lastPick = t;
          tried[pick] = bestN + 1;
          final h = pick.lastIndexOf('#');
          final name = pick.substring(0, h), k = pick.substring(h + 1);
          marks.add('${t.toStringAsFixed(1)} freewalk use $pick');
          if (name == 'inventory') {
            s.post(InputEvent(40, 0));
            releaseAt.add((t + 0.2, InputEvent(40, 1)));
            releaseAt.add((t + 0.6, InputEvent(0x1080, 0, x: 0.5, y: 0.5)));
            releaseAt.add((t + 0.8, InputEvent(0x1080, 1, x: 0.5, y: 0.5)));
          } else if (name == 'peek') {
            // Peek.imap: the arrow key's begin starts the peek chore.
            final key = const {
              'Up': 38,
              'Down': 40,
              'Left': 37,
              'Right': 39,
            }[k]!;
            s.post(InputEvent(key, 0));
            releaseAt.add((t + 0.5, InputEvent(key, 1)));
          } else if (k == '0') {
            lua('''
              local a = AgentFind("$name")
              ThreadStart(function() AgentPathToAgent(Game_GetPlayer(), a) end)
            ''');
          } else {
            lua('''
            local a = AgentFind("$name")
            ReticleVerbs_BuildVerbData(a)
            local v = ReticleVerbs_GetAvailableVerbs()[$k]
            if v then
              ReticleVerbs_SetActiveVerb(v)
              ThreadStart(function() Navigate_PathToAndUseAgent(a) end)
            end
          ''');
          }
        }
      }
    }
    if (!stalled && t - activity > 60) {
      stalled = true;
      final r = lua(
        'return tostring(Game_IsPlayMode()) .. "|" .. '
        'tostring(Dialog_GetCurrentID()) .. "|" .. '
        'tostring(AgentGetProperty("logic_script", "Script - Current"))',
      );
      marks.add(
        '${t.toStringAsFixed(1)} STALL since ${activity.toStringAsFixed(1)}: '
        'playmode|dialog|script = ${r.isEmpty ? '?' : r.first}',
      );
      for (final (id, _) in [...s.dlg.instances]) {
        final n = s.dlg.currentNode(id);
        marks.add(
          '    dlg $id ${s.dlg.currentDialog(id)?.dlog} '
          'node ${n?.header.name} (${n?.runtimeType}), choices '
          '${[for (final e in s.dlg.choices(id)) e.child.name]}',
        );
      }
    }
    if (stalled && t - activity > 300) break;
  }
  marks.add(
    'end t=${s.runtime.time.toStringAsFixed(1)} '
    'sliceEnded=${s.sliceEnded} wall=${sw.elapsed.inSeconds} s',
  );
  final unbound = [
    for (final e in s.lua.api.coverage().entries)
      if (!e.value.$2 && e.value.$1 > 0) '${e.key} ${e.value.$1}',
  ]..sort();
  Directory(out).createSync(recursive: true);
  File('$out/marks.txt').writeAsStringSync(marks.join('\n'));
  File('$out/unbound.txt').writeAsStringSync(unbound.join('\n'));
  File(
    '$out/problems.txt',
  ).writeAsStringSync(s.runtime.engine.problems.join('\n'));
  File('$out/log.txt').writeAsStringSync(log.toSet().join('\n'));
  File('$out/events.txt').writeAsStringSync(
    [
      for (final l in s.runtime.log.lines)
        if (const {
              'scene_open',
              'choices',
              'choice',
              'dialog_start',
              'dialog_end',
              'warning',
              'slice_end',
            }.contains(l['type']) ||
            (l['type'] == 'chore_start' && '${l['file']}'.contains('cs_')))
          '${(l['t'] as num).toStringAsFixed(2)} ${l['type']} '
              '${l['scene'] ?? l['file'] ?? l['what'] ?? l['node'] ?? ''}',
    ].join('\n'),
  );
  if (allEvents) {
    File('$out/log_timed.txt').writeAsStringSync(timedLog.join('\n'));
    File('$out/events.jsonl').writeAsStringSync(
      [for (final l in s.runtime.log.lines) jsonEncode(l)].join('\n'),
    );
  }
  if (watch != null) {
    File('$out/watch.txt').writeAsStringSync(watched.join('\n'));
  }
  // The event stores the run wrote to (the save slot's log), as the user
  // store keeps them.
  for (final st in s.events.stores) {
    if (st.name.toLowerCase().startsWith('generatedlog')) continue;
    File('$out/estores/${st.name}.json')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(jsonEncode(st.toJson()));
  }
  if (args.contains('--lines')) {
    // Every runtime log line as JSON (debugging a route).
    File('$out/lines.jsonl').writeAsStringSync(
      [for (final l in s.runtime.log.lines) jsonEncode(l)].join('\n'),
    );
  }
  if (recorder != null) {
    recorder.detach();
    final lines = const LineSplitter().convert(recorder.toJsonLines());
    final header = jsonDecode(lines.first) as Map<String, Object?>;
    header['probeChunks'] = [
      for (final e
          in chunkIds.entries.toList()
            ..sort((a, b) => a.value.compareTo(b.value)))
        e.key,
    ];
    final byFrame = <int, List<Object>>{};
    for (final (f, a) in probeActions) {
      (byFrame[f] ??= []).add(a);
    }
    final b = StringBuffer()..writeln(jsonEncode(header));
    for (var i = 1; i < lines.length; i++) {
      final acts = byFrame[i - 1];
      if (acts == null) {
        b.writeln(lines[i]);
      } else {
        final f = jsonDecode(lines[i]) as Map<String, Object?>;
        f['probe'] = acts;
        b.writeln(jsonEncode(f));
      }
    }
    final bytes = utf8.encode(b.toString());
    final path = record!;
    File(
      path,
    ).writeAsBytesSync(path.endsWith('.gz') ? gzip.encode(bytes) : bytes);
  }
  print(marks.join('\n'));
  print('unbound: ${unbound.length}');
  exit(0);
}

/// The free-run steering key: "A", "D" or "" (none). Active while a QTE
/// agent of the game scene moves the player through Chase_Move. The enabled
/// triggers named "*fail*" within 12 m ahead (in the camera's frame, Jesse
/// running away from it) block their x span plus a margin; the target is
/// the free x nearest Jesse's. A moves Jesse along −x when Jesse is at
/// negative camera z (Chase.lua's update flips the stick when z > 0).
const _steerLua = r'''
local scene = Game_GetScene and Game_GetScene()
local p = Game_GetPlayer and Game_GetPlayer()
if not scene or not p or not Game_ModeIsOnStack(eModeQTE) then return "" end
local active = false
for _, a in ipairs(SceneGetAgents(scene)) do
  if a.mProps["QTE - Player Movement Enabled"]
      and a.mProps["QTE - Player Movement Script"] == "Chase_Move" then
    active = true
    break
  end
end
if not active then return "" end
local cam = AgentGetCamera(p)
if not cam then return "" end
local pp = AgentWorldToLocal(cam, AgentGetWorldPos(p))
local fwd = pp.z > 0 and 1 or -1
local margin = 0.6
local spans = {}
for _, a in ipairs(SceneGetAgents(scene)) do
  local name = string.lower(AgentGetName(a))
  if string.find(name, "fail") and a.mProps["Trigger Enabled"] then
    local sp = AgentGetSceneProperties(a)
    local mn, mx = sp["Extents Min"], sp["Extents Max"]
    if mn and mx then
      local x0, x1, z0, z1 = 1e9, -1e9, 1e9, -1e9
      for _, cx in ipairs({mn.x, mx.x}) do
        for _, cy in ipairs({mn.y, mx.y}) do
          for _, cz in ipairs({mn.z, mx.z}) do
            local w = AgentLocalToWorld(a, Vector(cx, cy, cz))
            local c = AgentWorldToLocal(cam, w)
            x0 = math.min(x0, c.x) x1 = math.max(x1, c.x)
            z0 = math.min(z0, c.z) z1 = math.max(z1, c.z)
          end
        end
      end
      local near = math.min((z0 - pp.z) * fwd, (z1 - pp.z) * fwd)
      local far = math.max((z0 - pp.z) * fwd, (z1 - pp.z) * fwd)
      if far > -0.3 and near < 12 then
        table.insert(spans, {x0 - margin, x1 + margin})
      end
    end
  end
end
local function blocked(x)
  for _, s in ipairs(spans) do
    if x > s[1] and x < s[2] then return true end
  end
  return false
end
if not blocked(pp.x) then return "" end
local best, bestd
for _, s in ipairs(spans) do
  for _, x in ipairs({s[1] - 0.05, s[2] + 0.05}) do
    if not blocked(x) then
      local d = math.abs(x - pp.x)
      if not bestd or d < bestd then best, bestd = x, d end
    end
  end
end
if not best then return "" end
local dx = best - pp.x
-- A: camera x falls when Jesse is at negative z, rises at positive z.
local aSign = pp.z > 0 and 1 or -1
if (dx > 0) == (aSign > 0) then return "A" end
return "D"
''';

/// Lays out Crafting.lua's first open recipe: returns what it placed, or ""
/// when not crafting. The recipe list is a local of Crafting.lua (an
/// upvalue of Crafting_AddRecipe: the table whose entries have `recipe`).
const _craftLua = r'''
if Game_GetMode() ~= eModeCrafting or not debug then return "" end
local recipes
local i = 1
while true do
  local n, v = debug.getupvalue(Crafting_AddRecipe, i)
  if not n then break end
  if type(v) == "table" and type(v[1]) == "table" and v[1].recipe then
    recipes = v
  end
  i = i + 1
end
if not recipes then return "" end
local recipe = recipes[1].recipe
local prefixes = {
  {"BottomLeft", "Bottom", "BottomRight"},
  {"MiddleLeft", "Middle", "MiddleRight"},
  {"TopLeft", "Top", "TopRight"}
}
local placed = {}
ThreadStart(function()
  for r = 1, 3 do
    for c = 1, 3 do
      local want = recipe[r] and recipe[r][c]
      local slot = AgentFind("obj_logicalCrafting" .. prefixes[r][c])
      if want and slot and not Crafting_IsSlotFilled(r, c) then
        for n = 1, 16 do
          local b = AgentFind("ui_inventory_icon" .. n)
          local item = b and Inventory_GetItemFromButton(b)
          if item and (item.propValue or 0) > 0
              and string.match(string.lower(item.key), string.lower(want)) then
            Crafting_CursorSelect(nil, b)
            Crafting_CursorSelect(slot, nil)
            Yield()
            Crafting_CursorSelect(nil, nil)
            break
          end
        end
      end
    end
  end
end)
for r = 1, 3 do
  for c = 1, 3 do
    if recipe[r] and recipe[r][c] then table.insert(placed, recipe[r][c]) end
  end
end
return table.concat(placed, ",")
''';
