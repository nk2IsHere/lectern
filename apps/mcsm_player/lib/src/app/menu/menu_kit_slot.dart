// The main menu's kit and the one audio output of its sounds, loaded for
// the menu's look.
import 'dart:async';

import 'package:mcsm_ui/mcsm_ui.dart' show UiKit;

import 'menu_kit.dart';
import 'menu_look.dart';

/// Loads the kit and the sounds of a look, such as [loadMenuKit] with the
/// player's arguments. [keep] is the setup's sounds, which the menu takes
/// over when they fit the look.
typedef MenuKitLoad = Future<MenuKit> Function(MenuLook look, MenuAudio? keep);

/// The main menu's kit and its sounds. At most one load counts at a time
/// and at most one [MenuAudio] plays: the sounds that a later load
/// replaced close at once.
final class MenuKitSlot {
  MenuKitSlot(this._load);

  final MenuKitLoad _load;

  /// The kit of the last load, or null before it ends.
  UiKit? kit;

  /// The folder that the kit of the last load took its fonts from
  /// ([menuKitRoot]).
  String? root;

  /// The sounds of the last load.
  MenuAudio? get audio => _audio;
  MenuAudio? _audio;

  int? _loading;
  int _loads = 0;

  /// A load runs whose result counts.
  bool get loading => _loading != null;

  /// Loads the kit and the sounds of [look]. The setup's sounds [keep] play
  /// on as the menu's when they fit the look. Sounds that load while
  /// [showing] returns false close at once. Returns false when a later load,
  /// [drop] or [close] came first: this load's sounds then close at once.
  Future<bool> load(
    MenuLook look, {
    MenuAudio? keep,
    required bool Function() showing,
  }) async {
    final n = _loading = ++_loads;
    final k = await _load(look, keep);
    if (n != _loading) {
      unawaited(k.audio?.pause());
      return false;
    }
    _loading = null;
    kit = k.kit;
    root = k.root;
    final old = _audio;
    _audio = k.audio;
    if (!identical(old, k.audio)) unawaited(old?.pause());
    if (!showing()) unawaited(k.audio?.pause());
    return true;
  }

  /// Closes the sounds at once, as before the load of another look.
  void pause() {
    unawaited(_audio?.pause());
    _audio = null;
  }

  /// Ends the music through its ending and forgets the kit and the sounds,
  /// for a game folder without an episode.
  void drop() {
    _audio?.finish();
    _audio = null;
    _loading = null;
    kit = null;
    root = null;
  }

  /// Closes the sounds at once and ends a load that runs.
  void close() {
    _loading = null;
    pause();
  }
}
