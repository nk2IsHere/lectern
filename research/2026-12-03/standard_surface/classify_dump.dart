// Writes the A/B pairs of the standard surface classifier for one overlay.
// Each Mesh material CRC with a native body has its record mapped to the
// standard fields (standardFields). At one key per light model that the
// material is drawn with, the pair is the slice's program (a) and the same
// program with the standard surface in place of the generated one (b).
//   dart research/2026-12-03/standard_surface/classify_dump.dart \
//       <overlay dir> <draws.tsv or -> <out dir>
// <draws.tsv> holds the Mesh draws of a route per program (README.md).
// <out>/<crc>/<key>.{a,b}.frag hold the pairs and <out>/crcs.json the
// mapping, the keys and the draws of each CRC.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// The key's features that choose the light of a draw.
const lightBits = [
  'LGT_TEXTURE',
  'ENV_LIGHTING',
  'CIN_LIGHTING',
  'ENV_KEY_LIGHT',
  'ENV_KEY_LIGHT_SHADOW',
  'ENV_LIGHT_2X',
  'ENV_LIGHT_3X',
  'ENL_TEXTURE',
];

void main(List<String> args) {
  final dir = args[0], out = args[2];
  final draws = _draws(args[1]);
  final standard = File(
    '${File.fromUri(Platform.script).parent.path}/'
    '../../../packages/mcsm_convert/lib/effects/standard_surface.glsl',
  ).readAsStringSync();

  // The records of each pass-0 CRC.
  final records = <String, List<Map<String, Object?>>>{};
  final sm = SliceMaterials(dir);
  for (final f in sm.files()) {
    for (final r in sm.of(f)) {
      final slot = ((r['slots'] as Map)['0'] as Map?)?.cast<String, Object?>();
      if (slot == null) continue;
      for (final p in (slot['passes'] as List).cast<Map>()) {
        if (p['pass'] == 0) (records[p['crc'] as String] ??= []).add(slot);
      }
    }
  }

  // The pixel stage files of each CRC by key.
  final stages = <String, Map<String, String>>{};
  for (final e in overlayEntries(
    dir,
    'shaders/programs/Mesh',
    recursive: true,
  )) {
    final m = RegExp(
      r'^shaders/programs/(Mesh/\d+/([0-9a-f]{16})\.(q0\.s\w+\.d\w+)\.p0\.frag)$',
    ).firstMatch(e.rel);
    if (m != null) (stages[m[2]!] ??= {})[m[3]!] = m[1]!;
  }

  final summary = <String, Object?>{};
  for (final MapEntry(key: crc, value: keys) in stages.entries) {
    final slots = records[crc];
    final first = overlayGameFile(
      dir,
      'shaders/programs/${keys.values.first}',
    )!.readAsString();
    final include = RegExp(
      r'#include "(Mesh/bodies/\w+\.glsl)"',
    ).firstMatch(first);
    // Draws of this material by key, the main pass and the others.
    final drawn = <String, int>{};
    for (final MapEntry(key: program, value: n) in draws.entries) {
      final m = RegExp(
        '/$crc\\.(q0\\.s\\w+\\.d\\w+)\\.p0\\.frag\$',
      ).firstMatch(program);
      if (m != null) drawn[m[1]!] = (drawn[m[1]!] ?? 0) + n;
    }
    if (slots == null || include == null) {
      summary[crc] = {
        'refusal': slots == null ? 'no record' : 'translated',
        'materials': 0,
        'draws': drawn.values.fold<int>(0, (a, b) => a + b),
      };
      continue;
    }
    final body = overlayGameFile(
      dir,
      'shaders/programs/${include[1]}',
    )!.readAsString();
    final cut = body.indexOf('// The Mesh effect');
    final from = body.indexOf(
      RegExp(
        r'^#define SURFACE|^vec3 surfaceNormal|^void surface\(',
        multiLine: true,
      ),
      cut,
    );
    final to = body.indexOf('#ifndef SURF', from);
    final part = body.substring(from, to);
    final slot = slots.first;
    final fit = standardFields(part, slot);

    String model(String key) {
      final t = overlayGameFile(
        dir,
        'shaders/programs/${keys[key]}',
      )!.readAsString();
      return [
        for (final b in lightBits)
          if (t.contains('#define $b\n')) b,
      ].join('+');
    }

    final chosen = <String, (String, int)>{};
    if (drawn.isNotEmpty) {
      for (final MapEntry(key: k, value: n) in drawn.entries) {
        if (!keys.containsKey(k)) continue;
        final lm = model(k);
        if ((chosen[lm]?.$2 ?? -1) < n) chosen[lm] = (k, n);
      }
    } else {
      // A material that the route does not draw takes the key with the most
      // light and the plainest key.
      final byLight = keys.keys.toList()
        ..sort((a, b) => model(b).length.compareTo(model(a).length));
      chosen[model(byLight.first)] = (byLight.first, 0);
      chosen[model(byLight.last)] = (byLight.last, 0);
    }

    final entry = <String, Object?>{
      'materials': slots.length,
      'draws': drawn.values.fold<int>(0, (a, b) => a + b),
      'keys': {
        for (final MapEntry(:key, :value) in chosen.entries)
          value.$1: {'light': key, 'draws': value.$2},
      },
    };
    summary[crc] = entry;
    if (fit.fields == null) {
      entry['refusal'] = fit.refusal;
      continue;
    }
    final fields = fit.fields!;
    final values = body.substring(0, cut);
    final register = RegExp(r'cb(\d+)\.data').firstMatch(values)?[1];
    final rows = (slot['rows'] as List).cast<int>();
    final main =
        register != null &&
        RegExp(
          'uniform BufferMaterialMain \\{[^}]*\\} cb$register;',
        ).hasMatch(first);
    final pre = preShaderInputs(values, ((main ? rows[1] : rows[0]) + 3) ~/ 4);
    entry['lighting'] = fields.lighting;
    entry['textures'] = fields.textures;
    entry['values'] = {
      for (final MapEntry(:key, :value) in fields.values.entries)
        key: parameterKeys(slot, value, pre).toList()..sort(),
    };
    final standardBody =
        '${body.substring(0, from)}${fields.binding}$standard\n${body.substring(to)}';
    for (final (key, _) in chosen.values) {
      final stage = overlayGameFile(
        dir,
        'shaders/programs/${keys[key]}',
      )!.readAsString();
      final at = RegExp(r'#include "Mesh/bodies/\w+\.glsl"').firstMatch(stage)!;
      final head = stage.substring(0, at.start);
      final tail = stage.substring(at.end);
      final d = Directory('$out/$crc')..createSync(recursive: true);
      File('${d.path}/$key.a.frag').writeAsStringSync('$head$body$tail');
      File(
        '${d.path}/$key.b.frag',
      ).writeAsStringSync('$head$standardBody$tail');
    }
  }
  File(
    '$out/crcs.json',
  ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(summary));
  final standardCount = summary.values
      .where((e) => (e as Map)['lighting'] != null)
      .length;
  print('${summary.length} CRCs, $standardCount mapped to the standard fields');
}

/// The draws of each pixel program in the `draw` lines of a tally.
Map<String, int> _draws(String path) {
  final out = <String, int>{};
  if (path == '-') return out;
  for (final line in File(path).readAsLinesSync()) {
    final f = line.split('\t');
    if (f.length == 4 && f[1] == 'draw') {
      out[f[3]] = (out[f[3]] ?? 0) + int.parse(f[0]);
    }
  }
  return out;
}
