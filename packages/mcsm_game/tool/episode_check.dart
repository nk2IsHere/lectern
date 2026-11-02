// The episode check: one unattended command that brings an episode up to
// the state an agent hands to the user, and writes one report of what is
// broken (docs/memory/status-episode-check.md).
//
// dart run tool/episode_check.dart <episode> [options]
//   <episode>            105, ep105 or Minecraft105
//   --slice=<dir>        the slice to check (default:
//                        $MCSM_DATA/converted/<season>/slices/ep<n>, the
//                        season from the number: 1xx s1, 2xx s2)
//   --reslice=<root>     slice the episode first (mcsm slice --episode
//                        --views) into <root>/slices/ep<n>, then check that
//   --install=<dir>      the game install (default <repo>/<season>): the slicing,
//                        and which files named by string the install has
//   --out=<dir>          report dir (default
//                        $MCSM_DATA/work/episode-check/ep<n>-<stamp>)
//   --only=<steps>       a comma list of slice,audio,boot,census,menu,newgame
//                        (default: all)
//   --jobs=<n>           probes at once (default 1; each takes ~1–2 GB)
//   --entry-limit=<s>    game seconds per debug-menu entry (default 400)
//   --newgame-limit=<s>  game seconds per new game (default 2400)
//   --prefer-A=<list>, --prefer-B=<list>
//                        episode_probe --prefer for the new games (a
//                        puzzle's order: agent[:verb],…); default from
//                        tool/episode_check_hints.json
//
// Steps:
//   slice    manifest/audit counts, unresolved and clip gaps by reason,
//            warnings, and files the episode's Lua and dialogs name by
//            string that the slice lacks (with --install: whether the
//            install has them at all)
//   audio    the banks the bank maps and scenes want against the slice's,
//            and every event the slice's chores, props, dialogs and Lua
//            name that no sliced bank defines
//   boot     the set config (number, title, first script), the recap's
//            adv_previouslyOn* copies, the shipped choice logs, and the
//            previous episodes' persistent.prop keys as choice sets A and
//            B leave them
//   census   engine names the episode's scripts and dialogs call that we
//            don't bind
//   menu     every debug-menu entry entered headless as the launcher does
//            (episode_probe --scene --command --freewalk --combat): crashes,
//            unbound names,
//            ScriptErrors, missing files, where it stopped
//   newgame  a new game with choices A and B, the free-walk driver, combat
//            and the QTE autopilot, as far as it goes
//
// Writes <out>/report.md and <out>/report.json, plus each probe's own
// output under <out>/menu/ and <out>/newgame/. Run it under
// data/work/coordinator/heavy.sh: it is a long, heavy step.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart';

Future<void> main(List<String> args) async {
  String? opt(String k) => [
    for (final a in args)
      if (a.startsWith('--$k=')) a.substring(k.length + 3),
  ].firstOrNull;
  final positional = [
    for (final a in args)
      if (!a.startsWith('--')) a,
  ];
  if (positional.isEmpty) {
    stderr.writeln('usage: episode_check.dart <episode> [options]');
    exit(64);
  }
  final number = int.parse(
    RegExp(r'(\d+)$').firstMatch(positional.first)!.group(1)!,
  );
  final set = positional.first.startsWith('Minecraft')
      ? positional.first
      : 'Minecraft$number';
  // Episode 1xx is S1's, 2xx S2's.
  final season = 's${number ~/ 100}';
  final repo = _repoRoot();
  final steps = (opt('only') ?? 'slice,audio,boot,census,menu,newgame')
      .split(',')
      .toSet();
  final stamp = DateTime.now()
      .toIso8601String()
      .replaceAll(RegExp(r'[:.]'), '')
      .substring(0, 15);
  final out = Directory(
    opt('out') ?? mcsmPath('work/episode-check/ep$number-$stamp'),
  )..createSync(recursive: true);
  final install = opt('install') ?? '$repo/$season';
  final jobs = int.parse(opt('jobs') ?? '1');
  final report = <String, Object?>{
    'episode': number,
    'set': set,
    'started': DateTime.now().toIso8601String(),
  };
  final broken = <String>[];
  // Worth a look, not known broken (a static call site may be guarded by
  // a platform test: IsUserSignedIn under IsPlatformXboxOne).
  final check = <String>[];
  void say(String m) => stdout.writeln('[episode_check] $m');

  // --- slice ---
  var slice = opt('slice') ?? convertedSlice('ep$number', season: season);
  if (opt('reslice') case final String root) {
    say('slicing $set into $root …');
    final sw = Stopwatch()..start();
    final r = await Process.run(
      'dart',
      [
        'run',
        'tools/mcsm/bin/mcsm.dart',
        'slice',
        install,
        '--episode=$set',
        '--out=$root',
        '--views',
      ],
      workingDirectory: repo,
      // The slicer finds unluac.jar under MCSM_DATA: a worktree without a
      // .env would look in its own data/ and write no script views.
      environment: {'MCSM_DATA': mcsmData()},
    );
    File('${out.path}/slice.log').writeAsStringSync('${r.stdout}${r.stderr}');
    report['reslice'] = {
      'exitCode': r.exitCode,
      'seconds': sw.elapsed.inSeconds,
      'summary': '${r.stdout}'.trim().split('\n').lastOrNull,
    };
    if (r.exitCode != 0) broken.add('slicing exited ${r.exitCode} (slice.log)');
    slice = '$root/slices/ep$number';
    // How to make it again (every live slice carries one).
    if (r.exitCode == 0 && Directory(slice).existsSync()) {
      final head = await Process.run('git', [
        'log',
        '-1',
        '--format=%h',
      ], workingDirectory: repo);
      File('$slice/RESLICE_COMMAND.txt').writeAsStringSync(
        'dart run tools/mcsm/bin/mcsm.dart slice $season --episode=$set '
        '--out=\$MCSM_DATA/converted/$season --views\n'
        '# ${DateTime.now().toIso8601String().substring(0, 10)} '
        '(${'${head.stdout}'.trim()}, by tool/episode_check.dart): '
        '${(report['reslice'] as Map)['summary']}\n',
      );
    }
  }
  report['slice'] = slice;
  if (!File('$slice/manifest.json').existsSync()) {
    broken.add('no slice at $slice');
    _write(out, report, broken, check);
    exit(1);
  }
  final manifest = _json('$slice/manifest.json') as Map;
  final symbols = {
    for (final MapEntry(:key, :value)
        in ((_jsonOr('$slice/symbols.json') ?? const {}) as Map).entries)
      '$key'.toLowerCase(): '$value',
  };
  String keyName(Object? k) => switch (k) {
    {'name': final String n} => n,
    {r'$sym': final String s} => symbols[s.toLowerCase()] ?? s,
    _ => '$k',
  };
  final sliceFiles = <String, Set<String>>{
    for (final MapEntry(:key, :value) in (manifest['files'] as Map).entries)
      '$key': {for (final f in value as List) '$f'.toLowerCase()},
  };
  final scenes3d = [
    for (final s in manifest['scenes'] as List)
      if ((s as Map)['kind'] == '3d') '${s['name']}',
  ];
  // The episode's own scripts: each 3D scene's (adv_skylandTown →
  // SkylandTown.lua), besides its dialogs (flows/).
  final sceneScripts = {
    for (final s in scenes3d)
      if (RegExp(r'^adv_(.)(.*)\.scene$').firstMatch(s) case final m?)
        '${m[1]!.toUpperCase()}${m[2]}.lua'.toLowerCase(),
  };

  if (steps.contains('slice')) {
    say('slice: counts, audit, files named by string');
    final assets = (manifest['assets'] as List).cast<Map>();
    final byStatus = <String, int>{};
    for (final a in assets) {
      byStatus.update('${a['status']}', (n) => n + 1, ifAbsent: () => 1);
    }
    final unresolved = (manifest['unresolved'] as List).cast<Map>();
    final byReason = <String, int>{};
    for (final u in unresolved) {
      final r = '${u['reason']}'.startsWith('not in scene ')
          ? 'not in scene (${'${u['reason']}'.contains('runtime-only') ? 'runtime-only' : 'other scene'})'
          : '${u['reason']}';
      byReason.update(r, (n) => n + 1, ifAbsent: () => 1);
    }
    final audit = _jsonOr('$slice/audit.json') as Map?;
    final failed = [
      for (final a in assets)
        if (a['status'] != 'converted') '${a['source']} (${a['status']})',
    ];
    final warnings = [for (final w in manifest['warnings'] as List) '$w'];
    // Files the Lua and the dialogs name by string ("x.chore",
    // "adv_y.wbox"): the slicer must collect them, or the game finds
    // nothing at run time.
    final named = <String, Set<String>>{};
    final lit = RegExp(
      r'''(?<=["'])([\w\-]+\.(chore|anm|wbox|d3dtx|prop|dlog|scene|landb|d3dmesh|skl|style|particle|font|imap|amap|lua))(?=\\?["'])''',
      caseSensitive: false,
    );
    for (final dir in ['scripts/view', 'flows']) {
      final d = Directory('$slice/$dir');
      if (!d.existsSync()) continue;
      for (final f in d.listSync().whereType<File>()) {
        final src = f.uri.pathSegments.last;
        for (final m in lit.allMatches(f.readAsStringSync())) {
          named.putIfAbsent(m[1]!, () => {}).add(src);
        }
      }
    }
    final scriptsIndex = <String>{
      for (final f in Directory('$slice/scripts').listSync().whereType<File>())
        f.uri.pathSegments.last.toLowerCase().replaceAll('.luac', '.lua'),
    };
    bool inSlice(String name) {
      final ext = name.substring(name.lastIndexOf('.') + 1).toLowerCase();
      if (ext == 'lua') return scriptsIndex.contains(name.toLowerCase());
      return sliceFiles[ext]?.contains(name.toLowerCase()) ?? false;
    }

    final notInBoot = {
      for (final u in unresolved)
        if (u['reason'] == 'named, but not in this boot')
          '${u['ref']}'.toLowerCase(),
    };
    // Files GameApp.exe can't load (a class it has no description for):
    // missing to the game as to the slice, so not a slicer gap.
    final exeCannotLoad = {
      for (final u in unresolved)
        if ('${u['reason']}'.startsWith('exe cannot load'))
          '${u['ref']}'.toLowerCase(): '${u['reason']}',
    };
    GameVfs? vfs;
    if (Directory(install).existsSync()) {
      try {
        vfs = GameVfs.mount(GameInstall.open(install), tolerant: true);
      } on Object catch (e) {
        say('install not mounted: $e');
      }
    }
    final missing = <Map<String, Object?>>[];
    for (final MapEntry(key: name, value: from) in named.entries) {
      if (inSlice(name)) continue;
      final episode = from.any(
        (f) =>
            f.endsWith('.flow.json') || sceneScripts.contains(f.toLowerCase()),
      );
      missing.add({
        'name': name,
        'episode': episode,
        'from': (from.toList()..sort()),
        'inInstall': vfs == null ? null : vfs.resolve(name) != null,
        'notInBoot': notInBoot.contains(name.toLowerCase()),
      });
    }
    vfs?.close();
    missing.sort((a, b) => '${a['name']}'.compareTo('${b['name']}'));
    // A file the episode names, that the install has and this boot isn't
    // known to lack: a slicer gap.
    final gaps = [
      for (final m in missing)
        if (m['episode'] == true &&
            m['inInstall'] != false &&
            m['notInBoot'] != true &&
            !exeCannotLoad.containsKey('${m['name']}'.toLowerCase()))
          m,
    ];
    for (final MapEntry(key: ref, value: why) in exeCannotLoad.entries) {
      check.add('$ref: $why (missing to the game too)');
    }
    report['sliceCheck'] = {
      'assets': byStatus,
      'unresolved': unresolved.length,
      'unresolvedByReason': byReason,
      'clipGaps': audit?['count'],
      'clipGapsByReason': audit?['byReason'],
      'warnings': warnings,
      'failed': failed,
      'sizeBytes': _size(Directory(slice)),
      'namedByString': named.length,
      'namedMissing': missing,
      'reslice': File('$slice/RESLICE_COMMAND.txt').existsSync()
          ? File('$slice/RESLICE_COMMAND.txt').readAsStringSync()
          : null,
    };
    if (failed.isNotEmpty) {
      broken.add('${failed.length} assets failed to convert');
    }
    for (final w in warnings) {
      broken.add('slice warning: $w');
    }
    // The headless probes draw nothing, so data only the player reads is
    // checked here: a particle animation without samples stops the player
    // at the first emitter (Ep106's copies have no baked floats).
    final particles = Directory('$slice/particles');
    if (particles.existsSync()) {
      final empty = <String>[];
      for (final f in particles.listSync().whereType<File>()) {
        if (!f.path.endsWith('.json')) continue;
        final anims = (_json(f.path) as Map)['animations'] as List? ?? [];
        if (anims.any((a) => (a as Map)['samples'] == null)) {
          empty.add(f.uri.pathSegments.last);
        }
      }
      if (empty.isNotEmpty) {
        broken.add(
          '${empty.length} particle files have an animation without samples '
          '(e.g. ${(empty..sort()).first})',
        );
      }
    }
    for (final g in gaps) {
      broken.add(
        'named by string but not in the slice: ${g['name']} '
        '(${(g['from'] as List).take(3).join(', ')})'
        '${g['inInstall'] == true ? ' — the install has it' : ''}',
      );
    }
    if (!File('$slice/RESLICE_COMMAND.txt').existsSync()) {
      broken.add('the slice has no RESLICE_COMMAND.txt');
    }
  }

  // --- audio: banks and the events the episode plays ---
  if (steps.contains('audio')) {
    say('audio: banks and events');
    // The banks the game loads: every mounted *.soundeventbankmap's lists
    // (_Project, Menu, Minecraft10<n>; mbLoadAllBanksGlobally) and the
    // scenes' "Scene Audio Event Banks".
    final sliced = <String>{
      if (Directory('$slice/audio/banks').existsSync())
        for (final d in Directory('$slice/audio/banks').listSync())
          if (d is Directory) d.uri.pathSegments.reversed.skip(1).first,
    };
    final wanted = <String, String>{};
    final maps = Directory('$slice/json/soundeventbankmap');
    if (maps.existsSync()) {
      for (final f in maps.listSync().whereType<File>()) {
        final root = (_json(f.path) as Map)['root'] as Map;
        for (final e in ((root['mBankMap'] as Map)[r'$map'] as List)) {
          for (final b in (e as List)[1] as List) {
            if (!'$b'.endsWith('.strings')) {
              wanted['$b'] = f.uri.pathSegments.last.replaceAll('.json', '');
            }
          }
        }
      }
    }
    final sceneBanks = RegExp(r'"name": "([^"]+)\.bank"');
    final scenesDir = Directory('$slice/json/scene');
    if (scenesDir.existsSync()) {
      for (final f in scenesDir.listSync().whereType<File>()) {
        for (final m in sceneBanks.allMatches(f.readAsStringSync())) {
          wanted.putIfAbsent(m[1]!, () => f.uri.pathSegments.last);
        }
      }
    }
    // Every event a sliced bank defines.
    final defined = <String>{};
    for (final b in sliced) {
      final f = File('$slice/audio/banks/$b/bank.json');
      if (!f.existsSync()) continue;
      for (final e in ((_json(f.path) as Map)['events'] as List? ?? [])) {
        defined.add('${(e as Map)['path']}'.toLowerCase());
      }
    }
    // Every event the slice names: chore sound events (manifest
    // references), and any Symbol in the typed JSON (chores, props,
    // scenes, dialogs) or event path in the scripts that the strings bank
    // maps to an event.
    final symbolsFile = File('$slice/audio/event_symbols.json');
    final eventOf = symbolsFile.existsSync()
        ? (jsonDecode(symbolsFile.readAsStringSync()) as Map).map(
            (k, v) => MapEntry('$k'.toLowerCase(), '$v'),
          )
        : const <String, String>{};
    final used = <String, Set<String>>{};
    void use(String path, String from) {
      if (!path.startsWith('event:/')) return;
      used.putIfAbsent(path, () => {}).add(from);
    }

    for (final r in (manifest['references'] as List).cast<Map>()) {
      if (r['event'] case final String e) use(e, '${r['from']}');
    }
    final sym = RegExp(r'"\$sym": "([0-9a-f]{16})"');
    final jsonDir = Directory('$slice/json');
    if (jsonDir.existsSync() && eventOf.isNotEmpty) {
      for (final f in jsonDir.listSync(recursive: true).whereType<File>()) {
        final text = f.readAsStringSync();
        for (final m in sym.allMatches(text)) {
          if (eventOf[m[1]!] case final e?) use(e, f.uri.pathSegments.last);
        }
      }
    }
    final lit = RegExp(r'event:/[^"\\]+');
    for (final dir in ['scripts/view', 'flows']) {
      final d = Directory('$slice/$dir');
      if (!d.existsSync()) continue;
      for (final f in d.listSync().whereType<File>()) {
        for (final m in lit.allMatches(f.readAsStringSync())) {
          use(m[0]!, f.uri.pathSegments.last);
        }
      }
    }
    final unplayable = {
      for (final MapEntry(key: e, value: from) in used.entries)
        if (!defined.contains(e.toLowerCase())) e: (from.toList()..sort()),
    };
    // By the folder the event lives in (event:/105/105 SFX/…): one line per
    // missing bank's worth, not per event.
    final byFolder = <String, int>{};
    for (final e in unplayable.keys) {
      final parts = e.substring('event:/'.length).split('/');
      final k = parts.length > 2 ? parts.take(2).join('/') : parts.first;
      byFolder.update(k, (n) => n + 1, ifAbsent: () => 1);
    }
    final missingBanks = [
      for (final b in wanted.keys)
        if (!sliced.any((s) => s.toLowerCase() == b.toLowerCase())) b,
    ]..sort();
    report['audio'] = {
      'banks': (sliced.toList()..sort()),
      'wanted': wanted,
      'missingBanks': missingBanks,
      'eventsNamed': used.length,
      'eventsDefined': defined.length,
      'unplayable': unplayable,
      'unplayableByFolder': byFolder,
    };
    // Another episode's bank or events (`101 Music`, `event:/101/…`,
    // `event:/Music/101/…`): named by a recap copy, a shared chore or the
    // credits scene, but that episode's sets aren't mounted, so the game
    // can't load them either: To check, not broken.
    int? episodeOf(String s) => int.tryParse(
      RegExp(r'^(?:Music/)?(\d{3})\b').firstMatch(s)?.group(1) ?? '',
    );
    bool other(String s) => switch (episodeOf(s)) {
      final int e => e != number,
      null => false,
    };
    for (final b in missingBanks) {
      (other(b) ? check : broken).add(
        'bank $b (${wanted[b]}) is not in the slice'
        '${other(b) ? ' (another episode\'s, not mounted)' : ''}',
      );
    }
    // An event of a shared folder (event:/Music/…, event:/Common/…) that
    // only another episode's numbered bank defines (Ep106's next-time-on
    // names mus_fourHeroesC, which only 104/105 Music define): the
    // episode's bank maps don't mount that bank, so FMOD can't find the
    // event in the shipped game either. Looked up in the other episodes'
    // slices (their banks' events.json).
    final elsewhere = <String, String>{};
    final slicesRoot = Directory(convertedSlicesDir(season));
    if (slicesRoot.existsSync()) {
      for (final ep in slicesRoot.listSync().whereType<Directory>()) {
        final name = ep.uri.pathSegments.reversed.skip(1).first;
        if (!RegExp(r'^ep\d{3}$').hasMatch(name) || name == 'ep$number') {
          continue;
        }
        final banks = Directory('${ep.path}/audio/banks');
        if (!banks.existsSync()) continue;
        for (final b in banks.listSync().whereType<Directory>()) {
          final bank = b.uri.pathSegments.reversed.skip(1).first;
          if (!other(bank)) continue;
          final f = File('${b.path}/events.json');
          if (!f.existsSync()) continue;
          for (final e in ((_json(f.path) as Map)['events'] as List? ?? [])) {
            elsewhere.putIfAbsent(
              '${(e as Map)['path']}'.toLowerCase(),
              () => bank,
            );
          }
        }
      }
    }
    for (final MapEntry(:key, :value) in byFolder.entries) {
      final events = [
        for (final e in unplayable.keys)
          if (e.contains('/$key/') || e.startsWith('event:/$key')) e,
      ];
      final banksOf = {for (final e in events) ?elsewhere[e.toLowerCase()]};
      final onlyElsewhere = events.every(
        (e) => elsewhere.containsKey(e.toLowerCase()),
      );
      (other(key) || onlyElsewhere ? check : broken).add(
        '$value events under event:/$key are named but no sliced bank '
        'defines them (e.g. ${events.first})'
        '${onlyElsewhere && !other(key) ? ' — defined only in ${(banksOf.toList()..sort()).join(', ')}, which this episode doesn\'t mount' : ''}',
      );
    }
  }

  // --- boot: the set config, the recap, the choice hand-over ---
  if (steps.contains('boot')) {
    say('boot: config, recap, choice hand-over');
    final config = _jsonOr('$slice/json/prop/$set.prop.json') as Map?;
    final local = <String, Object?>{
      for (final p in ((config?['root'] as Map?)?['props'] as List? ?? []))
        keyName((p as Map)['key']): p['value'],
    };
    final first = local['Episode - First Script'];
    final recap = [
      for (final s in scenes3d)
        if (s.toLowerCase().startsWith('adv_previouslyon')) s,
    ];
    // The shipped choice logs episode n reads (slice_choice_logs.dart).
    final estores = {
      if (Directory('$slice/estores').existsSync())
        for (final f in Directory('$slice/estores').listSync())
          f.uri.pathSegments.last.toLowerCase(),
    };
    final wantLogs = [
      for (var i = 1; i < number % 100; i++)
        for (final x in ['A', 'B']) 'generatedLog10$i$x',
    ];
    final missingLogs = [
      for (final l in wantLogs)
        if (!estores.contains('${l.toLowerCase()}.estore.json')) l,
    ];
    // persistent.prop: per episode set ("String Value"), the logic keys
    // ("Logic Keys") PersistentLogic sets from the choice logs, for every
    // set up to this episode (PersistentLogic.lua's own walk, so the keys
    // come back by the names the Lua knows).
    final luaNames = <BigInt, String>{};
    for (final dir in ['scripts/view', 'flows']) {
      final d = Directory('$slice/$dir');
      if (!d.existsSync()) continue;
      for (final f in d.listSync().whereType<File>()) {
        for (final m in RegExp(
          r'\\?"(Episode \d+ - [^"\\]+)\\?"',
        ).allMatches(f.readAsStringSync())) {
          luaNames[BigInt.from(symbolOfLua(m[1]!)).toUnsigned(64)] = m[1]!;
        }
      }
    }
    // The earlier episodes' slices name their own keys.
    for (var i = 1; i < number % 100; i++) {
      final f = File(
        '${convertedSlice('ep${number - number % 100 + i}', season: season)}'
        '/symbols.json',
      );
      if (!f.existsSync()) continue;
      for (final MapEntry(:key, :value)
          in (jsonDecode(f.readAsStringSync()) as Map).entries) {
        final crc = BigInt.tryParse('$key', radix: 16);
        if (crc != null) luaNames.putIfAbsent(crc, () => '$value');
      }
    }
    final keys = <String, List<String>>{};
    final values = <String, Map<String, String>>{};
    final sets = <String, String?>{};
    if (number % 100 > 1) {
      for (final choices in ['A', 'B']) {
        final log = <String>[];
        final s = GameSession(slice, log: log.add, timeSeed: fixedTimeSeed);
        sets[choices] = s.bootEpisode(set, choices: choices);
        s.controls.focused = true;
        // Past the first script's PersistentLogic_SetGameLogic.
        while (s.runtime.time < 5) {
          s.tick(1 / 30);
        }
        final r = s.lua.sm.doString(r'''
          local out = {}
          for _, key in ipairs(PropertyGetKeys("persistent.prop") or {}) do
            local ps = PropertyGet("persistent.prop", key)
            if PropertyExists(ps, "String Value")
                and SubProject_GetEpisodeNumber(PropertyGet(ps, "String Value"))
                  <= SubProject_GetEpisodeNumber()
                and PropertyExists(ps, "Logic Keys") then
              local lk = PropertyGet(ps, "Logic Keys")
              for _, k in ipairs(PropertyGetKeys(lk) or {}) do
                table.insert(out, PropertyGet(ps, "String Value") .. "\1"
                  .. tostring(k) .. "\1" .. tostring(LogicGet(k)))
              end
            end
          end
          return table.concat(out, "\2")
        ''');
        final text = r.isEmpty ? '' : r.first.toString();
        // Symbols the Lua can't name: by the slice's symbols and the
        // strings the scripts and dialogs hold ("Episode 104 - Took Cake").
        String named(String k) {
          final m = RegExp(r'^symbol: "(\d+)"$').firstMatch(k);
          if (m == null) return k;
          final crc = BigInt.parse(m[1]!).toUnsigned(64);
          return luaNames[crc] ??
              symbols[crc.toRadixString(16).padLeft(16, '0')] ??
              k;
        }

        for (final row in text.split('\u0002')) {
          final f = row.split('\u0001');
          if (f.length != 3) continue;
          final k = named(f[1]);
          final owned = keys.putIfAbsent(f[0], () => []);
          if (!owned.contains(k)) owned.add(k);
          values.putIfAbsent(k, () => {})[choices] = f[2];
        }
        for (final l in log.where((l) => l.startsWith('ScriptError'))) {
          broken.add('boot ($choices): $l');
        }
      }
    }
    report['boot'] = {
      'config': {
        for (final MapEntry(:key, :value) in local.entries) key: '$value',
      },
      'firstScript': first,
      'recapCopies': recap,
      'choiceLogs': {'want': wantLogs, 'missing': missingLogs},
      'persistentKeys': keys,
      'choiceSets': sets,
      'values': values,
    };
    if (config == null) broken.add('no $set.prop in the slice');
    if (first == 'PreviouslyOn' && recap.isEmpty) {
      broken.add('first script PreviouslyOn but no adv_previouslyOn* scene');
    }
    for (final r in recap) {
      final fs = (manifest['scenes'] as List).cast<Map>().firstWhere(
        (s) => s['name'] == r,
      )['fscene'];
      if (fs == null || !File('$slice/$fs').existsSync()) {
        broken.add('recap copy $r has no .fscene');
      }
    }
    for (final l in missingLogs) {
      broken.add('choice log $l missing from estores/');
    }
    for (final MapEntry(key: k, value: v) in values.entries) {
      for (final MapEntry(key: c, value: x) in v.entries) {
        if (x == 'nil' || x == '?') {
          broken.add('hand-over: "$k" is $x after choice set $c');
        }
      }
    }
  }

  // --- census: unbound engine names the episode calls ---
  if (steps.contains('census')) {
    say('census: unbound names in scripts and dialogs');
    final s = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed)
      ..initEngine();
    final unbound = {
      for (final e in s.lua.api.coverage().entries)
        if (!e.value.$2) e.key,
    };
    final call = RegExp(r'(?<![.:\w])([A-Za-z_][A-Za-z0-9_]*)\s*\(');
    final sites = <String, Set<String>>{};
    for (final dir in ['scripts/view', 'flows']) {
      final d = Directory('$slice/$dir');
      if (!d.existsSync()) continue;
      for (final f in d.listSync().whereType<File>()) {
        final name = f.uri.pathSegments.last;
        for (final m in call.allMatches(f.readAsStringSync())) {
          if (unbound.contains(m[1])) {
            sites.putIfAbsent(m[1]!, () => {}).add(name);
          }
        }
      }
    }
    final episode = {
      for (final MapEntry(key: n, value: from) in sites.entries)
        if (from.any(
          (f) =>
              f.endsWith('.flow.json') ||
              sceneScripts.contains(f.toLowerCase()),
        ))
          n: (from.toList()..sort()),
    };
    report['census'] = {
      'unboundReferenced': sites.length,
      'episode': episode,
      'shared': {
        for (final MapEntry(:key, :value) in sites.entries)
          if (!episode.containsKey(key)) key: (value.toList()..sort()),
      },
    };
    for (final MapEntry(key: n, value: from) in episode.entries) {
      check.add('unbound $n called by ${from.join(', ')} (static)');
    }
  }

  // --- menu and new games: episode_probe runs ---
  final empty = File('${out.path}/empty_route.json')..writeAsStringSync('[]');
  final runs = <_Probe>[];
  if (steps.contains('menu')) {
    final s = GameSession(slice, log: (_) {}, timeSeed: fixedTimeSeed);
    final entries = s.debugMenuEntries();
    report['debugMenu'] = [
      for (final e in entries)
        {
          'column': e.column,
          'row': e.row,
          'text': e.text,
          'script': e.script,
          'command': e.command,
        },
    ];
    for (final (i, e) in entries.indexed) {
      if (e.script == null) continue;
      final id =
          '${i.toString().padLeft(2, '0')}_${e.text.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '')}';
      runs.add(
        _Probe('menu', id, '${e.text} (${e.script})', [
          slice,
          empty.path,
          '${out.path}/menu/$id',
          opt('entry-limit') ?? '400',
          '--scene=${e.script}',
          '--command=${e.command ?? ''}',
          // Into the scene's free walks, untimed choices and fights too.
          '--freewalk',
          '--combat',
        ]),
      );
    }
  }
  if (steps.contains('newgame')) {
    // tool/episode_check_hints.json: what the free-walk driver can't find
    // by itself (a puzzle's order).
    final hints = File(
      '$repo/packages/mcsm_game/tool/episode_check_hints.json',
    );
    final hint = hints.existsSync()
        ? ((jsonDecode(hints.readAsStringSync()) as Map)['$number'] as Map? ??
              const {})
        : const {};
    report['hints'] = hint;
    for (final c in ['A', 'B']) {
      runs.add(
        _Probe('newgame', c, 'new game, choices $c', [
          slice,
          empty.path,
          '${out.path}/newgame/$c',
          opt('newgame-limit') ?? '2400',
          '--choices=$c',
          '--lines',
          '--freewalk',
          '--combat',
          if (opt('prefer-$c') ?? hint['prefer$c'] ?? hint['prefer']
              case final String p)
            '--prefer=$p',
        ]),
      );
    }
  }
  if (runs.isNotEmpty) {
    say('${runs.length} probes, $jobs at a time');
    final queue = [...runs];
    Future<void> worker() async {
      while (queue.isNotEmpty) {
        final r = queue.removeAt(0);
        say('probe ${r.kind} ${r.id}: ${r.label}');
        final sw = Stopwatch()..start();
        final p = await Process.run('dart', [
          'run',
          'tool/episode_probe.dart',
          ...r.args,
        ], workingDirectory: '$repo/packages/mcsm_game');
        r.exitCode = p.exitCode;
        r.wall = sw.elapsed.inSeconds;
        r.stdout = '${p.stdout}${p.stderr}';
        Directory(r.args[2]).createSync(recursive: true);
        File('${r.args[2]}.out').writeAsStringSync(r.stdout);
      }
    }

    await Future.wait([for (var i = 0; i < jobs; i++) worker()]);
    for (final kind in ['menu', 'newgame']) {
      final list = [
        for (final r in runs)
          if (r.kind == kind) r.summary(),
      ];
      if (list.isEmpty) continue;
      report[kind == 'menu' ? 'menuRuns' : 'newGames'] = list;
      for (final r in list) {
        final what = '${kind == 'menu' ? 'entry' : ''} ${r['label']}'.trim();
        if (r['crashed'] == true) broken.add('$what: crashed (${r['tail']})');
        for (final u in r['unbound'] as List) {
          broken.add('$what: unbound $u');
        }
        for (final e in r['scriptErrors'] as List) {
          broken.add('$what: $e');
        }
        // A dialog a script runs that the slice lacks (a slicer gap).
        for (final e in r['missing'] as List) {
          if ('$e'.startsWith('DlgRun: dialog')) broken.add('$what: $e');
        }
        if (kind == 'menu' && (r['opened'] as List).isEmpty) {
          broken.add('$what: opened no scene');
        }
        for (final m in {...(r['missing'] as List)}) {
          if ('$m'.startsWith('DlgRun: dialog')) continue;
          check.add('$what: $m');
        }
        if (kind == 'newgame') {
          final opened = (r['opened'] as List);
          check.add(
            '$what: reached ${opened.isEmpty ? 'no scene' : '$opened'.split(' OPEN ').last.split(' ').first}'
            '${r['loop'] == null ? '' : '; the free walk loops over ${r['loop']}'}',
          );
        }
      }
    }
  }
  report['finished'] = DateTime.now().toIso8601String();
  _write(out, report, broken, check);
  say('report: ${out.path}/report.md (${broken.length} broken)');
  exit(0);
}

class _Probe {
  _Probe(this.kind, this.id, this.label, this.args);
  final String kind, id, label;
  final List<String> args;
  int exitCode = -1, wall = 0;
  String stdout = '';

  List<String> _lines(String f) {
    final file = File('${args[2]}/$f');
    return file.existsSync()
        ? file.readAsLinesSync().where((l) => l.trim().isNotEmpty).toList()
        : const [];
  }

  Map<String, Object?> summary() {
    final marks = _lines('marks.txt');
    final log = _lines('log.txt');
    final problems = _lines('problems.txt');
    final crashed =
        exitCode != 0 ||
        stdout.contains('Unhandled exception') ||
        !File('${args[2]}/marks.txt').existsSync();
    // Problems and warnings by their kind (the text before the first name).
    Map<String, int> kinds(Iterable<String> lines) {
      final m = <String, int>{};
      for (final l in lines) {
        final k = l
            .replaceAll(
              RegExp(r'\S+\.(anm|chore|d3dtx|glb|wbox|prop)\b'),
              '<f>',
            )
            .replaceAll(RegExp(r'\b\d+\b'), '<n>')
            .replaceAll(RegExp(r'\bfor \S+'), 'for <agent>');
        m.update(k, (n) => n + 1, ifAbsent: () => 1);
      }
      return m;
    }

    return {
      'id': id,
      'label': label,
      'exitCode': exitCode,
      'wallSeconds': wall,
      'crashed': crashed,
      'tail': crashed
          ? stdout
                .trim()
                .split('\n')
                .reversed
                .take(3)
                .toList()
                .reversed
                .join(' | ')
          : null,
      'opened': [
        for (final m in marks)
          if (m.contains(' OPEN ')) m,
      ],
      'stops': [
        for (final m in marks)
          if (m.contains('STALL') ||
              m.startsWith('    dlg') ||
              m.startsWith('end '))
            m,
      ],
      'lastMarks': marks.length > 12 ? marks.sublist(marks.length - 12) : marks,
      // Where the free-walk driver ran out of ideas: the uses it repeats
      // since the last progress (a scene, a choice, a resume).
      'loop': () {
        final tail = <String>[];
        for (final m in marks.reversed) {
          if (m.contains(' OPEN ') ||
              m.contains(' resumed') ||
              m.contains(' choice ')) {
            break;
          }
          final u = RegExp(r'freewalk (?:use|pick) (\S+)').firstMatch(m);
          if (u != null) tail.add(u[1]!);
        }
        final set = tail.toSet();
        return tail.length >= 2 * set.length && set.isNotEmpty
            ? (set.toList()..sort()).join(', ')
            : null;
      }(),
      'unbound': _lines('unbound.txt'),
      'scriptErrors': [
        for (final l in log)
          if (l.startsWith('ScriptError')) l,
      ],
      'missing': [
        for (final l in log)
          if (l.contains('not in the slice') ||
              l.contains('missing') ||
              l.contains('not found'))
            l,
      ],
      'problemKinds': kinds(problems),
    };
  }
}

void _write(
  Directory out,
  Map<String, Object?> report,
  List<String> broken,
  List<String> check,
) {
  report['broken'] = broken;
  report['check'] = check;
  File(
    '${out.path}/report.json',
  ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(report));
  final md = StringBuffer()
    ..writeln('# Episode check: ${report['set']}')
    ..writeln()
    ..writeln(
      'Slice: `${report['slice']}`. Started ${report['started']}, '
      'finished ${report['finished'] ?? '-'}.',
    )
    ..writeln()
    ..writeln('## Broken (${broken.length})')
    ..writeln();
  for (final b in broken) {
    md.writeln('- $b');
  }
  if (broken.isEmpty) md.writeln('Nothing.');
  if (check.isNotEmpty) {
    md
      ..writeln()
      ..writeln('## To check (${check.length})')
      ..writeln();
    for (final c in check) {
      md.writeln('- $c');
    }
  }
  if (report['reslice'] case final Map r) {
    md
      ..writeln()
      ..writeln('## Reslice')
      ..writeln()
      ..writeln('${r['summary']} (exit ${r['exitCode']}, ${r['seconds']} s)');
  }
  if (report['sliceCheck'] case final Map s) {
    md
      ..writeln()
      ..writeln('## Slice')
      ..writeln()
      ..writeln(
        '- assets: ${s['assets']}, '
        '${((s['sizeBytes'] as int) / 1e9).toStringAsFixed(1)} GB',
      )
      ..writeln('- unresolved ${s['unresolved']}: ${s['unresolvedByReason']}')
      ..writeln('- clip gaps ${s['clipGaps']}: ${s['clipGapsByReason']}')
      ..writeln(
        '- files named by string: ${s['namedByString']}, '
        'not in the slice: ${(s['namedMissing'] as List).length} '
        '(episode scripts/dialogs: '
        '${(s['namedMissing'] as List).where((m) => (m as Map)['episode'] == true).length})',
      );
    final ep = [
      for (final m in (s['namedMissing'] as List).cast<Map>())
        if (m['episode'] == true) m,
    ];
    if (ep.isNotEmpty) {
      md.writeln(
        '\n| named by the episode, not in the slice | in install | '
        'not in this boot | from |\n|---|---|---|---|',
      );
      for (final m in ep) {
        md.writeln(
          '| ${m['name']} | ${m['inInstall'] ?? '?'} | '
          '${m['notInBoot']} | ${(m['from'] as List).take(3).join(', ')} |',
        );
      }
    }
  }
  if (report['boot'] case final Map b) {
    md
      ..writeln()
      ..writeln('## Boot and hand-over')
      ..writeln()
      ..writeln('- config: ${b['config']}')
      ..writeln(
        '- first script: ${b['firstScript']}; recap copies: '
        '${(b['recapCopies'] as List).isEmpty ? 'none' : (b['recapCopies'] as List).join(', ')}',
      )
      ..writeln(
        '- choice logs: ${(b['choiceLogs'] as Map)['want']} '
        '(missing ${(b['choiceLogs'] as Map)['missing']})',
      )
      ..writeln('- choice sets used: ${b['choiceSets']}');
    final values = (b['values'] as Map).cast<String, Map>();
    if (values.isNotEmpty) {
      md.writeln('\n| key | A | B |\n|---|---|---|');
      for (final MapEntry(:key, :value) in values.entries) {
        md.writeln('| $key | ${value['A']} | ${value['B']} |');
      }
    }
  }
  if (report['census'] case final Map c) {
    md
      ..writeln()
      ..writeln('## Unbound names')
      ..writeln()
      ..writeln(
        '${c['unboundReferenced']} unbound names appear in the '
        'scripts; called by the episode\'s own scripts or dialogs: '
        '${(c['episode'] as Map).isEmpty ? 'none' : (c['episode'] as Map).keys.join(', ')}.',
      );
  }
  for (final (key, title) in [
    ('menuRuns', 'Debug-menu entries'),
    ('newGames', 'New games'),
  ]) {
    final list = (report[key] as List?)?.cast<Map>();
    if (list == null) continue;
    md
      ..writeln()
      ..writeln('## $title')
      ..writeln();
    for (final r in list) {
      final opened = [
        for (final o in r['opened'] as List)
          '$o'.replaceAll(RegExp(r' \(wall.*'), '').replaceAll(' OPEN ', ' '),
      ];
      md.writeln(
        '### ${r['label']}${r['crashed'] == true ? ' — CRASHED' : ''}',
      );
      md.writeln();
      md.writeln('- opened: ${opened.join(' → ')}');
      md.writeln('- stops: ${(r['stops'] as List).join(' / ')}');
      if ((r['unbound'] as List).isNotEmpty) {
        md.writeln('- unbound: ${(r['unbound'] as List).join(', ')}');
      }
      if ((r['scriptErrors'] as List).isNotEmpty) {
        md.writeln(
          '- ScriptErrors: ${(r['scriptErrors'] as List).join(' / ')}',
        );
      }
      if ((r['missing'] as List).isNotEmpty) {
        md.writeln(
          '- missing: ${(r['missing'] as List).take(8).join(' / ')}'
          '${(r['missing'] as List).length > 8 ? ' …' : ''}',
        );
      }
      final kinds = (r['problemKinds'] as Map).entries.toList()
        ..sort((a, b) => (b.value as int).compareTo(a.value as int));
      if (kinds.isNotEmpty) {
        md.writeln(
          '- problems: ${[for (final k in kinds.take(6)) '${k.key} ×${k.value}'].join('; ')}',
        );
      }
      if (key == 'newGames') {
        md.writeln('- last marks:\n');
        for (final m in r['lastMarks'] as List) {
          md.writeln('      $m');
        }
      }
      md.writeln();
    }
  }
  File('${out.path}/report.md').writeAsStringSync(md.toString());
}

String _repoRoot() {
  var d = Directory.current.absolute;
  while (true) {
    if (File('${d.path}/tools/mcsm/bin/mcsm.dart').existsSync()) return d.path;
    final p = d.parent;
    if (p.path == d.path) {
      throw StateError('run inside the mcsm repo (a worktree is fine)');
    }
    d = p;
  }
}

Object? _json(String p) => jsonDecode(File(p).readAsStringSync());
Object? _jsonOr(String p) => File(p).existsSync() ? _json(p) : null;

int _size(Directory d) {
  var n = 0;
  for (final f in d.listSync(recursive: true, followLinks: false)) {
    if (f is File) n += f.lengthSync();
  }
  return n;
}
