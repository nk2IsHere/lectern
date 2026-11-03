// S2a slice probe: how far the runtime's loader gets with an S2 slice before
// S2c. Opens the manifest through SliceIndex (mcsm_chore), loads every
// chore, clip, prop clip, skeleton and prop record the manifest lists, looks
// up every voice line, then builds a GameSession and boots the treasure
// room's debug entry, printing where each step stops.
//
// dart --packages=<worktree>/.dart_tool/package_config.json load_check.dart <slice> [<debug script> <entry>]
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_chore/mcsm_chore.dart';
import 'package:mcsm_convert/mcsm_convert.dart' show readGlb;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:scene/scene.dart';

void main(List<String> args) {
  final root = args[0];
  final idx = SliceIndex(root);
  print(
    'manifest: season ${idx.season}, scene ${idx.sceneName}, '
    'episode set ${idx.episodeSet}, ${idx.manifestCount} agents, '
    '${idx.sceneList.length} scenes',
  );
  final m =
      jsonDecode(File('$root/manifest.json').readAsStringSync())
          as Map<String, Object?>;
  final files = (m['files'] as Map).cast<String, List>();
  final assets = (m['assets'] as List).cast<Map>();

  // One count per kind: loaded, missing (null), threw.
  void tally(String kind, Iterable<String> names, Object? Function(String) f) {
    var ok = 0, none = 0, bad = 0;
    String? firstBad;
    for (final n in names) {
      try {
        if (f(n) == null) {
          none++;
        } else {
          ok++;
        }
      } catch (e) {
        bad++;
        firstBad ??= '$n: $e';
      }
    }
    print(
      '$kind: $ok loaded, $none null, $bad threw'
      '${firstBad == null ? '' : ' (first: $firstBad)'}',
    );
  }

  String stem(String n) =>
      n.contains('.') ? n.substring(0, n.lastIndexOf('.')) : n;
  tally('chores', files['chore']!.cast<String>(), idx.chore);
  final clips = [
    for (final a in assets)
      if (a['kind'] == 'animation' && a['status'] == 'converted')
        (a['source'] as String, a['skeleton'] as String?),
  ];
  tally('clips', [for (final (anm, skl) in clips) '$anm|${skl ?? ''}'], (k) {
    final [anm, skl] = k.split('|');
    return skl.isEmpty ? idx.propClip(anm) : idx.clip(stem(skl), anm);
  });
  tally('skeletons', files['skl']!.cast<String>().map(stem), idx.skeleton);
  tally('props', files['prop']!.cast<String>(), idx.prop);
  tally(
    'agent keys',
    idx.allAgents.map((a) => a.name),
    (n) => idx.agent(n)?.name,
  );

  // Each scene document: it parses, every prefab it instances is on disk,
  // and every override addresses a node its GLB has (the realize itself
  // needs the player's GPU context).
  for (final sc in idx.sceneList) {
    // A scene slice's main scene has no `fscene` key; its document is at
    // the usual path.
    final path = sc.fscene ?? 'scenes/${stem(sc.name)}.fscene';
    if (!File('$root/$path').existsSync()) continue;
    final doc = readFscene(File('$root/$path').readAsStringSync());
    var prefabs = 0, missing = 0, badTargets = 0;
    final glbNodes = <String, int>{};
    for (final n in doc.nodes.values) {
      final inst = n.instance;
      if (inst == null) continue;
      prefabs++;
      final glb = File('$root/scenes/${inst.source.key}');
      if (!glb.existsSync()) {
        missing++;
        continue;
      }
      final count = glbNodes.putIfAbsent(
        glb.path,
        () => (readGlb(glb.readAsBytesSync()).json['nodes'] as List).length,
      );
      for (final o in inst.overrides) {
        if (o.target.index >= count) badTargets++;
      }
    }
    print(
      '$path: ${doc.nodes.length} nodes, $prefabs prefab instances '
      '(${glbNodes.length} GLBs), $missing missing, $badTargets overrides '
      'past their GLB',
    );
  }

  if (args.length < 3) return;
  try {
    final s = GameSession(root, log: (_) {}, timeSeed: fixedTimeSeed);
    print('GameSession: built (season ${s.season.name})');
    s.bootDebugEntry(s.bootEpisodeSet, args[1], args[2]);
    for (var i = 0; i < 30; i++) {
      s.tick(1 / 30);
    }
    print('GameSession: booted and ticked 1 s');
  } catch (e, st) {
    print('GameSession stops: $e');
    print(st.toString().split('\n').take(6).join('\n'));
  }
}
