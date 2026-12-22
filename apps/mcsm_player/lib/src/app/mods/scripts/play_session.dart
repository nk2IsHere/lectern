// A session of the real-time mode as the player scripts see it.
import 'package:mcsm_game/mcsm_game.dart' show ExtensionOp;
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart' show modsScreen;
import 'package:prismarine_ui/prismarine_ui.dart';

import '../../session/session.dart';
import 'player_scripts.dart';

final class PlaySession implements ScriptSession {
  PlaySession._(this._s, this.playthrough, this._paused);

  /// The view of [s] for the player scripts. It is null in a run without
  /// them and for a session that replays an input or a script.
  static PlaySession? of(
    Session s, {
    required String? playthrough,
    required bool Function() paused,
  }) => PlayerScripts.shared == null || s.sim.scripted
      ? null
      : PlaySession._(s, playthrough, paused);

  final Session _s;
  final bool Function() _paused;

  @override
  final String? playthrough;

  @override
  String get slice => _s.view.slice.root;

  @override
  String? get scene => _s.hosts.current?.sceneFile;

  @override
  String? get camera => _s.view.shownCamera?.agent;

  @override
  bool get paused => _paused();

  @override
  int get saves => _s.view.saves;

  @override
  double get time => _s.runtime.time;

  @override
  UiScreen? get mods {
    for (final (_, ui) in _s.view.shownUis) {
      if (ui.screens[modsScreen] case final m?) return m;
    }
    return null;
  }

  @override
  void post(UiEvent e) => _s.sim.post(ExtensionOp('ui', e));
}
