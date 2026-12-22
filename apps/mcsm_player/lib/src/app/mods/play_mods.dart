// The mods in play, whose options change at once in the running episode.
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart' show modsScreen;
import 'package:prismarine_ui/prismarine_ui.dart';

import 'mods_rows.dart';
import 'session_mod_errors.dart';

export 'package:mcsm_ui_mod/mcsm_ui_mod.dart' show modsScreen;

final class PlayMods extends ModsView {
  PlayMods({required this.post, required this.onOpen, this.onChanged});

  /// Sends an input of the screen [modsScreen] to the game.
  final void Function(UiEvent e) post;
  final void Function(PlayerMod m) onOpen;

  /// Called when the page to show changed.
  final void Function()? onChanged;

  /// The screen as the game gave it last, null without mods.
  UiScreen? screen;

  @override
  String? get fixed => 'Change mods from the main menu.';

  @override
  String get session => 'this session';

  @override
  bool fits(PlayerMod m) => true;

  @override
  ModErrors? errorsOf(PlayerMod m) {
    final v = screen?.items[m.id]?.values;
    return joinErrors(
      v == null ? null : modErrorsOf(m, v),
      SessionModErrors.playerOf(m.id),
    );
  }

  @override
  void open(PlayerMod m) => onOpen(m);

  @override
  void changed() => onChanged?.call();

  @override
  void setOption(PlayerMod m, ModOption o, Object value) {
    PlayerMods.setOption(m.id, o.id, value);
    post(UiEvent(modsScreen, m.id, 'option:${o.id}', value));
  }
}

/// The errors of [m] in the values [v] of its item of [modsScreen].
ModErrors modErrorsOf(PlayerMod m, Map<String, Object?> v) => (
  count: switch (v['errors']) {
    final num n => n.toInt(),
    _ => 0,
  },
  text: '${v['text'] ?? ''}',
  stopped: v['stopped'] == true,
  version: m.version,
);
