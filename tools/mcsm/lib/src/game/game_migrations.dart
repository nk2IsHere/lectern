// The migrations of the game folder's format. Each step goes from one format
// to the next with the work that brings an overlay of the one to the other
// (the production design in docs/superpowers/specs, "Migrations").

import 'package:mcsm_paths/mcsm_paths.dart';

import 'game_rewrite.dart' as game_rewrite;

/// The work of a migration, from the least to the most.
enum MigrationKind {
  /// No file changes. The files are already right.
  mark,

  /// No file of an option's view changes: the update splits each episode
  /// with options into its base and layers at its end
  /// (game_episode_layers.dart).
  split,

  /// Cook steps run again on the overlay in place.
  recook,

  /// Named rewriters change the overlay's files in place from its own files,
  /// with no install and no slicer run (game_rewrite.dart).
  rewrite,

  /// Parts of the episode sliced again from the install over a copy of it,
  /// then the copy taken in its place.
  refresh,

  /// The episode sliced and cooked whole from the install.
  remake,
}

/// The cook steps a recook can name, in the order the cook runs them. The
/// records come first, then the programs and the scenes' pools and arrays,
/// then the schedule, which reads the scenes' cooks. `scenes` cooks every
/// scene again, also one whose `cooked.json` reads as fresh.
const cookSteps = [
  'agents',
  'symbols',
  'branches',
  'programs',
  'scenes',
  'schedule',
];

/// The parts a refresh can name, each an `--only` of `mcsm slice`, with the
/// folders of the episode that the part writes. A refresh puts these
/// folders in place and leaves the rest of the episode as it is.
const refreshFolders = {
  'textures': ['textures'],
  'shaders': ['shaders'],
  'materials': ['meshes', 'rigs', 'materials', 'surfaces'],
  'preload': ['json/preloadpackagerts', 'json/preloadpackagertd'],
};

/// One step of the game folder's format from [from] to [to], with its
/// [kind], the [cook] steps, the [parts] and the [rewriters] it names, the
/// [seasons] whose overlays it touches, every season's for none, and a sentence that says what changed
/// ([why]). A refresh or a recook may also name rewriters. A remake names
/// those its seasons run, which are balanced and not remade.
/// [breaks] is false when a player of the format [from] still reads the
/// overlays it makes, as after a mark or a record that players ignore.
final class Migration {
  const Migration({
    required this.from,
    required this.to,
    required this.kind,
    required this.why,
    this.cook = const [],
    this.parts = const [],
    this.rewriters = const [],
    this.seasons,
    this.breaks = true,
  });

  final int from, to;
  final MigrationKind kind;
  final String why;
  final List<String> cook;
  final List<String> parts;
  final List<String> rewriters;
  final Set<String>? seasons;

  /// The ids of the seasons whose overlays the step touches.
  Set<String> get seasonIds =>
      seasons ?? {for (final s in gameDeclarations().seasons) s.id};
  final bool breaks;

  Map<String, Object?> toJson() => {
    'from': from,
    'to': to,
    'kind': kind.name,
    'breaks': breaks,
    if (cook.isNotEmpty) 'cook': cook,
    if (parts.isNotEmpty) 'parts': parts,
    if (rewriters.isNotEmpty) 'rewriters': rewriters,
    'seasons': seasonIds.toList()..sort(),
    'why': why,
  };
}

/// Every migration from format 0 to [gameFormat], in order.
const migrations = [
  Migration(
    from: 0,
    to: 1,
    kind: MigrationKind.mark,
    breaks: false,
    why:
        'Overlays record the format of their files. The folders made before '
        'are current against the commit rule of `game update --check`.',
  ),
  Migration(
    from: 1,
    to: 2,
    kind: MigrationKind.refresh,
    parts: ['materials', 'shaders'],
    cook: ['programs'],
    seasons: {'s2'}, // game-name: a past step of this season's overlays
    why:
        'Materials carry their glTF fields: the values functions of the fields '
        'that agents override, the vertex functions of the materials that '
        "move their vertices, the depth passes' vertex colour alpha, the "
        "cloth's lobe power, each member's conversion of an agent's value, "
        "the custom surfaces' moved transforms and the meshes' stored streams "
        'as `_STORED_<SEMANTIC>_<set>`. Every program that a draw takes is '
        "the app's: the shaders keep the keys of the episode's programs "
        '(keys.json) and no program, and the cook writes the library forms '
        'of mesh_clustered and the depth effects.',
  ),
  Migration(
    from: 1,
    to: 2,
    kind: MigrationKind.remake,
    rewriters: ['dropTextureSidecars'],
    seasons: {'s1'}, // game-name: a past step of this season's overlays
    why:
        "S1's episodes are made again whole. Materials carry their glTF "
        "fields from S1's material classification and S1's programs are the "
        "app's. S1's textures are described by their KTX2 files alone and "
        "the season's `.json` beside each goes. S1's slices carry what S2's "
        'do: the files of the preload packages, the overlays the Lua names, '
        "the particle maps' formats and the font pages as textures.",
  ),
  Migration(
    from: 2,
    to: 3,
    kind: MigrationKind.mark,
    breaks: false,
    why:
        'Each season records the content id of its files (`contents:`) and '
        'each episode the ids of the overlays beneath it with the files that '
        'it reads from them (`base:`, `cooked/base.json`) and whether its '
        'Metal bundles carry Metal libraries (`metal:`), which tell an '
        'overlay made over other files, as one copied from another computer. '
        'The migration writes the records as the folder stands and changes no '
        'game file.',
  ),
  Migration(
    from: 3,
    to: 4,
    kind: MigrationKind.rewrite,
    rewriters: ['ktx2Images'],
    why:
        'A converted texture is its KTX2 file alone. The PNGs of every level '
        "and layer and the fonts' pages as PNGs go, the glTF files name each "
        "texture's KTX2 file with `mimeType: image/ktx2`, and the episodes' "
        'asset lists, cooked scene records and preload schedules follow. The '
        'UI reads its textures and font pages from the KTX2 files.',
  ),
  Migration(
    from: 4,
    to: 5,
    kind: MigrationKind.mark,
    breaks: false,
    why:
        "An overlay's `metadata.yml` loses `slice:`, the arguments of `mcsm "
        "slice` that made it. The tools find an overlay's slice by its name "
        'in the declarations of the base game and the mods (`slices.yml`, '
        '`variants.yml`), and the manifest keeps the arguments as the record '
        "of the slice's making. No game file changes.",
  ),
  Migration(
    from: 5,
    to: 6,
    kind: MigrationKind.split,
    why:
        'Each episode with options is a base, which keeps the episode\'s '
        'name and holds the files that every option reads with the same '
        'bytes, and a layer per option over it, which the option\'s '
        '`overlay` gives. The base is not playable. The update splits each '
        'episode at its end from the overlays as they stand, with no '
        'slicing, and moves the runs\' records of a base to its default '
        'layer.',
  ),
  Migration(
    from: 6,
    to: 7,
    kind: MigrationKind.recook,
    cook: ['scenes', 'schedule'],
    breaks: false,
    seasons: {'s1'}, // game-name: a step of this season's cooked pools
    why:
        "Each unskinned primitive of S1's cooked pools holds the vertices "
        'from the least to the greatest index that it reads, and not every '
        "vertex of its glTF mesh. Town Fair's pool goes from 6.27 million "
        'vertices to 265,000. Players of format 6 read the new pools and '
        'players of format 7 read the old ones.',
  ),
];

/// The oldest format whose players read the overlays of [format]: the `to`
/// of the last migration up to [format] that breaks the players before it,
/// 0 without one. The tools write it as `compatible:` beside `format:`.
int compatibleWith(int format, {List<Migration> registry = migrations}) => [
  0,
  for (final m in registry)
    if (m.breaks && m.to <= format) m.to,
].reduce((a, b) => a > b ? a : b);

/// The oldest format the registry still migrates. An overlay below it is
/// remade from the installs.
const remakeBelow = 0;

/// prismarine's `cookVersion` that the cook of [gameFormat] writes. A pin of
/// prismarine that changes it needs a recook migration.
const formatCookVersion = 5;

/// The work that brings an overlay from [from] to [to]. It is one remake, or
/// the [parts] sliced again, then the [rewriters] and then the [cook] steps,
/// or nothing but the new format when [steps] are all marks.
typedef MigrationPlan = ({
  int from,
  int to,
  bool remake,
  List<String> parts,
  List<String> rewriters,
  List<String> cook,
  List<Migration> steps,
});

/// An overlay made by a newer version of the tools than these.
final class NewerFormat implements Exception {
  NewerFormat(this.overlay, this.format, this.current);
  final String overlay;
  final int format, current;

  @override
  String toString() =>
      '$overlay was made by a newer version of the tools (format $format, '
      'these write $current). Update the player or remake the overlay.';
}

/// Returns the plan of the overlay [overlay] of [season] at [format], or null
/// when it is current. A remake anywhere in the steps makes the plan that
/// remake alone, with the steps' rewriters when the overlay [isSeason], as a
/// season is balanced and not remade. Otherwise the refreshes' parts run
/// once in the order of their first step, then the rewriters once in that
/// order and the cook steps once in [cookSteps]' order.
/// Throws [NewerFormat] above [current].
MigrationPlan? planFor(
  String overlay,
  int format,
  String season, {
  List<Migration> registry = migrations,
  int current = gameFormat,
  int below = remakeBelow,
  bool isSeason = false,
}) {
  if (format == current) return null;
  if (format > current) throw NewerFormat(overlay, format, current);
  final steps = [
    for (final m in registry)
      if (m.from >= format &&
          m.to <= current &&
          (m.seasons?.contains(season) ?? true))
        m,
  ];
  final remake =
      format < below || steps.any((m) => m.kind == MigrationKind.remake);
  final parts = <String>{
    if (!remake)
      for (final m in steps)
        if (m.kind == MigrationKind.refresh) ...m.parts,
  };
  final rewriters = <String>{
    if (!remake || isSeason)
      for (final m in steps) ...m.rewriters,
  };
  final cook = {
    if (!remake)
      for (final m in steps) ...m.cook,
  };
  return (
    from: format,
    to: current,
    remake: remake,
    parts: parts.toList(),
    rewriters: rewriters.toList(),
    cook: [
      for (final c in cookSteps)
        if (cook.contains(c)) c,
    ],
    steps: steps,
  );
}

/// The kinds of [plan] as a line, such as `remake`, `mark` or
/// `refresh (textures); rewrite (dropTextureSidecars); recook (agents)`.
String planText(MigrationPlan plan) => plan.remake
    ? [
        'remake',
        if (plan.rewriters.isNotEmpty) 'rewrite (${plan.rewriters.join(', ')})',
      ].join('; ')
    : [
            if (plan.parts.isNotEmpty) 'refresh (${plan.parts.join(', ')})',
            if (plan.rewriters.isNotEmpty)
              'rewrite (${plan.rewriters.join(', ')})',
            if (plan.cook.isNotEmpty) 'recook (${plan.cook.join(', ')})',
          ]
          .join('; ')
          .ifEmpty(
            plan.steps.any((m) => m.kind == MigrationKind.split)
                ? 'split'
                : 'mark',
          );

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}

/// Returns the problems of [registry] as one chain from 0 to [current], such
/// as a gap, a step of more than one format, a kind without the steps it
/// runs or a step that the cook, the slicer or the rewriters do not know.
/// Empty when the chain is whole.
List<String> registryProblems({
  List<Migration> registry = migrations,
  int current = gameFormat,
}) {
  final out = <String>[];
  var at = 0;
  Migration? last;
  for (final m in registry) {
    final name = '${m.from} to ${m.to}';
    // Steps of one format for seasons of their own share it.
    final shares =
        last != null &&
        last.from == m.from &&
        last.to == m.to &&
        last.seasons != null &&
        m.seasons != null &&
        last.seasons!.intersection(m.seasons!).isEmpty;
    if (m.from != at && !shares) out.add('$name: follows format $at');
    last = m;
    if (m.to != m.from + 1) out.add('$name: not one format');
    at = m.to;
    for (final c in m.cook) {
      if (!cookSteps.contains(c)) out.add('$name: no cook step $c');
    }
    for (final p in m.parts) {
      if (!refreshFolders.containsKey(p)) out.add('$name: no slicer part $p');
    }
    for (final r in m.rewriters) {
      if (!game_rewrite.rewriters.containsKey(r)) {
        out.add('$name: no rewriter $r');
      }
    }
    switch (m.kind) {
      case MigrationKind.recook when m.cook.isEmpty:
        out.add('$name: a recook names no cook step');
      case MigrationKind.refresh when m.parts.isEmpty:
        out.add('$name: a refresh names no part');
      case MigrationKind.rewrite when m.rewriters.isEmpty:
        out.add('$name: a rewrite names no rewriter');
      case MigrationKind.rewrite when m.parts.isNotEmpty:
        out.add('$name: a rewrite names slicer parts');
      case MigrationKind.mark when m.breaks:
        out.add('$name: a mark cannot break the players before it');
      case MigrationKind.mark when m.rewriters.isNotEmpty:
        out.add('$name: a mark names rewriters');
      case MigrationKind.mark || MigrationKind.remake
          when m.cook.isNotEmpty || m.parts.isNotEmpty:
        out.add('$name: a ${m.kind.name} names steps it does not run');
      default:
    }
  }
  if (at != current) out.add('the chain ends at $at, the tools write $current');
  return out;
}
