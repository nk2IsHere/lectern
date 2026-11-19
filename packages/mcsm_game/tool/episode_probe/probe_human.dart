part of 'probe_run.dart';

/// The pause menu's round trip (--pause): Escape opens it (UI.lua's
/// UI_OnButtonMenu → Menu_Open), Escape again closes it (Menu_Pause.lua's
/// OnEscape override → Menu_Pause_Close), once in every game scene and
/// once in each kind of moment.
class _Pause {
  /// 0: none under way; 1: opened, waiting to look; 2: closed, waiting.
  var step = 0;
  var at = -1e9, lastEnd = -1e9;
  var kind = '';
  final scenes = <String>{}, kinds = <String>{};
  String? scene;
  var sceneAt = 0.0;
}

/// --human's choice clicks and --saves' store copies.
class _Human {
  double? choicesAt;
  var round = 0;
  var clicks = 0;
  var lastClick = -1e9;
  var lastSave = 0;
  var snaps = 0, lastSaveLook = -1e9;
  var opens = 0;
}

const _escape = 27;

extension _ProbeHuman on ProbeRun {
  bool _isTrue(List<Object?> r) => r.isNotEmpty && r.first == 'true';

  void _tap(int code) {
    s.post(InputEvent(code, 0));
    releaseAt.add((t + 0.1, InputEvent(code, 1)));
  }

  /// The moment's kind for the pause menu: a struggle or QTE with its
  /// prompt drawn, a choice on screen, a free walk, a cutscene.
  String _moment() {
    if (pilot.promptDrawn) return 'prompt';
    if (choicesUp) return 'choice';
    if (playMode()) return 'freewalk';
    if (exchangePlaying()) return 'cutscene';
    return '';
  }

  void _pauseStep() {
    final p = pause;
    final sc = s.scenes.bottomScene?.name;
    if (sc != p.scene) {
      p.scene = sc;
      p.sceneAt = t;
    }
    switch (p.step) {
      case 0:
        // Not in a scene's first seconds (its load and fade).
        if (t - p.lastEnd < 3 || t - p.sceneAt < 3 || t - lastPauseLook < 0.5) {
          return;
        }
        lastPauseLook = t;
        final m = _moment();
        final kind = m.isNotEmpty && !p.kinds.contains(m)
            ? m
            : sc != null &&
                  sc.startsWith('adv_') &&
                  !p.scenes.contains(sc) &&
                  t - p.sceneAt > 8
            ? 'scene'
            : '';
        if (kind.isEmpty) return;
        p.kind = kind == 'scene' ? (m.isEmpty ? 'other' : m) : kind;
        p.kinds.add(p.kind);
        if (sc != null) p.scenes.add(sc);
        marks.add('${t.toStringAsFixed(2)} pause: Escape (${p.kind}, $sc)');
        _tap(_escape);
        p.step = 1;
        p.at = t;
      case 1:
        if (t - p.at < 1.5) return;
        final open = lua(
          'return tostring(Game_ModeIsOnStack(eModeMenu) and '
          'SceneIsActive("ui_menuPause.scene"))',
        );
        if (!_isTrue(open)) {
          final mode = lua('return tostring(Game_GetMode())');
          _note(
            'PAUSE did not open (${p.kind}, mode ${mode.firstOrNull}): '
            '${_stateLine()}',
          );
          p.step = 0;
          p.lastEnd = t;
          return;
        }
        _tap(_escape);
        p.step = 2;
        p.at = t;
      case 2:
        if (t - p.at < 1.5) return;
        final open = lua(
          'return tostring(Game_ModeIsOnStack(eModeMenu) or '
          'SceneIsActive("ui_menuPause.scene"))',
        );
        if (_isTrue(open)) {
          _note('PAUSE did not close (${p.kind}): ${_stateLine()}');
          lua('ThreadStart(Menu_Pause_Close)');
        } else {
          marks.add('${t.toStringAsFixed(2)} pause: closed');
        }
        p.step = 0;
        p.lastEnd = t;
    }
  }

  /// --human: a choice on screen (timed or not) is clicked as a mouse
  /// player clicks it, its least-tried option 1.5 s after it shows.
  void _humanChoice() {
    final h = human;
    // The options with a text are the shown ones (one without, such as a
    // timer's silent default, has no button), in the buttons' order.
    final options = [for (final o in roundOptions) o.$2];
    if (!choicesUp || options.isEmpty || h.round != choiceRound) {
      h.round = choiceRound;
      h.choicesAt = null;
      h.clicks = 0;
      if (!choicesUp || options.isEmpty) return;
    }
    final since = h.choicesAt ??= t;
    if (t - since < 1.5 || t - h.lastClick < 1.0) return;
    if (!_isTrue(lua('return tostring(Game_GetMode() == eModeDialog)'))) {
      return;
    }
    final shown = lua(
      'local t = {} for i = 1, 4 do local b = AgentFind("ui_dialog_mouse" .. i) '
      'if b and not AgentIsHidden(b) then t[#t + 1] = tostring(i) end end '
      'return table.concat(t, ",")',
    );
    final buttons = [
      for (final b in (shown.isEmpty ? '' : '${shown.first}').split(','))
        ?int.tryParse(b),
    ];
    var k = 0, n = 1 << 30;
    for (var i = 0; i < options.length; i++) {
      final c = tried['choice:${options[i]}'] ?? 0;
      if (c < n) {
        n = c;
        k = i;
      }
    }
    if (buttons.length != options.length) {
      // The buttons are not (yet) up as the round lists them.
      if (t - since > 5) {
        _note(
          'CHOICE shows buttons $buttons for options $options: '
          '${_stateLine()}',
        );
        h.choicesAt = t + 1e9;
      }
      return;
    }
    final index = buttons[k];
    if (h.clicks >= 3) {
      _note(
        'CHOICE click took nothing after 3 clicks: '
        '${options[k]} (buttons $buttons): ${_stateLine()}',
      );
      tried['choice:${options[k]}'] = n + 1;
      lua('Dialog_ActivateChoice($index)');
      h.lastClick = t;
      h.clicks = 0;
      return;
    }
    final p = agentScreenPos(s, 'ui_dialog_mouse$index');
    if (p == null) {
      h.clicks++;
      h.lastClick = t;
      return;
    }
    if (h.clicks == 0) tried['choice:${options[k]}'] = n + 1;
    h.clicks++;
    h.lastClick = t;
    marks.add('${t.toStringAsFixed(1)} choice click ${k + 1} ${options[k]}');
    s.controls.hostCursor = (x: p.$1, y: p.$2);
    final at = s.pick(p.$1, p.$2);
    s.post(InputEvent(0x1080, 0, x: p.$1, y: p.$2, agent: at));
    releaseAt.add((
      t + 0.15,
      InputEvent(0x1080, 1, x: p.$1, y: p.$2, agent: at),
    ));
  }

  /// `--saves=<dir>`: the store the game saves into is `<dir>/live`; each
  /// time the game writes a new save, the store as it then stands is
  /// copied to `<dir>/<nn>-<time>-<scene>` (a start for --continue).
  void _saveCopies() {
    final dir = savesDir;
    final h = human;
    if (dir == null || t - h.lastSaveLook < 0.5) return;
    h.lastSaveLook = t;
    // A save rewrites its bundle (the slot's autosave bundle is written
    // again at each checkpoint), so a newer bundle file is a new save.
    final bundles = Directory('$dir/live/bundles');
    var newest = 0;
    if (bundles.existsSync()) {
      for (final f in bundles.listSync().whereType<File>()) {
        final m = f.lastModifiedSync().microsecondsSinceEpoch;
        if (m > newest) newest = m;
      }
    }
    final fresh = newest > h.lastSave;
    h.lastSave = newest;
    if (!fresh) return;
    final scene = (s.scenes.bottomScene?.name ?? 'none').replaceAll(
      '.scene',
      '',
    );
    final name =
        '${(h.snaps++).toString().padLeft(2, '0')}-${t.toStringAsFixed(0)}-$scene';
    _copyDir(Directory('$dir/live'), Directory('$dir/$name'));
    marks.add('${t.toStringAsFixed(1)} save copied: $name');
  }
}

void _copyDir(Directory from, Directory to) {
  to.createSync(recursive: true);
  if (!from.existsSync()) return;
  for (final e in from.listSync()) {
    final name = e.uri.pathSegments.where((x) => x.isNotEmpty).last;
    if (e is Directory) {
      _copyDir(e, Directory('${to.path}/$name'));
    } else if (e is File) {
      e.copySync('${to.path}/$name');
    }
  }
}
