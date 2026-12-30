import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_snap/prismarine_snap.dart';

import 'bridge.dart';
import 'combat_state.dart';

/// Registers the combat mod's extension in this isolate.
void registerCombatMod() => GameExtensions.register(const CombatExtension());

/// The combat mod's extension. A session has its state while the player has the
/// mod on.
final class CombatExtension extends GameExtension {
  const CombatExtension();

  @override
  String get id => combatMod;

  @override
  int get version => 1;

  @override
  GameExtensionState? attach(GameSession session) {
    for (final m in PlayerMods.active(session.slice.root)) {
      if (m.shipped && m.id == combatMod) return CombatState(session, m);
    }
    return null;
  }

  /// A view while the mod is on.
  @override
  ExtensionView? newView() =>
      PlayerMods.root != null &&
          PlayerMods.all().any((m) => m.shipped && m.on && m.id == combatMod)
      ? UiExtensionView()
      : null;

  @override
  void registerSnap(SnapRegistry reg) {
    bridgeSnap(reg);
    reg.codec<CombatState>(
      'combat.State',
      write: (w, s) => s.snapWrite(w),
      read: (r, s) => s.snapRead(r),
    );
  }
}
