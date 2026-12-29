// The UI mod as an extension of the game. It has a state in each session
// whose game folder holds the mod. Each view of the game keeps its replica of
// the UI model.
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:prismarine_ui/prismarine_ui.dart' show UiEvent;

import 'prism_ui_state.dart';
import 'ui_chore_sounds.dart';

/// Registers the UI mod's extension in this isolate.
void registerUiMod() => GameExtensions.register(const UiModExtension());

/// The UI mod's extension. Its snapshot section, frame part and route events
/// have the id `ui`.
final class UiModExtension extends GameExtension {
  const UiModExtension();

  @override
  String get id => 'ui';

  @override
  int get version => 1;

  @override
  GameExtensionState? attach(GameSession session) {
    final slice = session.slice.root;
    final mods = PlayerMods.active(slice);
    return mods.isEmpty && !PrismUiState.wanted(slice)
        ? null
        : PrismUiState(mods, session.log);
  }

  @override
  void registerSnap(SnapRegistry reg) => registerPrismUiSnap(reg);

  @override
  List<String> audioBanks(String slice) =>
      PrismUiState.wanted(slice) ? UiChoreSounds.of(slice).banks : const [];

  @override
  ExtensionView newView() => UiModView();

  @override
  Object? eventToJson(Object event) => (event as UiEvent).toJson();

  @override
  Object eventFromJson(Object? json) => UiEvent.fromJson(json);
}

/// The UI model as a view of the game keeps it.
final class UiModView extends UiExtensionView {}

/// The UI mod's state of a session.
extension PrismUiOfSession on GameSession {
  /// The UI mod's state, null when the session's game folder does not hold
  /// the mod or the UI mod is not registered.
  PrismUiState? get prismUi => extensions.stateOf('ui') as PrismUiState?;
}
