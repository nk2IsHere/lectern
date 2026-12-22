// A session of the real-time mode as the player scripts see it.
import 'package:mcsm_game/mcsm_game.dart' show ExtensionOp;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show ModScreens;
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart' show modsScreen, sessionItem;
import 'package:prismarine_ui/prismarine_ui.dart';

import '../../session/session.dart';
import 'player_scripts.dart';

// alloc-cold: once per session.
/// The id of the episode of [slice], such as `ep201` for the slice
/// `ep201_male` of one Jesse.
String episodeIdOf(String slice) {
  final names = SliceOverlays.of(slice).stackNames;
  try {
    for (final s in gameDeclarations().slices) {
      if (names.contains(s.name)) return s.name;
    }
  } on DeclarationError {
    // The folder's name says enough.
  }
  return baseNameOf(slice);
}

final class PlaySession implements ScriptSession {
  PlaySession._(this._s, this.playthrough, this._paused, this.controls);

  /// The view of [s] for the player scripts. It is null in a run without
  /// them and for a session that replays an input or a script.
  static PlaySession? of(
    Session s, {
    required String? playthrough,
    required bool Function() paused,
    required ScriptControls controls,
  }) => PlayerScripts.shared == null || s.sim.scripted
      ? null
      : PlaySession._(s, playthrough, paused, controls);

  final Session _s;
  final bool Function() _paused;

  @override
  final String? playthrough;

  @override
  final ScriptControls controls;

  @override
  String get slice => _s.view.slice.root;

  @override
  late final String episode = episodeIdOf(slice);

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
  List<(String, UiReplica)> get uis => _s.view.shownUis;

  @override
  ModScreens get screens => _s.modScreens.value;

  /// The person walks or fights, or a prompt shows that the player's screens
  /// draw at its place in the world.
  @override
  bool get aiming {
    if (mods?.items[sessionItem]?.values['control'] == true) return true;
    for (final (_, ui) in _s.view.shownUis) {
      final items = ui.screens['qte']?.items;
      if (items == null) continue;
      for (final i in items.values) {
        if (i.values['world'] == true && i.values['shown'] == true) return true;
      }
    }
    return false;
  }

  @override
  void post(UiEvent e) => _s.sim.post(ExtensionOp('ui', e));
}
