part of 'probe_run.dart';

extension _ProbeLog on ProbeRun {
  void _watchAndLog() {
    final watch = this.watch;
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
        choiceRound++;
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
        // A round that killed Jesse, or one that ran out to its default and
        // came up again in the scene (Ep204's Binta: "I'm ready" before her
        // timer), is answered after a second.
        pickRoundAt =
            freewalk != null &&
                (deadly.contains(roundKey) ||
                    takenSinceOpen.contains((roundKey, 'default')))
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
  }

  void _retryChoice() {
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
        // S2's DialogChoices.lua maps the shown buttons, not the choices, to
        // indices (as the free walk's own choice takes them): Ep204's Binta
        // shows "I'm ready" and "Not yet" on ui_dialog_mouse2 and 3.
        final shown = lua(
          'local t = {} for i = 1, 4 do local b = AgentFind("ui_dialog_mouse" .. i) '
          'if b and not AgentIsHidden(b) then t[#t + 1] = tostring(i) end end '
          'return table.concat(t, ",")',
        );
        final buttons = [
          for (final b in (shown.isEmpty ? '' : '${shown.first}').split(','))
            ?int.tryParse(b),
        ];
        final k = roundOptions.indexOf(best);
        final index = buttons.length == roundOptions.length
            ? buttons[k]
            : best.$1 + 1;
        lua('Dialog_ActivateChoice($index)');
      }
    }
  }

  /// The closing credits roll: one chore of about four minutes (Ep102's
  /// ui_closingCredits) with nothing else started meanwhile. S2 has
  /// Credits_IsPlaying. S1's Credits.lua has none and shows ui_credits.
  bool _creditsPlaying() {
    final r = lua(
      'local f = rawget(_G, "Credits_IsPlaying") if f then return tostring(f()) end '
      'return tostring(SceneIsActive("ui_credits.scene") '
      'and not SceneIsHidden("ui_credits.scene"))',
    );
    return r.isNotEmpty && r.first == 'true';
  }

  /// The running main dialog's chore moved since the last look in a
  /// cutscene: a long shot with no line or new chore (Ep204's tower walk
  /// plays 76 s so).
  bool _mainChoreMoving() {
    final r = lua(
      'if Game_GetMode() ~= eModeCutscene then return "" end '
      'local id = Dialog_GetCurrentID() '
      'local c = id and DlgGetCurPlaybackController(id) '
      'if not c or not ControllerIsPlaying(c) then return "" end '
      'return string.format("%d:%.3f", id, ControllerGetTime(c))',
    );
    final v = r.isEmpty ? '' : '${r.first}';
    final moved = v.isNotEmpty && v != stallClock;
    stallClock = v;
    return moved;
  }

  bool _stall() {
    if (t - activity > 60 && (_creditsPlaying() || _mainChoreMoving())) {
      activity = t;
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
    return stalled && t - activity > 300;
  }
}
