// The player's own rows that the UI mod puts on the game's settings pages in
// play, declared per season in the mod's data. Each record puts one of the
// player's options on a page of the game's pause menu, beside the game's
// rows. The player draws the rows and keeps their values.
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:yaml/yaml.dart';

/// One declared row: the player's option [option] on the game's page
/// [page], after the game's row [after] or after the page's rows.
final class UiSettingsRow {
  const UiSettingsRow({required this.page, required this.option, this.after});

  final String page, option;
  final String? after;
}

/// The declared rows of a slice's season.
abstract final class UiSettingsRows {
  /// The file in a mod's folder of a season.
  static const file = 'settings_rows.yml';

  static const _fields = {'page', 'option', 'after'};

  static final _cache = <String, List<UiSettingsRow>>{};

  /// The rows of [slice]'s stack in their order, read once; none without
  /// the file. Throws a [FormatException] for a record that is not a row.
  // alloc-cold: once per slice.
  static List<UiSettingsRow> of(String slice) => _cache[slice] ??= _read(slice);

  // alloc-cold: once per slice.
  static List<UiSettingsRow> _read(String slice) {
    final f = sliceGameFile(slice, file);
    if (f == null) return const [];
    return parse(f.readAsString(), from: f.path);
  }

  /// The rows of the text [yaml] of the file [from].
  static List<UiSettingsRow> parse(String yaml, {String from = file}) {
    final y = loadYaml(yaml);
    if (y == null) return const [];
    if (y is! YamlList) {
      throw FormatException('$from: the file is not a list of rows.');
    }
    return [for (final (i, r) in y.indexed) _row(r, '$from, record ${i + 1}')];
  }

  static UiSettingsRow _row(Object? r, String at) {
    if (r is! YamlMap) throw FormatException('$at: the record is not a map.');
    for (final k in r.keys) {
      if (!_fields.contains(k)) {
        throw FormatException('$at: the field $k is not a field of a row.');
      }
    }
    String? text(String key, {bool required = true}) => switch (r[key]) {
      final String v when v.isNotEmpty => v,
      null when !required => null,
      _ => throw FormatException('$at: $key needs a name.'),
    };
    return UiSettingsRow(
      page: text('page')!,
      option: text('option')!,
      after: text('after', required: false),
    );
  }
}
