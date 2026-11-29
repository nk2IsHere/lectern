part of 'probe_run.dart';

/// --person's state: the use under way and the device input it holds.
class _Person {
  /// The agent the reticle is being moved onto, and since when.
  String? target;
  var aimSince = 0.0;

  /// The last press or click, and the next peek direction to try.
  var lastAct = -1e9;
  var dir = 0;

  /// The direction the view was last turned to.
  String? last;

  /// A peek seen still (no transition) since this time.
  double? stillSince;

  /// Held keys and buttons: (release time, VK, posted code).
  final held = <(double, int, int)>[];

  /// The verb chosen for [target] (kept while its icon is aimed at).
  (String, String)? verb;

  /// Where Jesse stood when an agent's dot was last on the screen (a Lua
  /// vector), and the target walked back there for since its aim began.
  final seenFrom = <String, String>{};
  String? homeFor;

  /// Uses tried: an agent (`name`) and an agent's verb (`name#Verb`).
  final tried = <String, int>{};

  /// The dialog trigger being walked into, since when, the shortest path
  /// left to it so far and when it last fell by half a metre, and the walk
  /// keys held for it.
  String? walkTo;
  var walkSince = 0.0;
  var walkMoved = 0.0;
  var walkBest = double.infinity;

  /// When a walk was paused (a beat, a fight or a cutscene on the way),
  /// and the scene it began in.
  double? walkHeld;
  String? walkScene;

  /// The last walk-box path's length and how far its end is from its goal
  /// on the ground and in height (more than a few metres when the goal is
  /// off the boxes).
  var pathLeft = double.infinity;
  var pathGap = 0.0;
  var pathDrop = 0.0;
  final walkKeys = <int>{};
  final walked = <String, int>{};

  /// Walk targets found off the walk boxes, with the boxes Jesse was on.
  /// They are passed over while he is on those boxes, until the next round.
  final offBox = <String, String>{};

  /// Where the walk keys last made headway and when, and the turn tried
  /// against a wall since.
  (double, double)? steerFrom;
  var steerMoved = 0.0;
  var wiggle = 0;

  /// --stand: the trigger being stood on, since when Jesse reached it, and
  /// how often each was taken.
  String? standOn;
  double? standSince;
  final stood = <String, int>{};

  /// --person-keys: when the choice on screen showed, and the keys pressed
  /// for it so far.
  double? choiceAt;
  var choiceKeys = 0;

  /// A free build's click due once the pointer's move has reached the
  /// game: (when, 0x1080 or 0x1081).
  (double, int)? pendingClick;
  var inBuild = false;

  /// An item station's Down was pressed and its click is next.
  var handed = false;

  /// A crafting click's slot or button, aimed at again when the pointer
  /// came to rest off it (the table's camera still moving).
  String? craftTarget;

  /// Rounds of trying everything again, and when the last began.
  var rounds = 0;
  var lastRound = -1e9;

  /// When the free walk last found nothing to try (noted every 10 s).
  var idleNote = -1e9;

  /// When the end screen's continue button showed.
  double? endAt;
}

const _peekKeys = {'Up': 0x57, 'Down': 0x53, 'Left': 0x41, 'Right': 0x44};
const _opposite = {
  'Up': 'Down',
  'Down': 'Up',
  'Left': 'Right',
  'Right': 'Left',
};

/// Reticle.lua's verb buttons by direction (kDefaultButtonAgentNames).
const _verbIcons = {
  'South': 'ui_reticle_icon1',
  'East': 'ui_reticle_icon2',
  'North': 'ui_reticle_icon3',
  'West': 'ui_reticle_icon4',
};

/// The mouse's travel per frame while aiming (a quarter of the screen in
/// about a quarter second at 30 frames a second).
const _aimStep = 0.03;

extension _ProbePerson on ProbeRun {
  /// --person: the moments --human leaves to direct calls, played with
  /// the device events a player's window posts (pointer travel with its
  /// move event, the buttons as 0x1080/0x1081 with the agent under the
  /// cursor, keys as their VKs, each held in `keysDown` while down), so
  /// the recorded route replays in the player. A peek: the directions'
  /// keys in turn, an agent in view aimed at and clicked. A free walk or
  /// station: the least-tried dot aimed at and its least-tried verb
  /// clicked; nothing left, Jesse walked by W, A, S and D to a dialog
  /// trigger or an agent. Crafting, the free build and the end screen by
  /// their own steps below.
  void _personStep() {
    final p = person;
    _personRelease();
    // A fight is --combat's (with _personApproach for the walking). It
    // pauses a walk under way.
    if (combat && combatSince >= 0 && p.walkTo != null) p.walkHeld ??= t;
    if (p.held.isNotEmpty || (combat && combatSince >= 0)) return;
    final r = lua(_personLua);
    final f = r.isEmpty ? const <String>[] : '${r.first}'.split('|');
    if (f.length < 11) {
      _personStopWalk();
      p.target = null;
      return;
    }
    final mode = f[0];
    if (mode == 'Menu') {
      _personStopWalk();
      _personEndScreen();
      return;
    }
    if (mode == 'FreeBuild') {
      _personStopWalk();
      // A person looks at the build before the first click.
      if (!p.inBuild) p.lastAct = t;
      p.inBuild = true;
      _personBuild();
      return;
    }
    if (p.inBuild) {
      // The build's tries and demonstration start afresh at the next one.
      p
        ..inBuild = false
        ..pendingClick = null;
      lua('MCSM_PB = nil');
    }
    if (mode == 'Crafting') {
      _personStopWalk();
      _personCraft();
      return;
    }
    if (mode == 'Dialog' && personKeys) {
      _personKeyChoice();
      return;
    }
    final useables = f[4].isEmpty ? const <String>[] : f[4].split(',');
    final selected = f[5];
    final hidden = f[6] == 'true';
    final verbs = [
      for (final v in f[7].isEmpty ? const <String>[] : f[7].split(','))
        if (v.lastIndexOf('~') case final i when i > 0)
          (v.substring(0, i), v.substring(i + 1)),
    ];
    p
      ..choiceAt = null
      ..choiceKeys = 0;
    if (mode == 'Peek') {
      _personStopWalk();
      _personPeek(f, useables, selected, hidden);
      return;
    }
    p.stillSince = null;
    final free = f[8] == 'true' && f[9] != 'true';
    // A beat in a play mode waits unless it shows a dot to use. Ep104's
    // barge station gives 5 s for its flint and steel (timer_flintAndSteel).
    if (!free || (exchangePlaying() && useables.isEmpty) || qteShowing()) {
      // A beat, a fight or a cutscene on the way pauses a walk, which goes
      // on after it. On Ep104's maze top the 275 m walk to the jump-down
      // passes a friend's beat and the witch's fight.
      if (p.walkTo != null) {
        _personReleaseWalkKeys();
        p.walkHeld ??= t;
      }
      p.target = null;
      return;
    }
    if (t - p.lastAct < 2 || t - progress < 2) return;
    // A station that asks for an item (InventorySelection.lua, Ep108's
    // arena): Down takes the next item into Jesse's hand, then a click
    // presents it (InventorySelection.imap's Confirm).
    if (s.input.active.contains('inventoryselection.imap')) {
      _personStopWalk();
      p.handed = !p.handed;
      marks.add(
        '${t.toStringAsFixed(2)} person: ${p.handed ? 'next item, key Down' : 'present the item'}',
      );
      p.handed ? _personPress(0x28, 0.1) : _personClickAt(0.5, 0.5);
      return;
    }
    // The dots to try: on the screen first, then those the camera has to
    // be turned to (or Jesse walked toward).
    final onScreen = _onScreen(useables);
    final cands = [
      ...onScreen,
      for (final u in useables)
        if (!onScreen.contains(u) && agentScreenPos(s, u) != null) u,
    ]..removeWhere((u) => (p.tried[u] ?? 0) >= 3 || _avoided(u));
    if (p.walkTo != null && p.walkScene != s.scenes.bottomScene?.name) {
      _personStopWalk();
    }
    if (p.walkTo != null && cands.isEmpty) {
      if (p.walkHeld case final held?) {
        p
          ..walkSince += t - held
          ..walkMoved = t
          ..walkBest = double.infinity
          ..walkHeld = null;
      }
      _personWalk();
      return;
    }
    // A dot that shows during a walk pauses it while the dot is tried.
    // Ep104's vines station shows its Climb dot a second after the station
    // opens and fails after 8 s.
    if (p.walkTo != null && p.walkHeld == null) {
      marks.add('${t.toStringAsFixed(2)} person: a dot showed, walk paused');
      _personReleaseWalkKeys();
      p.walkHeld = t;
    }
    if (cands.isEmpty) {
      _personStartWalk();
      // Everything tried and walked to: the game may have changed since
      // (an item got, a verb added), so round again, as a person goes back
      // over the room.
      if (progress > p.lastRound) p.rounds = 0;
      if (p.walkTo == null && t - p.lastRound > 20 && p.rounds < 8) {
        p
          ..tried.clear()
          ..walked.clear()
          ..offBox.clear()
          ..rounds += 1
          ..lastRound = t;
        marks.add('${t.toStringAsFixed(2)} person: everything tried, again');
        return;
      }
      if (p.walkTo == null && t - p.idleNote > 10) {
        p.idleNote = t;
        marks.add(
          '${t.toStringAsFixed(2)} person: nothing to try '
          '(dots ${useables.join(' ')}; tried ${[for (final u in useables) p.tried[u] ?? 0]})',
        );
      }
      return;
    }
    _personUse(cands, onScreen, selected, hidden, verbs);
  }

  /// --person-keys: a choice on screen taken with the keyboard alone, as
  /// DIALOG.imap allows: 1.5 s after it shows, Down (DialogChoices.lua's
  /// Buttons_OnDown moves the selection), then Enter (Dialog_OnButtonEnter
  /// presses the selected button).
  void _personKeyChoice() {
    final p = person;
    if (!choicesUp) return;
    p.choiceAt ??= t;
    if (t - p.choiceAt! < 1.5 || t - p.lastAct < 0.5) return;
    if (p.choiceKeys == 0) {
      marks.add('${t.toStringAsFixed(2)} person: choice key Down');
      _personPress(0x28, 0.1);
      p.choiceKeys = 1;
    } else if (p.choiceKeys == 1) {
      marks.add('${t.toStringAsFixed(2)} person: choice key Enter');
      _personPress(0x0d, 0.1);
      p.choiceKeys = 2;
    } else if (t - p.lastAct > 3) {
      // Nothing taken: try again from Down.
      p.choiceKeys = 0;
    }
  }

  /// The end of the episode's stats screen: its continue button (the one
  /// whose command is Menu_Stats_EndEpisodeContinue) clicked two seconds
  /// after the closing credits have ended.
  void _personEndScreen() {
    final p = person;
    final r = lua(
      'if not rawget(_G, "Credits_IsPlaying") or Credits_IsPlaying() then return "" end '
      'for _, n in ipairs({"ui_stats_buttonCTA", "ui_stats_buttonShare", '
      '"ui_stats_buttonBranchContinue"}) do '
      'if AgentExists(n) and not AgentIsHidden(n) and string.find(tostring('
      'AgentGetProperty(n, "Button - Command")), "EndEpisodeContinue", 1, true) '
      'then return n end end return ""',
    );
    final b = r.isEmpty ? '' : '${r.first}';
    if (b.isEmpty) {
      p.endAt = null;
      return;
    }
    p.endAt ??= t;
    if (t - p.endAt! < 2 || t - p.lastAct < 3) return;
    final at = agentScreenPos(s, b);
    if (at == null) return;
    marks.add('${t.toStringAsFixed(2)} person: click $b');
    _personClickAt(at.$1, at.$2);
  }

  /// A free build by mouse ([_personBuildLua]'s steps): an inventory
  /// button or the done button clicked; a face pointed at (its move event
  /// puts Build.lua's preview there), then clicked 0.3 s later; a wrong
  /// block pointed at and right-clicked (Build.imap's MouseR removes it).
  void _personBuild() {
    final p = person;
    if (p.pendingClick case final c?) {
      if (t < c.$1) return;
      p.pendingClick = null;
      final code = c.$2;
      final at = s.controls.cursor;
      // A face hidden by another block puts the preview or the cursor on
      // that block, where a click builds or removes the wrong one. The step
      // is left for its next face, as a person looks before clicking.
      final on = lua(_personBuildAimLua);
      if (on.isEmpty || on.first != 'true') {
        marks.add('${t.toStringAsFixed(2)} person: build aim missed');
        p.lastAct = t;
        return;
      }
      marks.add(
        '${t.toStringAsFixed(2)} person: build ${code == 0x1081 ? 'right ' : ''}click',
      );
      s.controls.keysDown.add(code == 0x1081 ? 2 : 1);
      s.post(InputEvent(code, 0, x: at.x, y: at.y, agent: s.pick(at.x, at.y)));
      p.held.add((t + 0.1, code == 0x1081 ? 2 : 1, code));
      p.lastAct = t;
      return;
    }
    if (t - p.lastAct < 0.8) return;
    final r = lua(_personBuildLua);
    final v = r.isEmpty ? '' : '${r.first}';
    final i = v.indexOf('=');
    if (i < 0) return;
    final kind = v.substring(0, i), arg = v.substring(i + 1);
    marks.add('${t.toStringAsFixed(2)} person: build $kind $arg');
    // A build step is the game going on for the stall check. Ep201's
    // statue takes about 300 s of them with no chore or line.
    activity = t;
    if (kind == 'orbit') {
      // About a quarter turn at the orbit camera's top speed.
      if (_peekKeys[arg] case final vk?) _personPress(vk, 1.7);
      return;
    }
    if (kind == 'icon' || kind == 'done') {
      final at = agentScreenPos(s, arg);
      if (at != null) _personClickAt(at.$1, at.$2);
      return;
    }
    final xy = arg.split(',').map(double.parse).toList();
    s.controls.hostCursor = (x: xy[0], y: xy[1]);
    s.post(InputEvent(0x310, 0, x: xy[0], y: xy[1]));
    p
      ..pendingClick = (t + 0.3, kind == 'remove' ? 0x1081 : 0x1080)
      ..lastAct = t;
  }

  /// A crafting table by mouse: each step a click on the agent
  /// [_personCraftLua] names, the pointer moved onto it first (the table
  /// shows the cursor and does not re-centre it); 0.8 s apart (the
  /// table ignores a click within 0.5 s of the last).
  void _personCraft() {
    final p = person;
    if (p.pendingClick case final c?) {
      if (t < c.$1) return;
      p.pendingClick = null;
      final at = s.controls.cursor;
      final target = p.craftTarget;
      if (target != null && s.pick(at.x, at.y)?.name != target) {
        final again = _visiblePoint(target);
        if (again != null) {
          s.controls.hostCursor = (x: again.$1, y: again.$2);
          s.post(InputEvent(0x310, 0, x: again.$1, y: again.$2));
          p.pendingClick = (t + 0.3, 0x1080);
          return;
        }
      }
      _personClick(at: (x: at.x, y: at.y));
      return;
    }
    if (t - p.lastAct < 0.8) return;
    final r = lua(_personCraftLua);
    final v = r.isEmpty ? '' : '${r.first}';
    final i = v.indexOf('=');
    if (i < 0) return;
    final agent = v.substring(i + 1);
    final at = _visiblePoint(agent);
    if (at == null) return;
    marks.add(
      '${t.toStringAsFixed(2)} person: craft ${v.substring(0, i)} $agent',
    );
    activity = t;
    // The pointer comes to rest on the slot and the click follows 0.3 s
    // later: the mine's table camera still moves after an item is picked
    // up, so the slot under a fixed point changes (aimed at again above).
    s.controls.hostCursor = (x: at.$1, y: at.$2);
    s.post(InputEvent(0x310, 0, x: at.$1, y: at.$2));
    p
      ..pendingClick = (t + 0.3, 0x1080)
      ..craftTarget = agent
      ..lastAct = t;
  }

  /// Where a person clicks [agent]: its Selectable box centre when the pick
  /// finds it there, else the nearest point around it that the pick gives
  /// to it.
  (double, double)? _visiblePoint(String agent) {
    final at = agentScreenPos(s, agent);
    if (at == null) return null;
    bool hits(double x, double y) => s.pick(x, y)?.name == agent;
    if (hits(at.$1, at.$2)) return at;
    for (var r = 1; r <= 8; r++) {
      final d = r * 0.006;
      for (final (dx, dy) in [
        (0.0, -d),
        (0.0, d),
        (-d, 0.0),
        (d, 0.0),
        (-d, -d),
        (d, -d),
        (-d, d),
        (d, d),
      ]) {
        if (hits(at.$1 + dx, at.$2 + dy)) return (at.$1 + dx, at.$2 + dy);
      }
    }
    return at;
  }

  /// The pointer moved to (x, y) (its move event) and clicked there.
  void _personClickAt(double x, double y) {
    s.controls.hostCursor = (x: x, y: y);
    s.post(InputEvent(0x310, 0, x: x, y: y));
    _personClick(at: (x: x, y: y));
  }

  /// [useables] whose Selectable box centre is on the screen.
  List<String> _onScreen(List<String> useables) => [
    for (final u in useables)
      if (agentScreenPos(s, u) case final q?
          when q.$1 > 0 && q.$1 < 1 && q.$2 > 0 && q.$2 < 1)
        u,
  ];

  void _personRelease() {
    person.held.removeWhere((h) {
      if (t < h.$1) return false;
      s.controls.keysDown.remove(h.$2);
      final c = s.controls.cursor;
      s.post(
        InputEvent(
          h.$3,
          1,
          x: c.x,
          y: c.y,
          agent: h.$3 == 0x1080 ? s.pick(c.x, c.y) : null,
        ),
      );
      return true;
    });
  }

  void _personPeek(
    List<String> f,
    List<String> useables,
    String selected,
    bool hidden,
  ) {
    final p = person;
    final moving = f[1] == 'true', away = f[2] == 'true';
    final dirs = f[3].isEmpty ? const <String>[] : f[3].split(',');
    if (moving) {
      p.stillSince = null;
      return;
    }
    final still = p.stillSince ??= t;
    // An agent to use in view: the reticle onto it, then a click.
    final onScreen = _onScreen(useables);
    if (onScreen.isNotEmpty && !hidden) {
      onScreen.sort((a, b) => (p.tried[a] ?? 0).compareTo(p.tried[b] ?? 0));
      final target = p.target != null && onScreen.contains(p.target)
          ? p.target!
          : onScreen.first;
      if (target != p.target) {
        p
          ..target = target
          ..aimSince = t;
        marks.add('${t.toStringAsFixed(2)} person: aim at $target');
      }
      if (selected == target && t - p.lastAct > 0.5) {
        p.tried[target] = (p.tried[target] ?? 0) + 1;
        marks.add('${t.toStringAsFixed(2)} person: click $target');
        _personClick();
        return;
      }
      _personAim(target);
      return;
    }
    // --prefer's next peek step ("peek[@scene]:<Direction>" or ":Select").
    final want = _personPrefer();
    final peekWant = want?.$1 == 'peek' ? want!.$2 : null;
    if (peekWant != null && t - still > 1.0 && t - p.lastAct > 1.0) {
      if (peekWant == 'Select' && f[10].isNotEmpty) {
        prefer.removeAt(0);
        marks.add('${t.toStringAsFixed(2)} person: click for ${f[10]}');
        _personClick();
        return;
      }
      if (dirs.contains(peekWant) && !away) {
        prefer.removeAt(0);
        p.last = peekWant;
        marks.add('${t.toStringAsFixed(2)} person: peek key $peekWant');
        _personPress(_peekKeys[peekWant]!, 0.15);
        return;
      }
    }
    // A view with its own dialog (a big choice: the hub's Petra or Lukas):
    // a click, which the left button's Confirm (0x300) makes Peek_OnSelect.
    if (peekWant == null &&
        f[10].isNotEmpty &&
        t - still > 1.5 &&
        t - p.lastAct > 1.5) {
      marks.add('${t.toStringAsFixed(2)} person: click for ${f[10]}');
      _personClick();
      return;
    }
    // Nothing to use: after a second still, back to the middle with the
    // opposite key, else the next shown direction's key.
    if (dirs.isEmpty || t - still < 1.0 || t - p.lastAct < 1.0) return;
    final String d;
    if (away && p.last != null) {
      d = _opposite[p.last]!;
    } else {
      d = p.last = dirs[p.dir++ % dirs.length];
    }
    marks.add('${t.toStringAsFixed(2)} person: peek key $d');
    _personPress(_peekKeys[d]!, 0.15);
  }

  /// A free walk's or station's use: the reticle onto [onScreen]'s
  /// least-tried agent; once selected, its least-tried verb clicked.
  void _personUse(
    List<String> cands,
    List<String> onScreen,
    String selected,
    bool hidden,
    List<(String, String)> verbs,
  ) {
    final p = person;
    var target = p.target;
    final want = _personPrefer();
    if (want != null && cands.contains(want.$1) && target != want.$1) {
      target = p.target = want.$1;
      p
        ..aimSince = t
        ..verb = null
        ..homeFor = null;
      marks.add('${t.toStringAsFixed(2)} person: aim at $target (prefer)');
    }
    if (target == null || !cands.contains(target)) {
      // The least-tried, a dot on the screen before one off it.
      int rank(String a) =>
          (p.tried[a] ?? 0) * 2 + (onScreen.contains(a) ? 0 : 1);
      cands.sort((a, b) => rank(a).compareTo(rank(b)));
      target = p.target = cands.first;
      p
        ..aimSince = t
        ..verb = null
        ..homeFor = null;
      marks.add('${t.toStringAsFixed(2)} person: aim at $target');
    }
    if (selected != target || hidden) {
      // Off the screen: the reticle pushed toward it (the pan camera
      // turns), after 2.5 s Jesse walked toward it too; given up after 3 s
      // on the screen, or 8 s in all.
      final on = onScreen.contains(target);
      if ((on && t - p.aimSince > 3) || t - p.aimSince > 8) {
        _personReleaseWalkKeys();
        p.tried[target] = (p.tried[target] ?? 0) + 1;
        p.target = null;
        marks.add('${t.toStringAsFixed(2)} person: gave up aiming at $target');
        return;
      }
      if (on) {
        _personReleaseWalkKeys();
        final r = lua(
          'local p = AgentGetWorldPos(Game_GetPlayer()) '
          'return string.format("Vector(%.3f, %.3f, %.3f)", p.x, p.y, p.z)',
        );
        if (r.isNotEmpty) p.seenFrom[target] = '${r.first}';
        _personAim(target);
        return;
      }
      final at = agentScreenPos(s, target);
      if (at != null) {
        _personAimAt(at.$1.clamp(0.02, 0.98), at.$2.clamp(0.02, 0.98));
      }
      if (t - p.aimSince > 2.5) {
        _personSteer('AgentGetWorldPos(AgentFind("$target"))', reach: 1.5);
      }
      return;
    }
    _personReleaseWalkKeys();
    final wantVerb = want != null && want.$1 == target ? want.$2 : null;
    if (want != null && want.$1 == target) prefer.removeAt(0);
    if (verbs.length <= 1) {
      final key = '$target#${verbs.firstOrNull?.$1}';
      p.tried[target] = (p.tried[target] ?? 0) + 1;
      p.tried[key] = (p.tried[key] ?? 0) + 1;
      p.target = null;
      marks.add('${t.toStringAsFixed(2)} person: click $key');
      _personClick();
      return;
    }
    // Several verbs: the least-tried one's icon, aimed at, then clicked.
    var pick = verbs.first;
    for (final v in verbs) {
      if ((p.tried['$target#${v.$1}'] ?? 0) <
          (p.tried['$target#${pick.$1}'] ?? 0)) {
        pick = v;
      }
    }
    for (final v in verbs) {
      if (wantVerb != null && v.$1.toLowerCase() == wantVerb.toLowerCase()) {
        pick = v;
      }
    }
    if (p.verb case final v? when verbs.contains(v)) pick = v;
    p.verb = pick;
    final icon = _verbIcons[pick.$2];
    if (icon == null) return;
    // Where the icon is (its logical screen position) and whether the
    // reticle is on it, as Reticle_OnMouseLDown tests
    // (AgentAtLogicalScreenPos at the reticle).
    final r = lua(
      'local i = AgentFind("$icon") if not i then return "" end '
      'local p = AgentGetLogicalScreenPos(i) '
      'local u = AgentAtLogicalScreenPos(ReticleController_GetScreenPos()) '
      'return string.format("%.5f,%.5f,%s", p.x, p.y, '
      'tostring(u ~= nil and AgentGetName(u) == "$icon"))',
    );
    final v = r.isEmpty ? const <String>[] : '${r.first}'.split(',');
    if (v.length != 3) return;
    if (v[2] == 'true') {
      final key = '$target#${pick.$1}';
      p.tried[target] = (p.tried[target] ?? 0) + 1;
      p.tried[key] = (p.tried[key] ?? 0) + 1;
      p.target = null;
      p.verb = null;
      marks.add('${t.toStringAsFixed(2)} person: click $key ($icon)');
      _personClick();
      return;
    }
    final ix = double.parse(v[0]), iy = double.parse(v[1]);
    // The icon off the screen (the dot at its edge): Jesse walked toward
    // the agent until it is in reach of the reticle, as a person steps
    // closer to see it.
    final off = ix < 0.04 || ix > 0.96 || iy < 0.08 || iy > 0.92;
    // From some spots the camera leaves the dot past the edge, so its
    // verbs open off the screen, in the exe as here: back to where the dot
    // was last on the screen, as a person walks back to see it.
    final home = p.seenFrom[target];
    if (off && home != null && p.homeFor != target) {
      p
        ..homeFor = target
        ..aimSince = t;
      marks.add(
        '${t.toStringAsFixed(2)} person: verbs off the screen, back to where $target was seen',
      );
    }
    if (off &&
        home != null &&
        t - p.aimSince < 12 &&
        _personSteer(home, reach: 0.5)) {
      return;
    }
    if (off && t - p.aimSince < 12) {
      _personSteer('AgentGetWorldPos(AgentFind("$target"))', reach: 1.0);
      _personAimAt(ix.clamp(0.04, 0.96), iy.clamp(0.08, 0.92));
      return;
    }
    _personReleaseWalkKeys();
    // The verb not reached in seven seconds: tried, the next one.
    if (t - p.aimSince > (off ? 12 : 7)) {
      p.tried[target] = (p.tried[target] ?? 0) + 1;
      p.tried['$target#${pick.$1}'] = (p.tried['$target#${pick.$1}'] ?? 0) + 1;
      p
        ..target = null
        ..verb = null;
      marks.add('${t.toStringAsFixed(2)} person: gave up the verb ${pick.$1}');
      return;
    }
    _personAimAt(ix, iy);
  }

  /// --prefer's next entry as (agent, verb) while its scene (`@scene`)
  /// is open; a peek's entry is `peek`.
  (String, String?)? _personPrefer() {
    if (prefer.isEmpty) return null;
    var (agent, verb) = prefer.first;
    final at = agent.indexOf('@');
    if (at >= 0) {
      final scene = agent.substring(at + 1);
      final open = lua('return tostring(SceneIsActive("$scene.scene"))');
      if (open.isEmpty || open.first != 'true') return null;
      agent = agent.substring(0, at);
    }
    return (agent, verb);
  }

  /// The game's reticle position (the cursor without one).
  (double, double) _reticlePos() {
    final r = lua(
      'local p = ReticleController_GetScreenPos() '
      'return string.format("%.5f,%.5f", p.x, p.y)',
    );
    final v = r.isEmpty ? null : '${r.first}'.split(',');
    if (v == null || v.length != 2) {
      return (s.controls.cursor.x, s.controls.cursor.y);
    }
    return (double.parse(v[0]), double.parse(v[1]));
  }

  void _personStartWalk() {
    final p = person;
    final r = lua(_personTriggersLua);
    final list = r.isEmpty ? '' : '${r.first}';
    // A dialog trigger before an agent (an agent counts double), the
    // --prefer'd agent first of all; each at most twice.
    final want = _personPrefer()?.$1;
    final boxes = _personBoxes();
    String? best;
    var bestN = 1 << 30;
    for (final e in list.split(';')) {
      final i = e.indexOf('=');
      if (i < 0) continue;
      final n = e.substring(0, i);
      final agent = n.startsWith('@');
      if (agent && _avoided(n.substring(1))) continue;
      if (p.offBox[n] == boxes) continue;
      final k = (p.walked[n] ?? 0) * 2 + (agent ? 1 : 0);
      if (agent && n.substring(1) == want && (p.walked[n] ?? 0) < 2) {
        best = e;
        bestN = 0;
        break;
      }
      if (k < bestN) {
        bestN = k;
        best = e;
      }
    }
    if (best == null || bestN >= 4) return;
    bestN = p.walked[best.substring(0, best.indexOf('='))] ?? 0;
    p
      ..walkTo = best
      ..walkSince = t
      ..walkMoved = t
      ..walkBest = double.infinity
      ..walkHeld = null
      ..walkScene = s.scenes.bottomScene?.name;
    final name = best.substring(0, best.indexOf('='));
    p.walked[name] = bestN + 1;
    marks.add('${t.toStringAsFixed(2)} person: walk to $name');
  }

  /// One frame of the walk into the trigger: [_personSteer] onto its box
  /// centre (a thin trigger fires only when crossed). The walk ends there,
  /// when the goal is off the walk boxes Jesse is on (Ep104's maze
  /// entrance from the maze top), after 8 s in which the path left did not
  /// fall by half a metre, after 240 s, or when Jesse can't be steered.
  void _personWalk() {
    final p = person;
    final e = p.walkTo!;
    final xyz = e.substring(e.indexOf('=') + 1).split(',');
    p
      ..pathLeft = double.infinity
      ..pathGap = 0
      ..pathDrop = 0;
    final ok = _personSteer(
      'Vector(${xyz[0]}, ${xyz[1]}, ${xyz[2]})',
      reach: e.startsWith('@') ? 1.5 : 0.15,
    );
    if (p.pathLeft < p.walkBest - 0.5) {
      p
        ..walkBest = p.pathLeft
        ..walkMoved = t;
    }
    // An agent stands a little off the boxes, on a table or by a wall. Its
    // height counts as well, and a trigger's box centre may be above the
    // boxes. Ep104's maze top has agents on the floor 11 m below.
    final away = e.startsWith('@')
        ? p.pathGap > 4 || p.pathDrop > 4
        : p.pathGap > 3;
    if (away) {
      // Not walked: the target counts again once Jesse is on other boxes
      // (Ep104's jump-down from the maze floor, then the maze top).
      final name = e.substring(0, e.indexOf('='));
      p.offBox[name] = _personBoxes() ?? '';
      p.walked[name] = (p.walked[name] ?? 1) - 1;
      marks.add('${t.toStringAsFixed(2)} person: $name is off the walk boxes');
    }
    if (!ok || away || t - p.walkMoved > 8 || t - p.walkSince > 240) {
      _personStopWalk();
      p.lastAct = t;
    }
  }

  /// A fight's plates: Jesse walked onto the plate trigger taken least often
  /// (the nearest of those), held there 6 s (while its triggers are off, up to
  /// 10 s), then the next; false when none is enabled, for the fight's own
  /// approach. The plates are the --stand triggers, or without it the ones
  /// the scene script answers.
  bool _personStand() {
    final prefix = stand;
    final p = person;
    // Without --stand, the enabled triggers for Jesse whose Entered callback
    // is the scene script's own (Ep204's Romeo challenge creates its plates'
    // triggers with UnderneathRomeoChallenge_PressurePlatePressed2).
    final mine = prefix != null
        ? 'string.sub(n, 1, ${prefix.length}) == "$prefix"'
        : '(function() local cb = a.mProps["Trigger Entered Callback"] '
              'local tn = a.mProps["Trigger Target Name"] '
              'return type(cb) == "string" and scr ~= "" '
              'and string.sub(cb, 1, #scr + 1) == scr .. "_" '
              'and (tn == nil or tn == "" or tn == "default" or tn == AgentGetName(j)) end)()';
    final r = lua(
      'local j = Game_GetPlayer() if not j then return "" end '
      'local scr = tostring(AgentGetProperty("logic_script", "Script - Current") or "") '
      'local jp = AgentGetWorldPos(j) local out = {} '
      'for _, a in ipairs(SceneGetAgents(Game_GetScene())) do '
      'local n = AgentGetName(a) '
      'if $mine '
      'and AgentGetProperty(a, "Trigger Enabled") then '
      'local w = AgentGetWorldPos(a) '
      'table.insert(out, string.format("%s=%.3f,%.3f,%.3f,%.3f", n, w.x, w.y, '
      'w.z, VectorDistance(jp, w))) end end '
      'return table.concat(out, ";")',
    );
    final list = r.isEmpty ? '' : '${r.first}';
    final on = <String, List<String>>{
      for (final e in list.split(';'))
        if (e.contains('='))
          e.substring(0, e.indexOf('=')): e
              .substring(e.indexOf('=') + 1)
              .split(','),
    };
    // Stepped on, a plate's triggers go off while its waterfall falls:
    // Jesse stays on it (for the golem to walk into the water) until they
    // come back or 10 s have passed.
    if (p.standOn != null && !on.containsKey(p.standOn)) {
      _personReleaseWalkKeys();
      final since = p.standSince ??= t;
      if (t - since <= 10) return true;
      p.standOn = null;
    }
    if (on.isEmpty) {
      p
        ..standOn = null
        ..standSince = null;
      return false;
    }
    if (p.standOn == null) {
      String? best;
      for (final MapEntry(:key, :value) in on.entries) {
        final b = best;
        final k = p.stood[key] ?? 0, kb = b == null ? 0 : p.stood[b] ?? 0;
        if (b == null ||
            k < kb ||
            k == kb && double.parse(value[3]) < double.parse(on[b]![3])) {
          best = key;
        }
      }
      p
        ..standOn = best
        ..standSince = null;
      p.stood[best!] = (p.stood[best] ?? 0) + 1;
      marks.add('${t.toStringAsFixed(2)} person: stand on $best');
    }
    final xyz = on[p.standOn]!;
    final away = _personSteer(
      'Vector(${xyz[0]}, ${xyz[1]}, ${xyz[2]})',
      reach: 0.25,
    );
    if (!away) {
      _personReleaseWalkKeys();
      final since = p.standSince ??= t;
      if (t - since > 6) p.standOn = null;
    }
    return true;
  }

  /// --person in a fight (with --combat): out of a sword's reach of the
  /// active target, Jesse walked toward it by [_personSteer] (S2's
  /// ranged strays keep their distance).
  void _personApproach() {
    final ok = _personSteer(
      '(function() local j = Game_GetPlayer() '
      'if not j or Game_ModeIsOnStack(eModeQTE) '
      'or not AgentHasProperty(j, "Combat Character - Active Target") then return nil end '
      'local n = AgentGetProperty(j, "Combat Character - Active Target") '
      'local a = n and n ~= "" and AgentFind(n) '
      'return a and AgentGetWorldPos(a) end)()',
      reach: 2.2,
    );
    if (!ok) _personReleaseWalkKeys();
  }

  void _personPress(int vk, double hold) {
    final p = person;
    s.controls.keysDown.add(vk);
    s.post(InputEvent(vk, 0));
    p.held.add((t + hold, vk, vk));
    p.lastAct = t;
  }

  /// The left button down at the cursor (or [at], where the pointer was
  /// just moved), up 0.1 s later (VK_LBUTTON held).
  void _personClick({({double x, double y})? at}) {
    final p = person;
    final c = at ?? s.controls.cursor;
    s.controls.keysDown.add(1);
    s.post(InputEvent(0x1080, 0, x: c.x, y: c.y, agent: s.pick(c.x, c.y)));
    p.held.add((t + 0.1, 1, 0x1080));
    p.lastAct = t;
  }

  /// One frame of mouse travel toward [agent] ([_personAimAt] its screen
  /// position).
  void _personAim(String agent) {
    final at = agentScreenPos(s, agent);
    if (at != null) _personAimAt(at.$1, at.$2);
  }

  /// One frame of mouse travel toward putting the game's reticle on
  /// (x, y): the host cursor moved by at most [_aimStep], with the move
  /// event the window posts.
  void _personAimAt(double x, double y) {
    final (ax, ay) = _reticlePos();
    final c = s.controls.cursor;
    final dx = (x - ax).clamp(-_aimStep, _aimStep);
    final dy = (y - ay).clamp(-_aimStep, _aimStep);
    if (dx.abs() < 1e-4 && dy.abs() < 1e-4) return;
    final nx = c.x + dx, ny = c.y + dy;
    s.controls.hostCursor = (x: nx, y: ny);
    s.post(InputEvent(0x310, 0, x: nx, y: ny));
  }
}
