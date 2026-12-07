// The inputs binding of PrismUI reads the input codes that the game's active
// input maps give to some of its handlers (`PrismUI.Bind(screen, item, key,
// "inputs", "Handler|Handler")`), such as the keys, clicks and pad buttons
// that press a menu's selected button. It only reads.
import 'package:mcsm_game/mcsm_game.dart';
import 'package:prismarine_ui/prismarine_ui.dart' show UiModel;

/// The codes that the active and pending input maps bind to any of the
/// handlers [handlers], given as names joined by `|`. The value is the
/// codes in decimal in the maps' order, each once and joined by commas. It
/// is an empty text while no map binds them.
final class UiInputsBinding {
  // alloc: the handlers' names, made when a mod file loads
  UiInputsBinding(String handlers) : _handlers = handlers.split('|').toSet();

  final Set<String> _handlers;

  /// The codes of the last read and of this one, kept between reads.
  // alloc: the binding's kept lists, made when a mod file loads
  final _last = <int>[], _now = <int>[];
  bool _set = false;

  /// Writes the codes as [s]'s tick left its maps to [key] of [item] of
  /// [screen] in [m].
  void read(GameSession s, UiModel m, String screen, String item, String key) {
    final input = s.input;
    _now.clear();
    _collect(input, input.active);
    _collect(input, input.pending);
    if (_set && _same()) return;
    _set = true;
    _last
      ..clear()
      ..addAll(_now);
    // alloc: a changed set of codes only
    m.set(screen, item, key, _now.join(','));
  }

  void _collect(InputMappers input, List<String> maps) {
    for (var i = 0; i < maps.length; i++) {
      final l = input.loaded(maps[i]);
      if (l == null) continue;
      for (var j = 0; j < l.length; j++) {
        final c = l[j].code;
        if (_handlers.contains(l[j].handler) && !_now.contains(c)) _now.add(c);
      }
    }
  }

  bool _same() {
    if (_now.length != _last.length) return false;
    for (var i = 0; i < _now.length; i++) {
      if (_now[i] != _last[i]) return false;
    }
    return true;
  }
}
