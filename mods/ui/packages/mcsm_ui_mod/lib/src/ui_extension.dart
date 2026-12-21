// The UI mod as an extension of the game. It has a state in each session
// whose game folder holds the mod. Each view of the game keeps its replica of
// the UI model.
import 'dart:collection';
import 'dart:typed_data';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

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
final class UiModView extends ExtensionView {
  /// The UI model of the latest frame.
  final ui = UiReplica();

  /// The UI model of the frame whose picture shows: [ui] held back until
  /// the renderer paints that frame ([show]), so the screens over the 3D
  /// view change with it and not a few frames before it.
  @override
  final UiReplica shownUi = UiReplica();

  /// [ui]'s deltas that [shownUi] has not applied, with their frames.
  final _queue = ListQueue<(int, Uint8List)>();

  /// The deltas [shownUi] holds back at most, and the frames it lags at
  /// most, for a renderer that paints nothing new: while Ep201's pause menu
  /// shows, no new picture is painted, and the screens kept the model of 16
  /// deltas back (the menu's selection did not draw).
  static const _lag = 16, _lagFrames = 8;

  @override
  void apply(Uint8List? part, int frame) {
    if (part != null) {
      ui.apply(part);
      // alloc: a frame whose UI model changed
      _queue.add((frame, part));
      while (_queue.length > _lag) {
        shownUi.apply(_queue.removeFirst().$2);
      }
    }
    while (_queue.isNotEmpty && _queue.first.$1 <= frame - _lagFrames) {
      shownUi.apply(_queue.removeFirst().$2);
    }
  }

  @override
  void show(int frame) {
    while (_queue.isNotEmpty && _queue.first.$1 <= frame) {
      shownUi.apply(_queue.removeFirst().$2);
    }
  }

  @override
  Set<String> get replacedScenes => ui.replaced;
}

/// The UI mod's state of a session.
extension PrismUiOfSession on GameSession {
  /// The UI mod's state, null when the session's game folder does not hold
  /// the mod or the UI mod is not registered.
  PrismUiState? get prismUi => extensions.stateOf('ui') as PrismUiState?;
}
