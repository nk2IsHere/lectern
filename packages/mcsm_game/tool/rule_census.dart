// Counts, per season, the data features and Lua calls that decide whether a
// season's data reaches an engine rule or a binding traced in one exe only
// (the one engine design in docs/superpowers/specs, "The census"). It reads
// the converted game folder, either form, and starts no session.
//
// dart run tool/rule_census.dart [--game=<game folder>] [--json]
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart' show hex64, symbolOfLua;
import 'package:mcsm_paths/mcsm_paths.dart';

/// The playable overlays of each season in the game folder.
const seasonOverlays = {
  's1': [
    'adv_forestTreehouse',
    'ep101', 'ep102', 'ep103', 'ep104', //
    'ep105', 'ep106', 'ep107', 'ep108',
  ],
  's2': [
    'adv_orderHallTreasureRoom201',
    'ep201',
    'ep202',
    'ep203',
    'ep204',
    'ep205',
  ],
};

/// Lua functions whose calls decide a rule, by the rule.
const ruleCalls = {
  'sceneAgentPriorities': ['SceneSetAgentPriorities'],
  'aspectSetForces': ['RenderSetAspectRatio'],
  'preloadEndCallbacks': ['ScenePreload'],
  'keyCallbacksDieWithAgent': ['PropertyAddKeyCallback'],
  'walkSpeedWithoutSource': ['AgentGetForwardAnimVelocity'],
};

/// The names bound for Minecraft2.exe only that GameApp.exe's list also has
/// (the design's inventory, R2).
const sharedNames = [
  'AgentEnableMover',
  'AgentImportAgentPropertyKeyValues',
  'AgentIsAncestor',
  'AgentRotateToWorld',
  'ControllerFind',
  'CursorGetPointOnAgent',
  'DlgNodeGetNextNode',
  'FileExists',
  'FileGetExtension',
  'GameMode',
  'IsUserSignedIn',
  'NetworkAPICloudCheckLocalSize',
  'RenderLightmaps',
  'ResourceSetGetAll',
  'SceneGetAgentSceneProps',
  'SceneGetSceneCamera',
  'ScriptManagerSetCurrentScriptName',
  'SoundPlayEventByGuid',
  'VectorNegate',
];

/// Property keys whose presence decides a rule, by the rule.
const ruleKeys = {
  'pathWalkRadius': ['Walk Radius'],
  'blendGraphWalkers': ['Locomotion Blend Graph Manager'],
};

void main(List<String> args) {
  final game =
      args
          .where((a) => a.startsWith('--game='))
          .map((a) => a.substring(7))
          .firstOrNull ??
      gameDir();
  final out = <String, Map<String, Object?>>{};
  for (final MapEntry(key: season, value: overlays) in seasonOverlays.entries) {
    final slices = [
      for (final o in overlays)
        if (File('$game/$o/metadata.yml').existsSync()) '$game/$o',
    ];
    stderr.writeln('$season: ${slices.length} overlays');
    out[season] = _census(slices);
  }
  if (args.contains('--json')) {
    stdout.writeln(const JsonEncoder.withIndent(' ').convert(out));
    return;
  }
  for (final MapEntry(key: season, value: c) in out.entries) {
    stdout.writeln('== $season');
    for (final MapEntry(:key, :value) in c.entries) {
      stdout.writeln('$key: ${jsonEncode(value)}');
    }
  }
}

/// The counts of every question over [slices], each file counted once by
/// its path.
Map<String, Object?> _census(List<String> slices) {
  final seen = <String>{};
  Iterable<(String, String)> texts(String folder, bool Function(String) take) =>
      [
        for (final s in slices)
          for (final e in sliceEntries(s, folder, recursive: true))
            if (e.file != null && take(e.rel) && seen.add(e.rel))
              (e.rel, e.file!.readAsString()),
      ];

  final calls = <String, int>{};
  final sites = <String, Set<String>>{};
  final callNames = {...ruleCalls.values.expand((n) => n), ...sharedNames};
  final call = RegExp(r'\b([A-Za-z_][A-Za-z0-9_]*)\s*\(');
  final guid = RegExp(
    r'\{[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-'
    r'[0-9A-Fa-f]{12}\}',
  );
  var guidFlows = 0;
  for (final (rel, text) in [
    ...texts('scripts/view', (r) => r.endsWith('.lua')),
    ...texts('flows', (r) => r.endsWith('.flow.json')),
  ]) {
    for (final m in call.allMatches(text)) {
      if (!callNames.contains(m[1])) continue;
      calls[m[1]!] = (calls[m[1]!] ?? 0) + 1;
      (sites[m[1]!] ??= {}).add(rel.substring(rel.lastIndexOf('/') + 1));
    }
    if (rel.endsWith('.flow.json') && guid.hasMatch(text)) guidFlows++;
  }

  final keyHex = {
    for (final k in ruleKeys.values.expand((n) => n))
      k: '"\$sym": "${hex64(symbolOfLua(k))}"',
  };
  final keys = <String, int>{};
  var idleGuides = 0;
  for (final (rel, text) in texts('json/prop', (r) => r.endsWith('.json'))) {
    if (rel.toLowerCase().endsWith('-idles.prop.json')) idleGuides++;
    for (final MapEntry(:key, :value) in keyHex.entries) {
      if (text.contains(value)) keys[key] = (keys[key] ?? 0) + 1;
    }
  }

  var mirrored = 0, chores = 0;
  final camel = RegExp(r'^audio_[a-z]+Interface_');
  final camelAgents = <String>{};
  for (final (_, text) in texts('json/chore', (r) => r.endsWith('.json'))) {
    chores++;
    final root = (jsonDecode(text) as Map)['root'] as Map;
    final extra = root[r'$extra'] as Map? ?? const {};
    for (final r in (extra['resources'] as List? ?? const []).cast<Map>()) {
      if (((r['mFlags'] as int? ?? 0) & 0x10000) != 0) mirrored++;
    }
    for (final a in (extra['agents'] as List? ?? const []).cast<Map>()) {
      final n = '${a['mAgentName']}';
      if (camel.hasMatch(n)) camelAgents.add(n);
    }
  }

  return {
    'calls': {for (final n in callNames.toList()..sort()) n: calls[n] ?? 0},
    'callSites': {
      for (final n in callNames.toList()..sort())
        if (sites[n] case final f?) n: f.toList()..sort(),
    },
    'propsWithKey': {for (final k in keyHex.keys) k: keys[k] ?? 0},
    'idleGuides': idleGuides,
    'flowsWithBracedGuids': guidFlows,
    'chores': chores,
    'mirroredResources': mirrored,
    'camelAudioInterfaceAgents': camelAgents.toList()..sort(),
  };
}
