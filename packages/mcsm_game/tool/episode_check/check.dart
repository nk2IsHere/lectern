import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart';

import 'files.dart';
import 'probe.dart';
import 'report.dart';

part 'audio_step.dart';
part 'boot_step.dart';
part 'census_step.dart';
part 'probes_step.dart';
part 'reslice_step.dart';
part 'slice_step.dart';

/// One episode check: the options and what its steps share (the slice,
/// its manifest and names, and the report being written).
class EpisodeCheck {
  EpisodeCheck(this.args);
  final List<String> args;

  late final int number;
  late final String set, season, repo, install;
  late final Set<String> steps;
  late final Directory out;
  late final int jobs;
  late final Map<String, Object?> report;
  late final List<String> broken, check;
  late String slice;
  late final Map manifest;
  late final Map<String, String> symbols;
  late final Map<String, Set<String>> sliceFiles;
  late final List<String> scenes3d;
  late final Set<String> sceneScripts;

  Future<void> run() async {
    final positional = [
      for (final a in args)
        if (!a.startsWith('--')) a,
    ];
    if (positional.isEmpty) {
      stderr.writeln('usage: episode_check.dart <episode> [options]');
      exit(64);
    }
    number = int.parse(
      RegExp(r'(\d+)$').firstMatch(positional.first)!.group(1)!,
    );
    set = positional.first.startsWith('Minecraft')
        ? positional.first
        : 'Minecraft$number';
    // Episode 1xx is S1's, 2xx S2's.
    season = 's${number ~/ 100}';
    repo = repoRoot();
    steps = (opt('only') ?? 'slice,audio,boot,census,menu,newgame')
        .split(',')
        .toSet();
    final stamp = DateTime.now()
        .toIso8601String()
        .replaceAll(RegExp(r'[:.]'), '')
        .substring(0, 15);
    out = Directory(
      opt('out') ?? mcsmPath('work/episode-check/ep$number-$stamp'),
    )..createSync(recursive: true);
    install = opt('install') ?? '$repo/$season';
    jobs = int.parse(opt('jobs') ?? '1');
    report = <String, Object?>{
      'episode': number,
      'set': set,
      'started': DateTime.now().toIso8601String(),
    };
    broken = <String>[];
    // Worth a look, not known broken (a static call site may be guarded by
    // a platform test: IsUserSignedIn under IsPlatformXboxOne).
    check = <String>[];
    await _reslice();
    report['slice'] = slice;
    if (!File('$slice/manifest.json').existsSync()) {
      broken.add('no slice at $slice');
      writeReport(out, report, broken, check);
      exit(1);
    }
    manifest =
        jsonDecode(overlayGameFile(slice, 'manifest.json')!.readAsString())
            as Map;
    symbols = {
      for (final MapEntry(:key, :value)
          in ((sliceRecord(slice, 'symbols') as Map?) ?? const {}).entries)
        '$key'.toLowerCase(): '$value',
    };
    sliceFiles = <String, Set<String>>{};
    for (final a in sliceAssets(slice)) {
      if (a['type'] case final String t) {
        (sliceFiles[t] ??= {}).add('${a['source']}'.toLowerCase());
      }
    }
    scenes3d = [
      for (final s in manifest['scenes'] as List)
        if ((s as Map)['kind'] == '3d') '${s['name']}',
    ];
    // The episode's own scripts: each 3D scene's (adv_skylandTown →
    // SkylandTown.lua), besides its dialogs (flows/).
    sceneScripts = {
      for (final s in scenes3d)
        if (RegExp(r'^adv_(.)(.*)\.scene$').firstMatch(s) case final m?)
          '${m[1]!.toUpperCase()}${m[2]}.lua'.toLowerCase(),
    };
    if (steps.contains('slice')) _sliceStep();
    if (steps.contains('audio')) _audioStep();
    if (steps.contains('boot')) _bootStep();
    if (steps.contains('census')) _censusStep();
    await _probes();
    report['finished'] = DateTime.now().toIso8601String();
    writeReport(out, report, broken, check);
    say('report: ${out.path}/report.md (${broken.length} broken)');
    exit(0);
  }

  String? opt(String k) => [
    for (final a in args)
      if (a.startsWith('--$k=')) a.substring(k.length + 3),
  ].firstOrNull;

  void say(String m) => stdout.writeln('[episode_check] $m');

  String keyName(Object? k) => switch (k) {
    {'name': final String n} => n,
    {r'$sym': final String s} => symbols[s.toLowerCase()] ?? s,
    _ => '$k',
  };
}
