part of 'probe_run.dart';

/// The watchdog's state (--watchdog): where a player would be left waiting
/// or would see the camera lost, written to `stalls.txt`.
class _Watchdog {
  /// Seconds with nothing happening, outside a free walk or a station,
  /// before a stall is reported.
  static const quiet = 6.0;

  /// A shown camera this close to the world origin is reported.
  static const originRadius = 1.0;

  final findings = <String>[];
  var seen = 0, errorsSeen = 0;
  var activity = 0.0;
  double? stallSince;
  var lastLook = -1e9, camFrames = 0;
  var promptShown = false;

  /// The running dialog chores' times at the last look.
  var clocks = '';
  final errors = <String, int>{};

  /// The live dialog instances and their dialogs at the last frame; when
  /// the last one ended with nothing after it, and which it was.
  var dialogs = <int, String>{};
  double? endedAt;
  String? ended;
}

extension _ProbeWatch on ProbeRun {
  void _note(String what) {
    final line = '${t.toStringAsFixed(2)} $what';
    watchdog.findings.add(line);
    marks.add(line);
  }

  /// After each frame: activity from the event log, then the checks.
  void _watchdogStep() {
    final w = watchdog;
    final lines = s.runtime.log.lines;
    for (var i = w.seen; i < lines.length; i++) {
      switch (lines[i]['type']) {
        case 'scene_open' when '${lines[i]['scene']}'.startsWith('adv_'):
          // A checkpoint reload opens the same scene again: not a new one.
          final name = '${lines[i]['scene']}';
          if (name != human.lastOpen) human.opens++;
          human.lastOpen = name;
          w.activity = t;
        case 'chore_start' ||
            'chore_end' ||
            'line_start' ||
            'line_end' ||
            'choices' ||
            'choice' ||
            'scene_open' ||
            'scene_close':
          w.activity = t;
      }
    }
    w.seen = lines.length;
    if (!watchdogOn) return;
    _scriptErrors();
    _cameraCheck();
    // The Lua reads go into the route (ProbeRun.lua), so they are made four
    // times a second, not every frame.
    if (t - w.lastLook < 0.25) return;
    w.lastLook = t;
    // A player acting (a free walk, a station, a prompt to answer, the
    // pause menu) is not a stall.
    final drawn = pilot.promptDrawn;
    if (drawn != w.promptShown) {
      w.promptShown = drawn;
      marks.add('${t.toStringAsFixed(2)} prompt ${drawn ? 'drawn' : 'gone'}');
    }
    final waiting = pause.step > 0 || playerMoving() || choicesUp || drawn;
    if (waiting) w.activity = t;
    if (t - w.activity > _Watchdog.quiet && _creditsPlaying()) w.activity = t;
    // A dialog's chore running on (a long shot with no line in it) is the
    // game going on; one standing still is not.
    final clock = lua(_dialogClocks);
    final c = clock.isEmpty ? '' : '${clock.first}';
    if (c.isNotEmpty && c != w.clocks) w.activity = t;
    w.clocks = c;
    if (t - w.activity > _Watchdog.quiet) {
      if (w.stallSince == null) {
        w.stallSince = w.activity;
        _note('STALL since ${w.activity.toStringAsFixed(2)}: ${_stateLine()}');
      }
    } else if (w.stallSince case final since?) {
      _note('stall over after ${(t - since).toStringAsFixed(1)} s');
      w.stallSince = null;
    }
    _dialogEnds();
  }

  /// The game mode, the dialogs' nodes and the shown camera.
  String _stateLine() {
    final r = lua(
      'local m = Game_GetMode() local name = tostring(m) '
      'for k, v in pairs(_G) do if v == m and string.sub(k, 1, 5) == "eMode" '
      'then name = k end end '
      'return name .. " script " .. '
      'tostring(Game_GetCurrentScript and Game_GetCurrentScript())',
    );
    final dl = [
      for (final (id, _) in [...s.dlg.instances])
        '${s.dlg.currentDialog(id)?.dlog}:${s.dlg.currentNode(id)?.header.name}'
            '(${s.dlg.currentNode(id)?.runtimeType})',
    ];
    final cam = s.scenes.bottomScene?.camera;
    final p = cam?.world.$1;
    return 'mode ${r.isEmpty ? '?' : r.first}; dialogs $dl; '
        'scene ${s.scenes.bottomScene?.name}; camera ${cam?.name} at '
        '${p == null ? '-' : '(${p.x.toStringAsFixed(2)}, '
                  '${p.y.toStringAsFixed(2)}, ${p.z.toStringAsFixed(2)})'}';
  }

  /// Script errors as the log gives them, the first of each and a count.
  void _scriptErrors() {
    final w = watchdog;
    for (var i = w.errorsSeen; i < log.length; i++) {
      final l = log[i];
      if (!l.startsWith('ScriptError') || l.contains('Facebook')) continue;
      final n = w.errors[l] = (w.errors[l] ?? 0) + 1;
      if (n == 1) _note('ERROR $l');
    }
    w.errorsSeen = log.length;
  }

  /// The shown scene's camera within a metre of the origin in a drawn
  /// frame (RenderDelay's held frames show nothing, nor do frames under
  /// an opaque ui_overlay): reported at its first frame, and how many
  /// drawn frames it lasted. A camera no chore covers glides to the origin
  /// under its idle drift in the exe too, behind a fade's black (Ep201's
  /// cs_getSword_10 after _9's fade out [ORACLE2 ep201 Rival Town Treasure
  /// Room - Sneak, cam_cutsceneChore per frame]).
  void _cameraCheck() {
    final w = watchdog;
    if (!s.render.drawn) return;
    final sc = s.scenes.bottomScene;
    final cam = sc?.camera;
    final near =
        sc != null &&
        cam != null &&
        sc.name.startsWith('adv_') &&
        cam.world.$1.length < _Watchdog.originRadius &&
        !_isTrue(lua(_overlayOpaque));
    if (near) {
      if (w.camFrames++ == 0) {
        _note('CAMERA near the origin: ${_stateLine()}');
      }
    } else if (w.camFrames > 0) {
      _note('camera away from the origin after ${w.camFrames} drawn frames');
      w.camFrames = 0;
    }
  }

  /// A dialog that ended with nothing after it: no other dialog, free walk,
  /// station or scene change within two seconds.
  void _dialogEnds() {
    final w = watchdog;
    final now = <int, String>{
      for (final (id, _) in [...s.dlg.instances])
        id: '${s.dlg.currentDialog(id)?.dlog}',
    };
    for (final e in w.dialogs.entries) {
      if (!now.containsKey(e.key) && now.isEmpty) {
        w.endedAt = t;
        w.ended = e.value;
      }
    }
    w.dialogs = now;
    if (w.endedAt case final at?) {
      // A death's checkpoint reload ends the dialog it struck in (its
      // screen is a dialog box).
      if (now.isNotEmpty ||
          playerMoving() ||
          w.activity > at ||
          t - lastDeathPress < 5 ||
          _isTrue(lua('return tostring(Game_GetMode() == eModeDialogBox)'))) {
        w.endedAt = null;
      } else if (t - at > 2) {
        _note('DIALOG ${w.ended} ended with nothing after it: ${_stateLine()}');
        w.endedAt = null;
      }
    }
  }

  void _writeWatchdog() {
    final w = watchdog;
    File('$out/stalls.txt').writeAsStringSync(
      [
        ...w.findings,
        '',
        for (final e in w.errors.entries) '${e.value} x ${e.key}',
      ].join('\n'),
    );
  }
}

/// The times of the current, ambient and background dialogs' playing
/// chores, joined (the watchdog compares them between looks).
const _dialogClocks = r'''
  local out = {}
  local look = function(id)
    local c = id and DlgGetCurPlaybackController(id)
    if c and ControllerIsPlaying(c) then
      table.insert(out, string.format("%.3f", ControllerGetTime(c)))
    end
  end
  look(Dialog_GetCurrentID())
  look(Dialog_GetAmbient())
  for _, id in ipairs(Dialog_GetBackground() or {}) do look(id) end
  return table.concat(out, ",")
''';

/// ui_overlay shown with an opaque colour (a fade's black over the frame).
const _overlayOpaque =
    'local c = AgentFind("ui_overlay") '
    'and AgentGetProperty("ui_overlay", "Text Background Color") '
    'return tostring(c ~= nil and c.a >= 0.99 '
    'and AgentGetProperty("ui_overlay", "Runtime: Visible") == true)';
