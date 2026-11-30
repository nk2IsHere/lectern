// The main menu's live backdrop: a hidden session of a season's first
// episode booted into that season's own main menu (Menu_Main.lua with its
// key art scene), drawn under the main menu's pages. Its audio is off and it
// takes no input. The menu's own sounds and keys stay apart from it.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:prismarine_jobs/prismarine_jobs.dart' show MemoryRoom;

import '../debug/debug_state.dart';
import '../launch/args.dart';
import '../realtime/frame_log.dart';
import '../realtime/realtime_mode.dart';
import '../session/session.dart';
import 'game_catalog.dart';

/// The live backdrop of the main menu. [onChange] is called whenever its
/// session opens, draws its first picture or closes.
final class MenuBackdrop {
  MenuBackdrop({required this.log, required this.onChange});

  final void Function(String) log;
  final VoidCallback onChange;

  /// `MCSM_MENU_BACKDROP=on` opens the backdrop whatever the memory,
  /// `off` keeps the still key art. By default the backdrop opens while the
  /// machine has memory to spare.
  static final _mode = Platform.environment['MCSM_MENU_BACKDROP'] ?? 'auto';

  /// The backdrop's own debug state, apart from the game's.
  final _debug = DebugState();

  /// The check of free memory before a backdrop opens.
  final _room = MemoryRoom(minFreeMb: 3072);

  Session? _session;
  PlayerArgs? _args;
  int? _season;
  int _generation = 0;
  bool _shown = false;
  final _clock = Stopwatch();

  /// The backdrop's session draws its pictures.
  bool get shown => _shown;

  /// Opens the backdrop of [entry]'s season, an episode of it, as [host]
  /// runs, unless that season's backdrop is open or opening. A backdrop of
  /// another season closes first.
  Future<void> open(PlayerArgs host, CatalogEntry entry) async {
    if (_season == entry.season) return;
    if (_mode == 'off') return;
    if (_mode != 'on' && !_room.deep) {
      log('menu backdrop: the still key art stays (${_room.why})');
      return;
    }
    await close();
    final generation = ++_generation;
    _season = entry.season;
    final args = _args = PlayerArgs.parse([
      '--slice=${entry.path}',
      '--audio=off',
      '--saves=off',
      '--snapshots=off',
      '--pad=off',
      '--panel=off',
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
      // Its picture shows once its first frame is made ready, while the
      // menu's frames go on; the rest of its scene follows in the
      // background.
      s.renderer?.firstFrameFirst = true;
      FrameLog.shared?.note('backdrop session ${_clock.elapsedMilliseconds}');
      onChange();
    } on Object catch (e) {
      log('menu backdrop: no session ($e); the still key art stays');
      _season = null;
    }
  }

  /// Sets the player's render options of the backdrop's pictures.
  void setRenderPrefs(Map<String, String> prefs) {
    _args?.renderPrefs = {...prefs};
    _session?.renderer?.setPrefs(prefs);
  }

  /// Closes the backdrop's session. The still key art shows again.
  Future<void> close() async {
    _generation++;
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
  Widget? view() {
    final s = _session;
    if (s == null) return null;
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
          '${_clock.elapsedMilliseconds} ms after its open',
        );
        onChange();
      },
    );
  }
}
