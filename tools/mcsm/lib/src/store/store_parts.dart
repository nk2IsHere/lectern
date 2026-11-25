import 'dart:convert';
import 'dart:io';

import 'store.dart';

/// The part of an episode a path belongs to: its top folder (the slicer
/// writes each kind of asset into its own), or `episode` for the files at
/// the top (the manifest, boot, resource sets).
String partOf(String path) {
  final i = path.indexOf('/');
  return i < 0 ? 'episode' : path.substring(0, i);
}

/// The code that makes each part, as paths of the repository: a change
/// under any of them since a part's stamp makes the part stale. Every part
/// is also made by the slicer's common code ([common]). The table errs
/// wide: a part listed stale needlessly costs a refresh, one missed a wrong
/// asset.
const partSources = <String, List<String>>{
  'audio': [
    'tools/mcsm/lib/src/slice/slice_audio.dart',
    'tools/mcsm/lib/src/slice/slice_audio_out.dart',
    'tools/mcsm/lib/src/slice/bank_map.dart',
    'packages/fmod_bank',
  ],
  'textures': ['tools/mcsm/lib/src/slice/slice_textures.dart'],
  'meshes': [
    'tools/mcsm/lib/src/slice/slice_drawable.dart',
    'tools/mcsm/lib/src/slice/slice_materials.dart',
    'tools/mcsm/lib/src/convert',
  ],
  'rigs': ['tools/mcsm/lib/src/slice/slice_rigs.dart'],
  'animations': ['tools/mcsm/lib/src/slice/slice_clips.dart'],
  'shaders': [
    'tools/mcsm/lib/src/slice/slice_shaders.dart',
    'tools/mcsm/lib/src/slice/slice_programs.dart',
    'tools/mcsm/lib/src/slice/shader_bundle.dart',
    'tools/mcsm/lib/src/slice/shader_native.dart',
    'tools/mcsm/lib/src/slice/shader_material_values.dart',
    'tools/mcsm/lib/src/slice/shader_frame_s2.g.dart',
  ],
  'materials': ['tools/mcsm/lib/src/slice/slice_materials.dart'],
  'particles': ['tools/mcsm/lib/src/slice/slice_particles.dart'],
  'enlighten': [
    'tools/mcsm/lib/src/slice/slice_enlighten.dart',
    'packages/mcsm_enlighten',
  ],
  'scripts': [
    'tools/mcsm/lib/src/slice/slice_scripts.dart',
    'tools/mcsm/lib/src/slice/slice_lua_files.dart',
    'tools/mcsm/lib/src/slice/lua_names.dart',
  ],
  'scenes': [
    'tools/mcsm/lib/src/slice/slice_fscene_out.dart',
    'packages/mcsm_slice_scene',
  ],
  'cooked': ['tools/mcsm/lib/src/cook', 'packages/mcsm_look'],
};

/// What every part is made by.
const common = [
  'tools/mcsm/lib/src/slice/slice_job.dart',
  'tools/mcsm/lib/src/slice/slice_season.dart',
  'tools/mcsm/lib/src/slice/slice_episode.dart',
  'tools/mcsm/lib/src/slice/slice_manifest.dart',
  'tools/mcsm/lib/src/slice/slice_records.dart',
  'packages/mcsm_convert',
  'packages/telltale',
];

/// An episode's part stamps (`<season>/<episode>.parts.json` beside its
/// map): per part the commit whose slicer made it and when it was taken in;
/// a part without a known commit is `unknown`.
extension StoreParts on Store {
  String partsPath(String episode) => '$root/$episode.parts.json';

  Map<String, Map<String, String>> readStamps(String episode) {
    final f = File(partsPath(episode));
    if (!f.existsSync()) return {};
    return {
      for (final MapEntry(:key, :value)
          in (jsonDecode(f.readAsStringSync()) as Map).entries)
        key as String: (value as Map).cast<String, String>(),
    };
  }

  /// Stamps [episode]'s parts that hold [paths] with [commit] (or every part
  /// of its map when [paths] is null).
  void stamp(String episode, String commit, {Iterable<String>? paths}) {
    final stamps = readStamps(episode);
    final parts = {
      for (final p in paths ?? readMap(episode).map((e) => e.path)) partOf(p),
    };
    final now = DateTime.now().toUtc().toIso8601String();
    for (final part in parts) {
      stamps[part] = {'commit': commit, 'taken': now};
    }
    final sorted = Map.fromEntries(
      stamps.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
    File(partsPath(episode)).writeAsStringSync(
      '${const JsonEncoder.withIndent('  ').convert(sorted)}\n',
    );
  }

  /// [episode]'s parts that a change in [repo] since their stamp makes
  /// stale, each with the commits that touch its code; parts stamped
  /// `unknown` are listed as such.
  Future<Map<String, List<String>>> stale(String episode, String repo) async {
    final out = <String, List<String>>{};
    final stamps = readStamps(episode);
    final parts = {for (final e in readMap(episode)) partOf(e.path)};
    for (final part in parts.toList()..sort()) {
      final commit = stamps[part]?['commit'] ?? 'unknown';
      if (commit == 'unknown') {
        out[part] = ['unstamped'];
        continue;
      }
      final r = await Process.run('git', [
        '-C',
        repo,
        'log',
        '--format=%h %s',
        '$commit..HEAD',
        '--',
        ...common,
        ...?partSources[part],
      ]);
      if (r.exitCode != 0) {
        out[part] = ['git: ${(r.stderr as String).trim()}'];
        continue;
      }
      final lines = [
        for (final l in (r.stdout as String).split('\n'))
          if (l.trim().isNotEmpty) l,
      ];
      if (lines.isNotEmpty) out[part] = lines;
    }
    return out;
  }
}
