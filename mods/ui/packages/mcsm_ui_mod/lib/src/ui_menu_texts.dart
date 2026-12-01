// The menus' texts that the UI mod gives a season whose data has none, such
// as S1's episode descriptions under S2's node names: the one episode menu
// shows S2's cards for both seasons.
import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:yaml/yaml.dart';

/// The mod's menu texts of the season of a slice, by S2's node names.
final class UiMenuTexts {
  /// The file in a mod's folder of a season.
  static const file = 'menu_texts.yml';

  static final _cache = <String, Map<String, String>>{};

  /// The texts of [slice]'s stack, read once; none without the file.
  // alloc-cold: once per slice.
  static Map<String, String> of(String slice) => _cache[slice] ??= _read(slice);

  // alloc-cold: once per slice.
  static Map<String, String> _read(String slice) {
    final f = File(sliceFile(slice, file));
    if (!f.existsSync()) return const {};
    final y = loadYaml(f.readAsStringSync());
    if (y is! YamlMap) return const {};
    return {for (final e in y.entries) '${e.key}': '${e.value}'.trim()};
  }
}
