part of 'probe_run.dart';

extension _ProbeFreeWalk on ProbeRun {
  void _craft() {
    final freewalk = this.freewalk;
    // Crafting: lay the open recipe out (once per stall); --person crafts
    // by the mouse instead (_personCraft), which a direct layout under it
    // would race.
    if (freewalk != null &&
        !personOn &&
        !replaying &&
        t - progress > freewalk &&
        t - lastCraft > 30) {
      final r = lua(craftLua);
      final res = r.isEmpty ? '' : r.first.toString();
      if (res.isNotEmpty) {
        lastCraft = t;
        lastPick = t;
        marks.add('${t.toStringAsFixed(1)} craft $res');
      }
    }
  }

  bool _freeWalk() {
    final freewalk = this.freewalk;
    if (freewalk == null || replaying) return false;
    // A timed peek (Ep202's hiding stations: 30 s to look round and run) is
    // played at a person's pace, a step every 4 s (a view's way out shows
    // up to 3 s into its turn), and not waited out. A station under a timed
    // beat (Ep203's mushroom pit gives 5 s to grab one) is played after 2 s.
    final timedPeek =
        t - progress > 4 && t - lastPick > 4 && _inPeek() && exchangePlaying();
    final timedStation =
        !timedPeek &&
        t - progress > 2 &&
        t - lastPick > 2 &&
        _timedBeat() &&
        _inStation();
    final gap = timedPeek ? 4.0 : (timedStation ? 2.0 : freewalk);
    if (t - progress > gap &&
        t - lastPick > gap &&
        (timedPeek || timedStation || !exchangePlaying()) &&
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
        // S2's DialogChoices.lua maps the shown buttons, not the choices,
        // to indices (mMappedChoices): a two-choice list shows
        // ui_dialog_mouse2 and 3, so take the shown buttons' indices.
        final shown = lua(
          'local t = {} for i = 1, 4 do local b = AgentFind("ui_dialog_mouse" .. i) '
          'if b and not AgentIsHidden(b) then t[#t + 1] = tostring(i) end end '
          'return table.concat(t, ",")',
        );
        final buttons = [
          for (final b in (shown.isEmpty ? '' : '${shown.first}').split(','))
            ?int.tryParse(b),
        ];
        final indices = buttons.length == lastChoices.length
            ? buttons
            : [for (var i = 1; i <= lastChoices.length; i++) i];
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
        lua('Dialog_ActivateChoice(${indices[k]})');
        return true;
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
        // that are shown (a hidden one has no dot; Ep204's portal, used
        // hidden, fired its power-on early and died off for the station)
        // with their reticle verbs; the least-tried (agent, verb) is
        // used as the reticle does (ReticleVerbs_SetActiveVerb, then
        // Navigate_PathToAndUseAgent: Jesse walks there and uses it).
        // Dialog triggers are walked into only by a Jesse on his own feet.
        // One held by a chase's bounds agent meets them only in its lane
        // (Ep201's spider run re-enables the first run's pit triggers, and
        // a path to one from there put Jesse 135 m ahead of the bounds onto
        // the walk boxes, out of the fight).
        final r = lua(r'''
          if not Game_IsPlayMode() then return "" end
          local out = {}
          local pl = Game_GetPlayer()
          local held = pl ~= nil and AgentGetParent(pl) ~= nil
          for _, a in ipairs(SceneGetAgents(Game_GetScene())) do
            if a.mProps["Game Selectable"] and not AgentIsHidden(a)
                and Game_GetUseNodeName(a) then
              ReticleVerbs_BuildVerbData(a)
              local texts = {}
              for _, v in ipairs(ReticleVerbs_GetAvailableVerbs()) do
                table.insert(texts, (string.gsub(tostring(v.Text), "[|,=]", " ")))
              end
              if table.getn(texts) > 0 then
                table.insert(out, AgentGetName(a) .. "=" .. table.concat(texts, "|"))
              end
            elseif not held and a.mProps["Trigger Enabled"]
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
          -- The view's own dialog (Peek_OnSelect's RunSelectedDialog): the
          -- way out of a peek with no usable agent in it (S2's hub).
          local sel = AgentGetProperty("logic_peek", "Peek - Selected Dialog")
          if sel and sel ~= "" then table.insert(out, "Select") end
          if Peek_IsPeeking() then table.insert(out, "Away") end
          return table.concat(out, ",")
        ''');
        // Not in the peek's first second: a key in the frame the peek opens
        // is lost (Ep202's hiding station opened its peek and took the first
        // Left in the same frame).
        if (pk.isEmpty || '${pk.first}'.isEmpty) {
          peekSince = null;
        } else {
          peekSince ??= t;
        }
        final peekReady = t - (peekSince ?? t) >= 1;
        final dirs = [
          for (final d in (pk.isEmpty ? '' : pk.first.toString()).split(','))
            if (d.isNotEmpty) d,
        ];
        final away = dirs.remove('Away');
        // In a timed peek a side view with nothing in it is left by the
        // opposite key, back to the middle, and the views not yet seen in
        // this peek go next.
        final timed = exchangePlaying();
        if (!_inPeek()) peekViewed.clear();
        final back = away && timed ? _opposite[peekLast] : null;
        var fresh = [
          for (final d in dirs)
            if (!timed || !peekViewed.contains(d)) d,
        ];
        if (fresh.isEmpty) {
          peekViewed.clear();
          fresh = dirs;
        }
        final peeks = [
          if (peekReady && back != null)
            'peek#$back'
          else if (peekReady)
            for (final d in fresh) 'peek#$d',
        ];
        cands.addAll(peeks);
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
          if (_avoided(c.substring(0, i))) continue;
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
        // In a timed peek an agent its view shows goes before the next view
        // (Ep202's hiding station: the left view shows the way out).
        if (peeks.isNotEmpty &&
            cands.length > peeks.length &&
            exchangePlaying()) {
          cands
            ..removeRange(0, peeks.length)
            ..addAll(peeks);
        }
        String? pick;
        // --prefer: the next "agent:Verb" in the queue when it is on offer
        // (a peek's "peek:Right" names its direction; "agent@scene" only
        // while that scene is open).
        // While the queue holds entries, the agents it names (in a scene
        // that is open), used or still to come, are used only through it.
        // A puzzle's pieces wait for their turn and stay as laid (Ep201's
        // sea temple door, whose five slots each take a block the free walk
        // would otherwise lay in any order and take back).
        final queued = <String>{};
        bool open(String scene) =>
            _isTrue(lua('return tostring(SceneIsActive("$scene.scene"))'));
        for (final (a, _)
            in prefer.isEmpty
                ? const <(String, String?)>[]
                : [...preferUsed, ...prefer]) {
          final at = a.indexOf('@');
          final name = at < 0 ? a : a.substring(0, at);
          if (name != 'peek' && (at < 0 || open(a.substring(at + 1)))) {
            queued.add(name);
          }
        }
        if (prefer.isNotEmpty) {
          var (agent, verb) = prefer.first;
          final at = agent.indexOf('@');
          var here = true;
          if (at >= 0) {
            here = open(agent.substring(at + 1));
            agent = agent.substring(0, at);
          }
          for (final c in here ? cands : const <String>[]) {
            if (c.startsWith('$agent#') &&
                (verb == null ||
                    verbs[c]?.toLowerCase() == verb.toLowerCase() ||
                    (verbs[c] == null && c == '$agent#$verb'))) {
              pick = c;
              bestN = tried[c] ?? 0;
              preferUsed.add(prefer.removeAt(0));
              break;
            }
          }
        }
        for (final c in pick != null ? const <String>[] : cands) {
          if (queued.contains(c.substring(0, c.lastIndexOf('#')))) continue;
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
          } else if (name == 'peek' && k == 'Select') {
            lua('ThreadStart(function() Peek_OnSelect({}) end)');
          } else if (name == 'peek') {
            if (k != back) peekViewed.add(k);
            peekLast = k;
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
            // To the trigger's use position, or to its middle when that
            // position may fall outside it. A thin trigger across a way is
            // walked through, and its use position half a metre in front
            // stops Jesse short (Ep201's trigger_dialog_llama, 0.4 m deep,
            // whose use position kept Jesse 0.3 m from it for 90 s).
            lua('''
              local a = AgentFind("$name")
              local p = Game_GetPlayer()
              ThreadStart(function()
                local u = PathAgentGetUsePosition(p, a)
                local c = AgentGetWorldPos(a)
                local mn = AgentGetProperty(a, "Extents Min")
                local mx = AgentGetProperty(a, "Extents Max")
                local half = mn and mx and math.min(mx.x - mn.x, mx.z - mn.z) / 2
                local dx, dz = u.x - c.x, u.z - c.z
                if half and dx * dx + dz * dz > half * half then
                  AgentPathToPosition(p, c)
                else
                  AgentPathToAgent(p, a)
                end
              end)
            ''');
          } else {
            lua('''
            local a = AgentFind("$name")
            ReticleVerbs_BuildVerbData(a)
            local v = ReticleVerbs_GetAvailableVerbs()[$k]
            -- As Reticle.lua's verb use does: the verb's choice
            -- pre-selected and its target node used (without them a verb
            -- runs the agent's use node, whose reticle choices can all be
            -- hidden: Ep202's item frames' Look At waits for ever, in the
            -- exe as well).
            if v then
              ReticleVerbs_SetActiveVerb(v)
              if v["Choices Node ID"] then
                Dialog_PreSelectChoice(v["Choices Node ID"], v["Target Node"])
              end
              ThreadStart(function()
                Navigate_PathToAndUseAgent(a, v["Target Node"])
              end)
            end
          ''');
          }
        }
      }
    }
    return false;
  }

  /// A peek is open (its input map is up).
  bool _inPeek() => s.input.active.contains('peek.imap');

  /// A timed beat's exchange runs: an ambient, background or timer node's
  /// chore (the name the dialogs give them).
  bool _timedBeat() {
    for (final (id, _) in [...s.dlg.instances]) {
      final n = s.dlg.currentNode(id);
      if (n is! ExchangeNode) continue;
      final f = '${n.chore.file}';
      if (f.contains('_amb_') || f.contains('_bg_') || f.contains('_timer_')) {
        return true;
      }
    }
    return false;
  }

  bool _inStation() {
    final r = lua(
      'return tostring(rawget(_G, "eModeStation") ~= nil '
      'and Game_GetMode() == eModeStation)',
    );
    return r.isNotEmpty && r.first == 'true';
  }

  /// --avoid: [agent] is not to be used (yet).
  bool _avoided(String agent) {
    final items = avoid[agent];
    if (items == null) return false;
    if (items.isEmpty) return true;
    final r = lua(
      'local n = 0 for _, k in ipairs({${items.map((k) => '"$k"').join(', ')}}) do '
      'local it = Inventory_GetItemFromName(k) n = n + (it and it.propValue or 0) end '
      'return tostring(n)',
    );
    return (double.tryParse(r.isEmpty ? '' : '${r.first}') ?? 0) <= 0;
  }
}
