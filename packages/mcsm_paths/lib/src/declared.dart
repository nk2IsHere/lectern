import 'declarations.dart';
import 'name_patterns.dart';

/// A season that Lectern plays (`seasons.yml`).
final class DeclaredSeason {
  DeclaredSeason.of(Map<String, Object?> m)
    : record = Map.unmodifiable(m),
      id = m['id']! as String,
      label = m['label']! as String,
      title = m['title']! as String,
      exe = m['exe']! as String,
      archivePrefix = m['archive_prefix']! as String,
      key = m['key']! as String,
      engine = m['engine']! as String,
      base = m['base']! as String,
      follows = m['follows'] as String?,
      newGameSave = m['new_game_save'] as String?,
      menuTextScript = m['menu_text_script']! as String,
      sharedStore = m['shared_store'] as bool? ?? false,
      extraRoots = _texts(m['extra_roots']),
      previousGameSaves = _texts(m['previous_game_saves']);

  /// The merged record with the field names of `seasons.yml`.
  final Map<String, Object?> record;

  /// The season's overlay, install folder, store folder and the slice
  /// manifest's `season`.
  final String id;
  final String label, title;

  /// The install's exe, which the slicer reads its engine's names and
  /// Enlighten bases from, and the start of its archives' file names.
  final String exe, archivePrefix;

  /// The archives' Blowfish key in hex.
  final String key;

  /// The traced exe whose rules the season runs on, such as `GameApp.exe`.
  final String engine;

  /// The slice that the season is made from.
  final String base;

  /// The season whose playthroughs a new game of this season continues.
  final String? follows;

  /// The previous season's outcome that a new game's slot starts from, an
  /// event store of the install, such as `exampleGameSave39.estore`.
  final String? newGameSave;
  final String menuTextScript;
  final bool sharedStore;

  /// Name patterns ([expandNamePattern]).
  final List<String> extraRoots, previousGameSaves;
}

/// A build of a season's exe that the slicer is traced on (`builds.yml`).
final class DeclaredBuild {
  DeclaredBuild.of(Map<String, Object?> m)
    : record = Map.unmodifiable(m),
      season = m['season']! as String,
      sha256 = m['sha256']! as String,
      store = m['store']! as String,
      version = m['version']! as String;

  /// The merged record with the field names of `builds.yml`.
  final Map<String, Object?> record;
  final String season, sha256, store, version;
}

/// The scope of a slice: played, or made for the checks alone.
enum SliceScope { play, check }

/// A slice of the game folder (`slices.yml`).
final class DeclaredSlice {
  DeclaredSlice.of(Map<String, Object?> m)
    : name = m['name']! as String,
      season = m['season']! as String,
      scopeText = m['scope']! as String,
      label = m['label'] as String?,
      episode = m['episode'] as String?,
      scene = m['scene'] as String?,
      withScenes = _texts(m['with_scenes']),
      variants = _texts(m['variants']),
      start = m['start'] as String?,
      startScript = m['start_script'] as String?,
      choiceLogs = _texts(m['choice_logs']);

  final String name, season;

  /// The scope as declared, `play` or `check`.
  final String scopeText;
  final String? label;

  /// The episode set it boots with and the one scene it is made from,
  /// without `.scene`.
  final String? episode, scene;

  /// The scenes it adds, without `.scene`.
  final List<String> withScenes;

  /// The variants of `variants.yml` whose options make an overlay of it.
  final List<String> variants;

  /// The start whose values its boot writes and the script it boots into.
  final String? start, startScript;

  /// The shipped choice logs of the episode, such as
  /// `generatedLog101A.estore`, which a later episode of its season reads
  /// for the episodes that a playthrough skipped.
  final List<String> choiceLogs;

  SliceScope? get scope =>
      SliceScope.values.where((p) => p.name == scopeText).firstOrNull;

  /// A whole episode: an episode set and no scene of its own.
  bool get isEpisode => episode != null && scene == null;
}

/// One option of a variant that changes the slices that list the variant
/// (`variants.yml`).
final class DeclaredOption {
  DeclaredOption.of(Map<String, Object?> m)
    : variant = m['variant']! as String,
      option = m['option']! as String,
      label = m['label']! as String,
      isDefault = m['default'] as bool? ?? false,
      optional = m['optional'] as bool? ?? false,
      madeByDefault = m['made_by_default'] as bool? ?? false,
      overlay = m['overlay'] as String?,
      reuses = m['reuses'] as String?;

  final String variant, option, label;

  /// The option that a slice takes without another option of the variant.
  final bool isDefault;

  /// The player chooses whether it is made. The setup makes it unless
  /// the player turns it off with [madeByDefault].
  final bool optional, madeByDefault;

  /// The option's layer over a slice's base, `{slice}` standing for the
  /// slice's name.
  final String? overlay;

  /// The option whose overlay of the same slice gives this one its textures.
  final String? reuses;

  /// The option's layer of the slice [slice].
  String overlayOf(String slice) =>
      expandNamePattern(overlay!, values: {'slice': slice}).single;
}

/// What an option of a variant does in a season (`variants.yml` with a
/// `season:`): the resource sets that it enables in an episode, and the
/// property of the save slot whose values it stands for, such as the looks
/// of a Jesse in `Player Choice`.
final class DeclaredEffect {
  DeclaredEffect.of(Map<String, Object?> m)
    : variant = m['variant']! as String,
      option = m['option']! as String,
      season = m['season']! as String,
      sets = _texts(m['sets']),
      property = m['property'] as String?,
      values = m['values'] as List<int>? ?? const [],
      newGame = m['new_game'] as int?,
      startAgent = m['start_agent'] as String?,
      startValues =
          (m['start_values'] as Map?)?.cast<String, Object>() ?? const {};

  final String variant, option, season;

  /// Name patterns of resource sets: `{number}` is the episode's number.
  final List<String> sets;

  /// The save slot's property that the option's [values] are values of.
  final String? property;

  /// The values of [property] that the option stands for, in their order.
  final List<int> values;

  /// The value of [property] that a new game takes without a pick.
  final int? newGame;

  /// The value of [property] that a new game of the option's own overlay
  /// takes without a pick: [newGame], else the first of [values].
  int? get firstValue => newGame ?? values.firstOrNull;

  /// The agent that a scene slice's start of the option writes
  /// [startValues] into, after the start's own values.
  final String? startAgent;
  final Map<String, Object> startValues;

  /// The sets of the episode numbered [number], those with the number left
  /// out when it is null.
  List<String> setsOf(int? number) => expandNamePatterns(
    sets,
    values: {if (number != null) 'number': '$number'},
  );
}

/// One value that a slice's start writes (`starts.yml`).
final class DeclaredStart {
  DeclaredStart.of(Map<String, Object?> m)
    : start = m['start']! as String,
      agent = m['agent']! as String,
      values = (m['values']! as Map).cast<String, Object>();
  final String start, agent;

  /// The values by the agent's property, each a text, a number or a flag
  /// as the YAML gives it.
  final Map<String, Object> values;
}

/// The setup's measured costs of a season, a slice or an option, or of the
/// whole conversion where neither is given (`estimates.yml`).
final class DeclaredEstimate {
  DeclaredEstimate.of(Map<String, Object?> m)
    : season = m['season'] as String?,
      slice = m['slice'] as String?,
      variant = m['variant'] as String?,
      option = m['option'] as String?,
      overlayBytes = m['overlay_bytes'] as int?,
      balancedBytes = m['balanced_bytes'] as int?,
      balanceBytes = m['balance_bytes'] as int?,
      stagingBytes = m['staging_bytes'] as int?,
      buildBytes = m['build_bytes'] as int?,
      spareBytes = m['spare_bytes'] as int?,
      overlayMinutes = m['overlay_minutes'] as double?,
      balanceMinutes = m['balance_minutes'] as double?,
      firstMinutes = m['first_minutes'] as double?;
  final String? season, slice, variant, option;
  final int? overlayBytes, balancedBytes, balanceBytes, stagingBytes;
  final int? buildBytes, spareBytes;
  final double? overlayMinutes, balanceMinutes, firstMinutes;
}

/// A kind of surface for the space of a scene (`surfaces.yml`).
final class DeclaredSurface {
  DeclaredSurface.of(Map<String, Object?> m)
    : name = m['name']! as String,
      kind = m['kind'] as String?,
      textures = _texts(m['textures']);
  final String name;

  /// One of [kinds], or null for surfaces that stop nobody.
  final String? kind;

  /// The patterns of the base textures' names, `*` for any text.
  final List<String> textures;

  static const kinds = ['solid', 'glass', 'leaves', 'lava', 'water', 'veil'];
}

List<String> _texts(Object? v) => v == null ? const [] : v as List<String>;

/// Adds a line to [problems] for each reference of [d] that does not hold
/// once the files are merged. [fileOf] gives the file that set a record of
/// a subject's file by its key.
void checkDeclarations(
  Declarations d,
  List<String> problems,
  String Function(String file, String key) fileOf,
) {
  void bad(String file, String key, String what) =>
      problems.add('${fileOf(file, key)}: $what');
  final seasons = {for (final s in d.seasons) s.id};
  final variants = {for (final o in d.options) o.variant};
  final overlays = <String, String>{for (final s in seasons) s: 'season $s'};
  void overlay(String name, String file, String key, String of) {
    if (overlays[name] case final other?) {
      bad(file, key, 'the overlay $name of $of is also the overlay of $other.');
    } else {
      overlays[name] = of;
    }
  }

  for (final s in d.slices) {
    const f = 'slices.yml';
    if (!seasons.contains(s.season)) {
      bad(
        f,
        s.name,
        'name ${s.name} is of the season ${s.season}, which no '
        'file declares.',
      );
    }
    if (s.scope == null) {
      bad(
        f,
        s.name,
        'name ${s.name} has the scope ${s.scopeText}. A '
        'scope is play or check.',
      );
    }
    if (s.episode == null && s.scene == null) {
      bad(f, s.name, 'name ${s.name} has neither an episode nor a scene.');
    }
    for (final c in s.variants) {
      if (!variants.contains(c)) {
        bad(
          f,
          s.name,
          'name ${s.name} lists the variant $c, which no file '
          'declares.',
        );
      }
    }
    if (s.start != null && d.startOf(s.start!).isEmpty) {
      bad(
        f,
        s.name,
        'name ${s.name} starts from ${s.start}, which '
        'starts.yml does not declare.',
      );
    }
    overlay(s.name, f, s.name, 'slice ${s.name}');
    for (final c in s.variants) {
      for (final o in d.optionsOf(c)) {
        if (o.overlay == null) continue;
        overlay(
          o.overlayOf(s.name),
          f,
          s.name,
          'option ${o.option} of '
          '${s.name}',
        );
      }
    }
  }
  for (final s in d.seasons) {
    const f = 'seasons.yml';
    final base = d.slice(s.base);
    if (base == null || base.season != s.id) {
      bad(
        f,
        s.id,
        'id ${s.id} has the base ${s.base}, which is not a slice '
        'of the season.',
      );
    }
    if (s.follows != null && !seasons.contains(s.follows)) {
      bad(f, s.id, 'id ${s.id} follows ${s.follows}, which no file declares.');
    }
  }
  for (final b in d.builds) {
    if (!seasons.contains(b.season)) {
      bad(
        'builds.yml',
        '${b.season}|${b.sha256}',
        'a build of ${b.season}, '
            'which no file declares.',
      );
    }
  }
  for (final s in d.surfaces) {
    if (s.kind != null && !DeclaredSurface.kinds.contains(s.kind)) {
      bad(
        'surfaces.yml',
        s.name,
        'name ${s.name} has the kind ${s.kind}. A kind is one of '
            '${DeclaredSurface.kinds.join(', ')}.',
      );
    }
  }
  for (final e in d.effects) {
    final key = '${e.variant}|${e.option}|${e.season}';
    if (!d.optionsOf(e.variant).any((o) => o.option == e.option)) {
      bad(
        'variants.yml',
        key,
        'option ${e.option} of ${e.variant} in '
            '${e.season} has no record without a season.',
      );
    }
    if (!seasons.contains(e.season)) {
      bad(
        'variants.yml',
        key,
        'option ${e.option} of ${e.variant} is of the '
            'season ${e.season}, which no file declares.',
      );
    }
    if (e.startValues.isNotEmpty && e.startAgent == null) {
      bad(
        'variants.yml',
        key,
        'option ${e.option} of ${e.variant} in ${e.season} has start values '
            'and no start_agent.',
      );
    }
    if (e.values.isNotEmpty && e.property == null) {
      bad(
        'variants.yml',
        key,
        'option ${e.option} of ${e.variant} in '
            '${e.season} has values and no property.',
      );
    }
  }
  for (final c in variants) {
    final options = d.optionsOf(c);
    final defaults = options.where((o) => o.isDefault).length;
    if (defaults != 1) {
      bad(
        'variants.yml',
        '$c|${options.first.option}|',
        'the variant $c has '
            '$defaults default options. A variant has one.',
      );
    }
    for (final o in options) {
      final key = '$c|${o.option}|';
      if (o.overlay == null) {
        bad('variants.yml', key, 'option ${o.option} of $c has no overlay.');
      }
      if (o.overlay != null && !o.overlay!.contains('{slice}')) {
        bad(
          'variants.yml',
          key,
          'option ${o.option} of $c has an overlay '
              'without {slice}.',
        );
      }
      if (o.reuses != null && !options.any((p) => p.option == o.reuses)) {
        bad(
          'variants.yml',
          key,
          'option ${o.option} of $c reuses '
              '${o.reuses}, which is no option of $c.',
        );
      }
    }
  }
}
