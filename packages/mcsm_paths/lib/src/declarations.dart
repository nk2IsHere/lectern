import 'dart:io';

import '../mcsm_paths.dart' show mcsmRepo, mcsmRoot;
import 'declaration_files.dart';
import 'declared.dart';
import 'slashed.dart';
import 'slice_files.dart';

/// The game's content as the base game and the mods declare it: seasons,
/// traced builds, slices, the options of the variants, the values of the
/// slices' starts, the setup's estimates and the player's rows on the
/// game's settings pages in play (the design of game content from data in
/// docs/superpowers/specs).
///
/// The files of `mods/base/` come first, then those of each mod of the game
/// folder. A record whose key an earlier one has sets the fields it gives,
/// `removed: true` drops the record of its key and a slice's `replaces:`
/// takes the place of that slice whole.
final class Declarations {
  Declarations._(
    this.seasons,
    this.builds,
    this.slices,
    this.options,
    this.effects,
    this.starts,
    this.estimates,
    this.settingsRows,
  );

  final List<DeclaredSeason> seasons;
  final List<DeclaredBuild> builds;

  /// The slices in the order of play and of making.
  final List<DeclaredSlice> slices;

  /// The options of every variant, the options of one variant in their
  /// order.
  final List<DeclaredOption> options;

  /// What each option does in each season.
  final List<DeclaredEffect> effects;
  final List<DeclaredStart> starts;
  final List<DeclaredEstimate> estimates;

  /// The player's rows on the game's settings pages in their order.
  final List<DeclaredSettingsRow> settingsRows;

  /// The folder of the base declarations under the repository's or the
  /// release's files.
  static const baseFolder = 'mods/base';

  // alloc-cold: once per tool run or player start.
  /// Reads the base declarations of [root] and those of the mods of the game
  /// folder [game], when given. [root] is [mcsmRoot] by default, else the
  /// checkout that holds the running program, such as a player that its
  /// build started outside the checkout. Throws a [DeclarationError] with
  /// every problem found.
  static Declarations read({String? root, String? game}) {
    final r =
        root ??
        mcsmRoot() ??
        mcsmRepo(from: File(Platform.resolvedExecutable).parent.path);
    if (r == null) {
      throw const DeclarationError([
        'No mods/base found: run the tool from the mcsm checkout or a release.',
      ]);
    }
    final base = slashed('$r/$baseFolder');
    if (!Directory(base).existsSync()) {
      throw DeclarationError([
        '$base is missing. The base declarations are '
            'part of the checkout and of every release.',
      ]);
    }
    final dirs = [
      base,
      if (game != null)
        for (final m in declaringMods(game))
          if (slashed(m) != base) m,
    ];
    return fromFolders(dirs);
  }

  /// The mods of the game folder [game] whose declarations count, in the
  /// order of the merge. A mod is an overlay that the tools did not make: no
  /// boot of its own and no `format:`. The mod whose files win over
  /// another's comes later and wins in its declarations too.
  static List<String> declaringMods(String game) => [
    for (final (_, dir) in SliceOverlays.modsOf(game).reversed) dir,
  ];

  /// Reads and merges the declaration files of the folders [dirs], first
  /// first. Throws a [DeclarationError] with every problem found.
  static Declarations fromFolders(List<String> dirs) {
    final problems = <String>[];
    final merged = <String, List<_Record>>{
      for (final f in declarationSubjects.keys) f: [],
    };
    final replaced = <String, String>{};
    // A removal or replacement of nothing does not stop the checks after
    // the merge.
    final references = <String>[];
    for (final dir in dirs) {
      for (final file in readDeclarationFiles(dir, problems)) {
        _merge(file, merged[file.subject.file]!, references, replaced);
      }
    }
    // A season's base that a slice replaced is the slice in its place.
    for (final r in merged['seasons.yml']!) {
      var base = r.fields['base'];
      final seen = <Object?>{};
      while (replaced[base] != null && seen.add(base)) {
        base = replaced[base];
      }
      if (base != null) r.fields['base'] = base;
    }
    for (final MapEntry(key: f, value: records) in merged.entries) {
      final subject = declarationSubjects[f]!;
      for (final r in records) {
        for (final k in subject.required) {
          if (r.fields[k] == null) {
            problems.add('${r.path}: ${subject.describe(r.fields)} has no $k.');
          }
        }
      }
    }
    // A variant's record gives what its options share, an option's record
    // its label and its place in the menus, and a season's record of an
    // option what the option does in that season.
    for (final r in merged['variants.yml']!) {
      final kind = _variantKind(r.fields);
      final what = declarationSubjects['variants.yml']!.describe(r.fields);
      if (kind == null) {
        problems.add('${r.path}: $what has a season and no option.');
        continue;
      }
      if (kind == _VariantKind.option && r.fields['label'] == null) {
        problems.add('${r.path}: $what has no label.');
      }
      for (final k in r.fields.keys) {
        if (const {'variant', 'option', 'season', 'removed'}.contains(k)) {
          continue;
        }
        final owner = _VariantKind.values.firstWhere(
          (v) => v.fields.contains(k),
        );
        if (owner != kind) {
          problems.add('${r.path}: $what has $k, which ${owner.record} gives.');
        }
      }
    }
    if (problems.isNotEmpty) {
      throw DeclarationError([...problems, ...references]);
    }
    problems.addAll(references);
    List<Map<String, Object?>> of(String f) => [
      for (final r in merged[f]!) r.fields,
    ];
    final d = Declarations._(
      [for (final m in of('seasons.yml')) DeclaredSeason.of(m)],
      [for (final m in of('builds.yml')) DeclaredBuild.of(m)],
      [for (final m in of('slices.yml')) DeclaredSlice.of(m)],
      [
        for (final m in of('variants.yml'))
          if (_variantKind(m) == _VariantKind.option) DeclaredOption.of(m),
      ],
      [
        for (final m in of('variants.yml'))
          if (_variantKind(m) == _VariantKind.season)
            DeclaredEffect.of({
              for (final v in of('variants.yml'))
                if (_variantKind(v) == _VariantKind.variant &&
                    v['variant'] == m['variant'])
                  ...v,
              ...m,
            }),
      ],
      [for (final m in of('starts.yml')) DeclaredStart.of(m)],
      [for (final m in of('estimates.yml')) DeclaredEstimate.of(m)],
      [for (final m in of('settings_rows.yml')) DeclaredSettingsRow.of(m)],
    );
    final paths = {
      for (final MapEntry(key: f, value: rs) in merged.entries)
        for (final r in rs)
          '$f|${declarationSubjects[f]!.keyOf(r.fields)}': r.path,
    };
    checkDeclarations(d, problems, (file, key) => paths['$file|$key'] ?? file);
    if (problems.isNotEmpty) throw DeclarationError(problems);
    return d;
  }

  static void _merge(
    DeclarationFile file,
    List<_Record> into,
    List<String> problems,
    Map<String, String> replaced,
  ) {
    final subject = file.subject;
    int indexOf(String key) =>
        into.indexWhere((r) => subject.keyOf(r.fields) == key);
    for (final record in file.records) {
      final key = subject.keyOf(record);
      final at = indexOf(key);
      if (record['removed'] == true) {
        if (at < 0) {
          problems.add(
            '${file.path}: removes ${subject.describe(record)}, '
            'which no earlier file declares.',
          );
        } else {
          into.removeAt(at);
        }
        continue;
      }
      if (record['replaces'] case final String old) {
        final i = into.indexWhere((r) => r.fields['name'] == old);
        if (i < 0) {
          problems.add(
            '${file.path}: ${subject.describe(record)} replaces '
            '$old, which no earlier file declares.',
          );
          continue;
        }
        into[i] = _Record(file.path, {...record}..remove('replaces'));
        if (at >= 0 && at != i) into.removeAt(at);
        replaced[old] = '${record['name']}';
        continue;
      }
      if (at < 0) {
        into.add(_Record(file.path, {...record}));
      } else {
        // A map of values takes the names it gives over the earlier ones.
        final had = into[at].fields;
        into[at] = _Record(file.path, {
          ...had,
          for (final MapEntry(:key, :value) in record.entries)
            key: value is Map && had[key] is Map
                ? {...had[key]! as Map, ...value}
                : value,
        });
      }
    }
  }

  /// The season of [id], or null when none declares it.
  DeclaredSeason? season(String id) =>
      seasons.where((s) => s.id == id).firstOrNull;

  /// The slice [name], or null when none declares it.
  DeclaredSlice? slice(String name) =>
      slices.where((s) => s.name == name).firstOrNull;

  /// The options of the variant [variant] in their order.
  List<DeclaredOption> optionsOf(String variant) => [
    for (final o in options)
      if (o.variant == variant) o,
  ];

  /// The default option of [variant].
  DeclaredOption defaultOf(String variant) =>
      optionsOf(variant).firstWhere((o) => o.isDefault);

  /// The slices of the season [season] in their order.
  List<DeclaredSlice> slicesOf(String season) => [
    for (final s in slices)
      if (s.season == season) s,
  ];

  /// The episode slices of [season]: their numbers are their places here,
  /// from 1.
  List<DeclaredSlice> episodesOf(String season) => [
    for (final s in slicesOf(season))
      if (s.isEpisode) s,
  ];

  /// What the option [option] of [variant] does in [season], or null.
  DeclaredEffect? effectOf(String variant, String option, String season) =>
      effects
          .where(
            (e) =>
                e.variant == variant &&
                e.option == option &&
                e.season == season,
          )
          .firstOrNull;

  /// The variants in the order of their first option.
  List<String> get variants => {for (final o in options) o.variant}.toList();

  /// The traced builds of [season].
  List<DeclaredBuild> buildsOf(String season) => [
    for (final b in builds)
      if (b.season == season) b,
  ];

  /// The player's rows on the settings pages of [season] in their order.
  List<DeclaredSettingsRow> settingsRowsOf(String season) => [
    for (final r in settingsRows)
      if (r.season == season) r,
  ];

  /// The values that the start [start] writes, in their order.
  List<DeclaredStart> startOf(String start) => [
    for (final v in starts)
      if (v.start == start) v,
  ];

  /// The slice whose playable overlay [name] is: its default option's
  /// layer, or the slice itself without options, with [option] null, or the
  /// layer of another of its options with that [option]. Null for a
  /// slice's base and an overlay that no declaration gives.
  ({DeclaredSlice slice, DeclaredOption? option})? overlayOf(String name) {
    for (final s in slices) {
      if (playableOf(s) == name) return (slice: s, option: null);
      for (final (:overlay, :option) in optionOverlays(s)) {
        if (overlay == name) return (slice: s, option: option);
      }
    }
    return null;
  }

  /// The overlay that plays [slice] with its default options: its default
  /// option's layer, or the slice's own overlay for a slice without
  /// options.
  String playableOf(DeclaredSlice slice) => slice.variants.isEmpty
      ? slice.name
      : defaultOf(slice.variants.first).overlayOf(slice.name);

  /// The overlay that plays the slice [name] with its default options, or
  /// [name] for a name that no slice has.
  String playableNamed(String name) => switch (slice(name)) {
    final s? => playableOf(s),
    null => name,
  };

  /// The layers of the slice whose base is [name], the default option's
  /// first, or empty for any other name.
  List<String> layersOfBase(String name) => [
    for (final s in slices)
      if (s.name == name && s.variants.isNotEmpty) ...[
        playableOf(s),
        for (final o in optionOverlays(s)) o.overlay,
      ],
  ];

  /// The place of the season [id] in the order of the seasons, from 1, or 0
  /// for a season that no declaration gives.
  int seasonNumber(String id) => seasons.indexWhere((s) => s.id == id) + 1;

  /// The season of the place [number] in the order of the seasons, from 1,
  /// or null.
  DeclaredSeason? seasonAt(int number) =>
      number >= 1 && number <= seasons.length ? seasons[number - 1] : null;

  /// The number of [slice] among its season's episodes, from 1, or null for
  /// a slice that is not an episode.
  int? episodeNumber(DeclaredSlice slice) {
    final i = episodesOf(slice.season).indexOf(slice);
    return i < 0 ? null : i + 1;
  }

  /// The overlays of [slice] for each option of its variants that is not the
  /// default, with the option, in the order of the options.
  List<({String overlay, DeclaredOption option})> optionOverlays(
    DeclaredSlice slice,
  ) => [
    for (final c in slice.variants)
      for (final o in optionsOf(c))
        if (!o.isDefault) (overlay: o.overlayOf(slice.name), option: o),
  ];
}

/// The kinds of the records of `variants.yml`, by the key fields they give,
/// with the fields of each.
enum _VariantKind {
  variant({'property'}, "a variant's record"),
  option({
    'label',
    'default',
    'optional',
    'made_by_default',
    'overlay',
    'reuses',
  }, "an option's record without a season"),
  season({
    'sets',
    'values',
    'new_game',
    'start_agent',
    'start_values',
  }, "an option's record with a season");

  const _VariantKind(this.fields, this.record);
  final Set<String> fields;
  final String record;
}

/// The kind of the record [m] of `variants.yml`, or null for a season
/// without an option.
_VariantKind? _variantKind(Map<String, Object?> m) =>
    switch ((m['option'] != null, m['season'] != null)) {
      (false, false) => _VariantKind.variant,
      (true, false) => _VariantKind.option,
      (true, true) => _VariantKind.season,
      (false, true) => null,
    };

/// One record in the merge, with the file that set it last.
final class _Record {
  _Record(this.path, this.fields);
  final String path;
  final Map<String, Object?> fields;
}

/// The declarations could not be read. [problems] holds one line for each
/// case, with its file and record.
final class DeclarationError implements Exception {
  const DeclarationError(this.problems);
  final List<String> problems;
  @override
  String toString() => problems.join('\n');
}
