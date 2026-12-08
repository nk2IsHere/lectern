import 'dart:io';

import '../mcsm_paths.dart' show mcsmRepo, mcsmRoot;
import 'declaration_files.dart';
import 'declared.dart';
import 'slashed.dart';
import 'slice_files.dart';

/// The game's content as the base game and the mods declare it: seasons,
/// traced builds, slices, the options of the variant choices, the values of
/// the slices' starts, the setup's estimates and the player's rows on the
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

  /// The options of every choice, the options of one choice in their order.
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
    // An option's record gives its label and its place in the menus, a
    // season's record of it what it does in that season.
    const ofSeason = {'sets', 'property', 'values', 'new_game'};
    for (final r in merged['variants.yml']!) {
      final seasonal = r.fields['season'] != null;
      final what = declarationSubjects['variants.yml']!.describe(r.fields);
      if (!seasonal && r.fields['label'] == null) {
        problems.add('${r.path}: $what has no label.');
      }
      for (final k in r.fields.keys) {
        if (seasonal != ofSeason.contains(k) &&
            !const {'choice', 'option', 'season'}.contains(k)) {
          problems.add(
            '${r.path}: $what has $k, which '
            '${seasonal ? 'the option\'s record without a season' : 'a record with a season'} '
            'gives.',
          );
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
          if (m['season'] == null) DeclaredOption.of(m),
      ],
      [
        for (final m in of('variants.yml'))
          if (m['season'] != null) DeclaredEffect.of(m),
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
        into[at] = _Record(file.path, {...into[at].fields, ...record});
      }
    }
  }

  /// The season of [id], or null when none declares it.
  DeclaredSeason? season(String id) =>
      seasons.where((s) => s.id == id).firstOrNull;

  /// The slice [name], or null when none declares it.
  DeclaredSlice? slice(String name) =>
      slices.where((s) => s.name == name).firstOrNull;

  /// The options of the choice [choice] in their order.
  List<DeclaredOption> optionsOf(String choice) => [
    for (final o in options)
      if (o.choice == choice) o,
  ];

  /// The default option of [choice].
  DeclaredOption defaultOf(String choice) =>
      optionsOf(choice).firstWhere((o) => o.isDefault);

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

  /// What the option [option] of [choice] does in [season], or null.
  DeclaredEffect? effectOf(String choice, String option, String season) =>
      effects
          .where(
            (e) =>
                e.choice == choice && e.option == option && e.season == season,
          )
          .firstOrNull;

  /// The choices in the order of their first option.
  List<String> get choices => {for (final o in options) o.choice}.toList();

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

  /// The slice whose overlay [name] is, its own or the overlay of one of its
  /// options with that [option]. Null for an overlay that no declaration
  /// gives.
  ({DeclaredSlice slice, DeclaredOption? option})? overlayOf(String name) {
    for (final s in slices) {
      if (s.name == name) return (slice: s, option: null);
      for (final (:overlay, :option) in optionOverlays(s)) {
        if (overlay == name) return (slice: s, option: option);
      }
    }
    return null;
  }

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

  /// The overlays of [slice] for each option of its choices that is not the
  /// default, with the option, in the order of the options.
  List<({String overlay, DeclaredOption option})> optionOverlays(
    DeclaredSlice slice,
  ) => [
    for (final c in slice.variants)
      for (final o in optionsOf(c))
        if (!o.isDefault) (overlay: o.overlayOf(slice.name), option: o),
  ];
}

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
