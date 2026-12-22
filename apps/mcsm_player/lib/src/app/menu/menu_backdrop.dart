// The main menu's live backdrop: a hidden session of a season's first
// episode booted into that season's own main menu (Menu_Main.lua with its
// key art scene), drawn under the main menu's pages. Its audio is off
// except in S1's look, which plays it at the menu's volumes. It takes no
// input. The menu's own sounds and keys stay apart from it.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart' show readMemory;

import '../debug/debug_state.dart';
import '../launch/args.dart';
import '../realtime/frame_log.dart';
import '../realtime/realtime_mode.dart';
import '../run_trace.dart' show memoryNow;
import '../session/session.dart';
import 'game_catalog.dart';
import 'menu_volumes.dart';

/// The live backdrop of the main menu. [onChange] is called whenever its
/// session opens, draws its first picture or closes. A session with audio
/// plays at [volumes].
final class MenuBackdrop {
  MenuBackdrop({required this.log, required this.onChange, this.volumes});

  final void Function(String) log;
  final VoidCallback onChange;
  final MenuVolumes? volumes;
  SessionVolumes? _sessionVolumes;

  /// `MCSM_MENU_BACKDROP=on` opens the backdrop whatever the memory,
  /// `off` keeps the still key art. By default the backdrop opens unless
  /// the memory is critically short ([menuMemoryShort]).
  static final _mode = Platform.environment['MCSM_MENU_BACKDROP'] ?? 'auto';

  /// The backdrop's own debug state, apart from the game's.
  final _debug = DebugState();

  /// The memory the backdrop adds to the player, measured on the Mac
  /// in swap: its footprint 2.74–2.84 GB half a minute after
  /// the menu's start against 0.41–0.43 GB with the still key art, of it
  /// 0.75–0.80 GB of GPU textures and buffers at the menu's show.
  static const _needMb = 2560;

  Session? _session;
  PlayerArgs? _args;
  int? _season;
  bool _audio = false;
  int _generation = 0;
  bool _shown = false;
  bool _opening = false;
  final _clock = Stopwatch();

  /// The season of the open backdrop, null while none is open.
  int? get season => _season;

  /// The backdrop's session draws its pictures.
  bool get shown => _shown;

  /// A backdrop is opening, or open without its first picture yet. It is
  /// set from [open]'s call on, so a caller sees it at once.
  bool get waiting => _opening || (_session != null && !_shown);

  /// Opens the backdrop of [entry]'s season, an episode of it, as [host]
  /// runs, unless that season's backdrop is open or opening with the same
  /// [audio]. A backdrop of another season closes first. With [audio] the
  /// session plays its scene's music and sounds, as S1's menu does in the
  /// look of S1, rendered and not heard when the host is muted.
  Future<void> open(
    PlayerArgs host,
    CatalogEntry entry, {
    bool audio = false,
  }) async {
    if (_season == entry.season && _audio == audio) return;
    if (_mode == 'off') return;
    if ((_mode == 'on' ? null : menuMemoryShort(_needMb)) case final why?) {
      log('menu backdrop: the still key art stays ($why)');
      return;
    }
    _opening = true;
    // The season is taken before the old session closes. A second call for
    // it meanwhile returns above and opens no second session with audio.
    final closing = _close();
    final generation = _generation;
    _season = entry.season;
    _audio = audio;
    await closing;
    if (generation != _generation) return;
    final args = _args = PlayerArgs.parse([
      '--slice=${entry.path}',
      '--audio=${!audio || !host.audio ? 'off' : (host.audioMuted ? 'mute' : 'on')}',
      '--saves=off',
      '--snapshots=off',
      '--pad=off',
      '--panel=off',
      '--mods=off',
      '--diagnostics=off',
      // Every second display frame, which leaves the menu's own frames room.
      '--pace=2',
      if (host.background) '--background=on',
      for (final MapEntry(:key, :value) in host.renderPrefs.entries)
        '--render-pref=$key=$value',
    ]);
    _clock
      ..reset()
      ..start();
    FrameLog.shared?.note('backdrop open ${entry.name}');
    log('menu backdrop: opening ${entry.name}');
    try {
      final s = await Session.open(
        args,
        log: (m) => log('menu backdrop: $m'),
        noRoute: true,
        start: {'kind': 'menu'},
      );
      if (generation != _generation) {
        await s.close();
        return;
      }
      _session = s;
      // The prefs change before the first frame, which starts the music.
      if (audio) {
        _sessionVolumes = SessionVolumes(
          volumes ?? MenuVolumes.shared,
          s.sim.post,
        );
      }
      // Its picture shows once its first frame is made ready, while the
      // menu's frames go on; the rest of its scene follows in the
      // background.
      s.renderer?.firstFrameFirst = true;
      FrameLog.shared?.note('backdrop session ${_clock.elapsedMilliseconds}');
    } on Object catch (e) {
      log('menu backdrop: no session ($e); the still key art stays');
      _season = null;
    } finally {
      if (generation == _generation) {
        _opening = false;
        onChange();
      }
    }
  }

  /// Sets the player's render options of the backdrop's pictures.
  void setRenderPrefs(Map<String, String> prefs) {
    _args?.renderPrefs = {...prefs};
    _session?.renderer?.setPrefs(prefs);
  }

  /// Closes the backdrop's session. The still key art shows again.
  Future<void> close() {
    _opening = false;
    return _close();
  }

  Future<void> _close() async {
    _generation++;
    _sessionVolumes?.dispose();
    _sessionVolumes = null;
    final s = _session;
    _session = null;
    _args = null;
    _season = null;
    _shown = false;
    if (s == null) return;
    onChange();
    await s.close();
  }

  /// The backdrop's view under the menu, or null while no session is open.
  /// It is one widget per session, which a rebuild of the menu around it
  /// leaves as it is.
  Widget? view() {
    final s = _session;
    if (s == null) return null;
    if (_view case (final at, final w) when at == _generation) return w;
    final w = _newView(s);
    _view = (_generation, w);
    return w;
  }

  (int, Widget)? _view;

  Widget _newView(Session s) {
    return PlayerApp(
      s,
      key: ValueKey(('backdrop', _generation)),
      debug: _debug,
      backdrop: true,
      keepTicking: _args?.background ?? false,
      pace: _args?.pace,
      log: (m) => log('menu backdrop: $m'),
      onFirstPicture: () {
        _shown = true;
        FrameLog.shared?.note('backdrop picture ${_clock.elapsedMilliseconds}');
        log(
          'menu backdrop: first picture '
          '${_clock.elapsedMilliseconds} ms after its open (${memoryNow()})',
        );
        onChange();
      },
    );
  }
}

/// Returns why a hidden session of the menu that takes [needMb] stays off
/// now, or null when it may open. A macOS at the warning pressure level, as
/// a 16 GB Mac in swap mostly is, still opens it. It stays off at the OS's
/// critical level (macOS's critical pressure, Windows's low-memory
/// notification) and where the OS gives the memory available (Linux,
/// Windows), the room under a cgroup's limit or the commit limit, with less
/// than [needMb] in it. Unreadable readings open it.
String? menuMemoryShort(int needMb) {
  try {
    final r = readMemory();
    if (r.critical) return 'memory critically short ($r)';
    for (final (what, mb) in [
      ('available', r.availableMb),
      ('cgroup room', r.cgroupRoomMb),
      ('commit room', r.commitRoomMb),
    ]) {
      if (mb != null && mb < needMb) {
        return '$what $mb MB, under the $needMb MB it takes ($r)';
      }
    }
  } on Object catch (_) {}
  return null;
}
