// The Mac-side client of the exe harness (tools/oracle/harness/README.md):
// talks JSON lines to the harness DLL inside the VM's GameApp.exe through
//   ssh $MCSM_WS_HOST ssh -p <vm port> -W 127.0.0.1:7878 $MCSM_VM_USER@127.0.0.1
// or, with MCSM_ORACLE=wine (--oracle=wine), to the Wine oracle's GameApp.exe
// on the workstation itself (tools/oracle/wine/README.md): straight to
// 127.0.0.1:7879 when run there, else `ssh -W 127.0.0.1:7879 $MCSM_WS_HOST`.
// MCSM_SEASON=2 (--season=2) talks to the S2 oracle instead: Minecraft2.exe
// under Wine with the S2 harness (tools/oracle/harness/season2, port 7890,
// tools/oracle/wine/season2/wine-oracle-s2.sh); same protocol and commands.
// The workstation's ssh alias, its project root and the VM account
// (MCSM_WS_HOST, MCSM_WS_ROOT, MCSM_VM_USER) come from the environment or the
// private config (machine_config.dart).
//
//   dart tools/oracle/harness.dart [--vm=N] [--port=P] [--pretty] <command> [args...]
//   dart tools/oracle/harness.dart run <script>   (one command per line, one connection)
//
// Commands: see `usage` below, or `help` for the DLL's own list.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'machine_config.dart';

const usage = '''
usage: dart tools/oracle/harness.dart [--vm=N | --oracle=wine] [--season=2] [--port=P] [--pretty] [--slice=<slice dir>] [--timeout=<s>] <command> [args...]
  (--season=2 or MCSM_SEASON=2: the S2 Wine oracle (Minecraft2.exe, port 7890; data/work/coordinator/winelock.sh --s2
   hands it out); implies --oracle=wine)
  (--oracle=wine or MCSM_ORACLE=wine: the Wine oracle on the workstation instead of VM N; MCSM_WINE_INSTANCE=1-3
   picks the parallel instance (port 7878 + n, its own prefix; data/work/coordinator/winelock.sh hands one out);
   restart/recover/fetch then use tools/oracle/wine/wine-oracle.sh and the prefix's C: drive)
  (--slice names dialog node ids from that slice's flows/*.flow.json)
  (--timeout: each request's deadline, default 30 s; step/seek/wait/shot/debug-start scale it. On a timeout
   the client reads `status` twice: an unmoved frame while not paused prints "GAME HUNG at frame N (time T):
   run `recover`" and exits 3)

  hello | help | status | ping          greeting / the DLL's command list / frame, dt, gate, capture
  recover                               after a hang: restart the game, or the VM when its SSH is silent (tools/oracle/recover.sh;
                                        Wine: a gdb backtrace to logs/hang-*.txt, then kill by PID and start)
  restart                               restart GameApp.exe in the VM (or Wine prefix) (no clicks) and reconnect
  call <cmd> [json-object]              any command, raw ({"cmd":<cmd>, ...json})
  lua <code>                            Lua on the main state (pcall); prints the returned values
  thread <code>                         Lua as the game's DoString (a script thread)
  h <fn> [json-arg...]                  harness.lua's H.<fn>(args...)
  state [pattern]                       frame, scenes, camera, dialog, agents (names matching), chores
  dialog | choices | choose <i>         the dialog, its node, the choices on screen; pick button i
  pause | resume [dt] | step [n] [dt]   hold / run / run n frames and hold (dt = fixed frame dt)
  dt <seconds>                          fixed frame dt (0 = wall clock)
  seek <lua-expr> <target> [dt]         step at dt until the expression (a game time) reaches target exactly
  wait <lua-expr> [timeout-s]           until the expression is truthy (checked after each frame)
  waitframes <n> [timeout-s]            until n more frames ran
  capture <vm-dir> [every] [count|-] [lua]   save each game frame's back buffer to <vm-dir>/f<frame>.png;
                                        frames.jsonl gets frame, game time and (lua) the chunk's values
  capture-stop | capture-flush
  shot <vm-path.png>                    the next presented frame
  input <key> [press|down|up]           a key/button through the engine's input queue (VK names: w, space, f1, 0x57, lmb)
  click <agent> [left|right] [press|down|up]   a mouse click on an agent (the game's InputMapperQueueEvent)
  pointer action=move|down|up|press [button=right] [x=<px> y=<py>]   S2: the mouse as the window gets it (its messages
                                        to the window procedure at the system cursor; CursorSetPos moves that cursor)
  gate [open|closed]                    the input gate (window-active flag)
  debug-buttons                         the current project's debug-menu buttons
  debug-start <project> <button>        what the debug menu does: switch project if needed, then press the button (text or index)
  events [seconds] [out.jsonl]          stream events (visible, chore_start, sound) for a while
  fetch <vm-dir> <local-dir>            copy a VM directory to the Mac (scp through the workstation)
  <any DLL command> [key=value...]      e.g. trace, mem.read addr=<hex> len=4, events.log path=C:/x.jsonl
  run <script>                          a file of these commands (one per line, # comments, `sleep <s>`, `echo <text>`,
                                        \${NAME} from the environment; `<command> > file` saves its result)
''';

class Harness {
  final Stream<List<int>> _in;
  final IOSink _out;
  final void Function() _kill;
  Map<String, dynamic> hello = {};
  int nextId = 1;
  final events = <Map<String, dynamic>>[];
  void Function(Map<String, dynamic>)? onEvent;
  final _pending = <int, Completer<Map<String, dynamic>>>{};
  final _hello = Completer<Map<String, dynamic>>();
  var _closed = false;

  Harness(this._in, this._out, this._kill) {
    _in
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen(
          _line,
          onDone: () {
            _closed = true;
            for (final c in _pending.values) {
              if (!c.isCompleted) {
                c.completeError(StateError('connection closed'));
              }
            }
            if (!_hello.isCompleted) {
              _hello.completeError(StateError('connection closed'));
            }
          },
        );
  }

  void _line(String l) {
    final Map<String, dynamic> m;
    try {
      m = jsonDecode(l) as Map<String, dynamic>;
    } catch (_) {
      stderr.writeln('harness: bad line: $l');
      return;
    }
    if (!_hello.isCompleted) {
      _hello.complete(m);
    } else if (m.containsKey('ev')) {
      final e = (m['ev'] as Map).cast<String, dynamic>();
      events.add(e);
      onEvent?.call(e);
    } else if (m['id'] is int) {
      _pending.remove(m['id'])?.complete(m);
    }
  }

  static Future<Harness> connect({int vm = 1, int port = 7878}) async {
    if (oracle == 'wine' && wineLocal) {
      // On the workstation itself: the game's socket is ours.
      final s = await Socket.connect('127.0.0.1', port);
      return _greet(Harness(s, s, s.destroy), () => s.destroy());
    }
    final p = 2221 + vm;
    final proc = await Process.start(
      'ssh',
      oracle == 'wine'
          ? [
              '-T',
              '-o',
              'BatchMode=yes',
              '-o',
              'LogLevel=ERROR',
              '-W',
              '127.0.0.1:$port',
              machine('MCSM_WS_HOST'),
            ]
          : [
              '-T',
              '-o',
              'BatchMode=yes',
              machine('MCSM_WS_HOST'),
              'ssh -T -o BatchMode=yes -o LogLevel=ERROR -p $p -W 127.0.0.1:$port ${machine('MCSM_VM_USER')}@127.0.0.1',
            ],
    );
    proc.stderr.transform(utf8.decoder).listen((s) {
      for (final l in const LineSplitter().convert(s)) {
        if (l.contains('post-quantum') ||
            l.contains('may be vulnerable') ||
            l.contains('upgraded') ||
            l.contains('pq.html') ||
            l.trim().isEmpty) {
          continue;
        }
        stderr.writeln('ssh: $l');
      }
    });
    return _greet(Harness(proc.stdout, proc.stdin, proc.kill), proc.kill);
  }

  static Future<Harness> _greet(Harness h, void Function() kill) async {
    try {
      h.hello = await h._hello.future.timeout(const Duration(seconds: 30));
    } catch (_) {
      kill();
      throw StateError(
        'no greeting from the harness (game not running, DLL not loaded, VM paused, or the game hung): try `recover`',
      );
    }
    return h;
  }

  /// Sends a request and waits for its reply (events seen meanwhile go to onEvent).
  Future<dynamic> call(
    String cmd, [
    Map<String, dynamic> args = const {},
    Duration? timeout,
  ]) async {
    if (_closed) throw StateError('connection closed');
    final id = nextId++;
    final c = Completer<Map<String, dynamic>>();
    _pending[id] = c;
    final limit = timeout ?? defaultTimeout;
    // The DLL answers a main-thread command with an error once the main
    // thread hasn't taken it (or returned from it) by then: just inside ours.
    final server = math.max(5, limit.inSeconds - 2);
    _out.writeln(
      jsonEncode({'id': id, 'cmd': cmd, 'server_timeout': server, ...args}),
    );
    await _out.flush();
    // Every request has a deadline (`--timeout`, default 30 s; long commands
    // pass their own): no silent infinite waits on a hung game.
    final m = await c.future.timeout(
      limit,
      onTimeout: () {
        _pending.remove(id);
        throw TimeoutException('$cmd: no reply in ${limit.inSeconds} s');
      },
    );
    if (m['ok'] == true) return m['result'];
    throw HarnessError('$cmd: ${m['error']}');
  }

  /// Lets event lines arrive for a while (after events.subscribe).
  Future<void> pump(Duration d) => Future.delayed(d);

  Future<void> close() async {
    try {
      await _out.close();
    } catch (_) {}
    _kill();
  }
}

class HarnessError implements Exception {
  final String message;
  HarnessError(this.message);
  @override
  String toString() => message;
}

bool pretty = false;

/// A request's deadline unless the command passes its own (`--timeout=<s>`).
Duration defaultTimeout = const Duration(seconds: 30);

/// After a timeout: whether the game's main loop stopped. `status` runs on
/// any thread, so it answers while the main thread is stuck: two reads ~3 s
/// apart with the same frame and paused=false mean a hung game. Prints the
/// verdict; returns true when hung (or when nothing answers).
Future<bool> hangCheck() async {
  final h = _cur;
  if (h == null) return false;
  try {
    final a = await h.call('status', const {}, const Duration(seconds: 15));
    await Future.delayed(const Duration(seconds: 3));
    final b = await h.call('status', const {}, const Duration(seconds: 15));
    if (b['hung'] == true ||
        (a['frame'] == b['frame'] && b['paused'] != true)) {
      stderr.writeln(
        'GAME HUNG at frame ${b['frame']} (time ${b['time']}): run `recover`',
      );
      return true;
    }
    stderr.writeln(
      'the game is running (frame ${a['frame']} -> ${b['frame']}${b['paused'] == true ? ', paused' : ''}): the command was slow, not hung',
    );
    return false;
  } catch (_) {
    stderr.writeln('the harness does not answer `status`: run `recover`');
    return true;
  }
}

/// `--slice=DIR`: names dialog node ids (`dlg_id: N`, N decimal) from the slice's flows.
String? slice;
Map<String, Map<String, dynamic>>? _nodes;

Map<String, Map<String, dynamic>> nodeIndex() {
  if (_nodes != null) return _nodes!;
  final m = <String, Map<String, dynamic>>{};
  final dir = Directory('$slice/flows');
  for (final f in dir.listSync().whereType<File>().where(
    (f) => f.path.endsWith('.flow.json'),
  )) {
    final d = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
    final dlog = d['dlog'];
    void walk(Object? o, String? parent) {
      if (o is Map) {
        final id = o['id'];
        String? me = parent;
        if (id is String && RegExp(r'^[0-9a-f]{16}$').hasMatch(id)) {
          final name = o['name'];
          m[id] = {
            'dlog': dlog,
            'kind': ?o['kind'],
            if (name is Map && name['name'] != null) 'name': name['name'],
            'in': ?parent,
            if (o['prev'] is Map && (o['prev'] as Map)['to'] != null)
              'prev': (o['prev'] as Map)['to'],
          };
          me = id;
        }
        for (final v in o.values) {
          walk(v, me);
        }
      } else if (o is List) {
        for (final v in o) {
          walk(v, parent);
        }
      }
    }

    walk(d['nodes'], null);
  }
  return _nodes = m;
}

/// Adds `{"fieldInfo": {dlog, kind, name, prev}}` next to every `dlg_id: N` value.
void annotate(Object? o) {
  if (o is Map<String, dynamic>) {
    for (final k in o.keys.toList()) {
      final v = o[k];
      if (v is String && v.startsWith('dlg_id: ')) {
        final dec = BigInt.tryParse(v.substring(8));
        if (dec != null) {
          final hex = dec.toRadixString(16).padLeft(16, '0');
          o['${k}Info'] = {'id': hex, ...?nodeIndex()[hex]};
        }
      } else {
        annotate(v);
      }
    }
  } else if (o is List) {
    for (final v in o) {
      annotate(v);
    }
  }
}

/// Where `out` writes: stdout, or the file a trailing `> path` names.
IOSink? outFile;

void out(Object? v) {
  final text = v is String
      ? v
      : (pretty || outFile != null
            ? const JsonEncoder.withIndent('  ').convert(v)
            : jsonEncode(v));
  if (outFile != null) {
    outFile!.writeln(text);
  } else {
    print(text);
  }
}

dynamic parseArg(String s) {
  try {
    return jsonDecode(s);
  } catch (_) {
    return s;
  }
}

num? parseNum(String? s) => s == null ? null : num.tryParse(s);

String luaQuote(String s) =>
    '"${s.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';

/// Splits a script line like a shell: spaces separate, '...' and "..." quote.
List<String> splitLine(String line) {
  final out = <String>[];
  final b = StringBuffer();
  String? q;
  var any = false;
  for (var i = 0; i < line.length; i++) {
    final c = line[i];
    if (q != null) {
      if (c == q) {
        q = null;
      } else if (c == '\\' && q == '"' && i + 1 < line.length) {
        b.write(line[++i]);
      } else {
        b.write(c);
      }
    } else if (c == '"' || c == "'") {
      q = c;
      any = true;
    } else if (c == ' ' || c == '\t') {
      if (b.isNotEmpty || any) out.add(b.toString());
      b.clear();
      any = false;
    } else {
      b.write(c);
    }
  }
  if (b.isNotEmpty || any) out.add(b.toString());
  return out;
}

int vm = 1;

/// `vm` (the Windows VMs) or `wine` (the Wine oracle on the workstation host).
String oracle = 'vm';

/// 1 (S1, GameApp.exe) or 2 (S2, Minecraft2.exe: the S2 Wine oracle).
int season = 1;

/// The Wine oracle's directory on the workstation (prefix, logs, scripts).
/// MCSM_WINE_S2_DIR / MCSM_WINE_DIR, else under MCSM_WS_ROOT.
/// Minecraft2.exe's instance n lives in `winecle-s2` (1) or `winecle-s2-<n>`.
String get wineDir => season == 2
    ? machineOrNull('MCSM_WINE_S2_DIR') ??
          '${machine('MCSM_WS_ROOT')}/agents/winecle-s2'
              '${wineInstance == 1 ? '' : '-$wineInstance'}'
    : machineOrNull('MCSM_WINE_DIR') ??
          '${machine('MCSM_WS_ROOT')}/agents/winecle';

/// The env assignment that tells wine-oracle(-s2).sh its directory.
String get wineDirEnv =>
    '${season == 2 ? 'MCSM_WINE_S2_DIR' : 'MCSM_WINE_DIR'}=$wineDir';

/// Which parallel Wine oracle (MCSM_WINE_INSTANCE, 1-3, default 1): its own
/// prefix (`prefix`, `prefix2`, …) and harness port (7878 + n).
int wineInstance = 1;

/// The instance's prefix on the workstation.
String get winePrefix =>
    '$wineDir/prefix${wineInstance == 1 || season == 2 ? '' : wineInstance}';

/// Whether this client runs on the workstation, next to the Wine oracle.
bool get wineLocal => Directory('$wineDir/prefix').existsSync();

/// A path in the game (`C:\mcsm\oracle\…`) as a path on the workstation.
String winePath(String p) {
  final m = RegExp(r'^([A-Za-z]):[\\/]?(.*)$').firstMatch(p);
  if (m == null) return p;
  if (m[1]!.toLowerCase() != 'c') throw HarnessError('only C: is mapped: $p');
  return '$winePrefix/drive_c/${m[2]!.replaceAll('\\', '/')}';
}

/// Runs tools/oracle/wine/wine-oracle.sh (deployed to $wineDir/bin) on the
/// workstation, with its output on ours.
/// MCSM_HARNESS_SEED and MCSM_HARNESS_LUA_SEED passed on to the S2 oracle's
/// start (RandomSeed(0)'s pinned clock seed, Lua's string-hash seed;
/// wine-oracle-s2.sh defaults them).
String get seedEnv => [
  for (final k in const ['MCSM_HARNESS_SEED', 'MCSM_HARNESS_LUA_SEED'])
    if (Platform.environment[k] case final v?) ' $k=$v',
].join();

Future<int> wineOracle(List<String> args) async {
  final cmd = [
    season == 2
        ? '$wineDir/bin/wine-oracle-s2.sh'
        : '$wineDir/bin/wine-oracle.sh',
    ...args,
  ];
  final p = wineLocal
      ? await Process.start(
          cmd.first,
          cmd.sublist(1),
          environment: {
            'MCSM_WINE_INSTANCE': '$wineInstance',
            season == 2 ? 'MCSM_WINE_S2_DIR' : 'MCSM_WINE_DIR': wineDir,
            'MCSM_HARNESS_SEED': ?Platform.environment['MCSM_HARNESS_SEED'],
            'MCSM_HARNESS_LUA_SEED':
                ?Platform.environment['MCSM_HARNESS_LUA_SEED'],
          },
          mode: ProcessStartMode.inheritStdio,
        )
      : await Process.start('ssh', [
          '-o',
          'BatchMode=yes',
          machine('MCSM_WS_HOST'),
          'MCSM_WINE_INSTANCE=$wineInstance $wineDirEnv$seedEnv ${cmd.join(' ')}',
        ], mode: ProcessStartMode.inheritStdio);
  return p.exitCode;
}

Future<void> fetch(String vmDir, String localDir) async {
  if (oracle == 'wine') {
    final src = winePath(vmDir);
    await Directory(localDir).create(recursive: true);
    final r = wineLocal
        ? await Process.run('cp', ['-r', src, localDir])
        : await Process.run('scp', [
            '-q',
            '-r',
            '-o',
            'BatchMode=yes',
            '${machine('MCSM_WS_HOST')}:$src',
            localDir,
          ]);
    if (r.exitCode != 0) throw HarnessError('fetch: ${r.stderr}');
    print(
      'fetched $vmDir -> $localDir/${src.split('/').where((s) => s.isNotEmpty).last}',
    );
    return;
  }
  final p = 2221 + vm;
  final root = machine('MCSM_WS_ROOT');
  final w = vm == 1 ? '$root/oracle' : '$root/oracle$vm';
  final src = vmDir.replaceAll('\\', '/');
  final name = src.split('/').where((s) => s.isNotEmpty).last;
  final stage = '$w/fetch';
  var r = await Process.run('ssh', [
    '-o',
    'BatchMode=yes',
    machine('MCSM_WS_HOST'),
    'rm -rf $stage && mkdir -p $stage && scp -q -r -o BatchMode=yes -o LogLevel=ERROR -P $p "${machine('MCSM_VM_USER')}@127.0.0.1:$src" $stage/',
  ]);
  if (r.exitCode != 0) {
    throw HarnessError('fetch (VM → workstation): ${r.stderr}');
  }
  await Directory(localDir).create(recursive: true);
  r = await Process.run('scp', [
    '-q',
    '-r',
    '-o',
    'BatchMode=yes',
    '${machine('MCSM_WS_HOST')}:$stage/$name',
    localDir,
  ]);
  if (r.exitCode != 0) {
    throw HarnessError('fetch (workstation → Mac): ${r.stderr}');
  }
  print('fetched $vmDir -> $localDir/$name');
}

Future<void> debugStart(Harness h, String project, String button) async {
  final cur = await h.call('h', {'fn': 'project'});
  if (cur != project) {
    stderr.writeln('switching project $cur -> $project');
    await h.call('h', {
      'fn': 'switch',
      'args': [project],
    });
    // The switch is a ResetGame at the next script update; wait for the new
    // project's debug menu to be registered (S2: Episode_Init's buttons in
    // DebugMenu.lua's mSubMenus, harness_s2.lua's H.debug_count).
    await h.call('wait', {
      'lua': season == 2
          ? 'SubProject_GetCurrent() == ${luaQuote(project)} and H.debug_count() > 0'
          : 'SubProject_GetCurrent() == ${luaQuote(project)} and DebugMenu_AddButton ~= nil and #((function() for i = 1, 255 do local n, v = debug.getupvalue(DebugMenu_AddButton, i); if n == "mButtonInfo" then return v end; if not n then break end end return {} end)()) > 0',
      'timeout': 180,
    }, const Duration(seconds: 200));
  }
  final which = int.tryParse(button) ?? button;
  // The button's script loads its scene on the main thread.
  out(
    await h.call('h', {
      'fn': 'debug_press',
      'args': [which],
    }, const Duration(seconds: 300)),
  );
}

int port = 7878;
Harness? _cur;

/// The connection, opened on first use (so `restart` works with no game running).
Future<Harness> get curH async =>
    _cur ??= await Harness.connect(vm: vm, port: port);

/// Restarts GameApp.exe in the VM (kills only the VM's GameApp; no clicks) and
/// reconnects once the harness in the new process answers.
Future<void> restart() async {
  await _cur?.close();
  _cur = null;
  if (oracle == 'wine') {
    if (await wineOracle(['start']) != 0) throw HarnessError('restart failed');
    out(await (await curH).call('status'));
    return;
  }
  final o = File.fromUri(Platform.script).parent.path;
  final r = await Process.run(
    '$o/vm.sh',
    [
      r'Get-Process GameApp -EA SilentlyContinue | % { Stop-Process -Id $_.Id -Force }; Start-Sleep 2; schtasks /run /tn oracle-game | Out-Null; "started"',
    ],
    environment: {'MCSM_VM': '$vm'},
  );
  if (!'${r.stdout}'.contains('started')) {
    throw HarnessError('restart: ${r.stdout}${r.stderr}');
  }
  final end = DateTime.now().add(const Duration(seconds: 180));
  while (true) {
    await Future.delayed(const Duration(seconds: 3));
    try {
      final c = await Harness.connect(vm: vm, port: port);
      final f = await c.call('status');
      if ((f['frame'] as num) > 0) {
        _cur = c;
        break;
      }
      await c.close();
    } catch (_) {
      if (DateTime.now().isAfter(end)) {
        throw HarnessError('restart: the harness did not answer in 180 s');
      }
    }
  }
  out(await (await curH).call('status'));
}

/// Runs one command; returns false for an unknown one. A trailing `> path`
/// writes the command's result to that (local) file instead of stdout.
Future<bool> runCommand(List<String> a) async {
  if (a.length >= 3 && a[a.length - 2] == '>') {
    final f = File(a.last);
    f.parent.createSync(recursive: true);
    outFile = f.openWrite();
    try {
      return await runCommand(a.sublist(0, a.length - 2));
    } finally {
      await outFile!.close();
      outFile = null;
    }
  }
  if (a.isEmpty) return true;
  if (a[0] == 'restart') {
    await restart();
    return true;
  }
  if (a[0] == 'recover') {
    // tools/oracle/recover.sh: the game restarted, or the VM when its SSH
    // is silent (prints its progress).
    await _cur?.close();
    _cur = null;
    if (oracle == 'wine') {
      if (await wineOracle(['recover']) != 0) {
        throw HarnessError('recover failed');
      }
      return true;
    }
    final o = File.fromUri(Platform.script).parent.path;
    final p = await Process.start(
      '$o/recover.sh',
      const [],
      environment: {'MCSM_VM': '$vm'},
      mode: ProcessStartMode.inheritStdio,
    );
    if (await p.exitCode != 0) throw HarnessError('recover failed');
    return true;
  }
  if (const {'fetch', 'sleep', 'echo'}.contains(a[0])) return _local(a);
  final h = await curH;
  final cmd = a[0];
  final rest = a.sublist(1);
  String? arg(int i) => i < rest.length ? rest[i] : null;
  switch (cmd) {
    case 'hello':
      out(h.hello);
    case 'ping' ||
        'help' ||
        'status' ||
        'pause' ||
        'capture-stop' ||
        'capture-flush':
      out(await h.call(cmd.replaceAll('-', '.')));
    case 'call':
      final extra = rest.length > 1
          ? (jsonDecode(rest[1]) as Map).cast<String, dynamic>()
          : <String, dynamic>{};
      out(await h.call(rest[0], extra));
    case 'lua':
      out(await h.call('lua', {'code': rest.join(' ')}));
    case 'thread':
      out(await h.call('lua.thread', {'code': rest.join(' ')}));
    case 'h':
      out(
        await h.call('h', {
          'fn': rest[0],
          'args': rest.skip(1).map(parseArg).toList(),
        }),
      );
    case 'state':
      out(
        await h.call('h', {
          'fn': 'state',
          'args': [
            {if (arg(0) != null) 'pattern': arg(0)},
          ],
        }),
      );
    case 'dialog' || 'choices':
      final r = await h.call('h', {'fn': cmd});
      if (slice != null) annotate(r);
      out(r);
    case 'choose':
      out(
        await h.call('h', {
          'fn': 'choose',
          'args': [int.parse(rest[0])],
        }),
      );
    case 'resume':
      out(await h.call('resume', {if (arg(0) != null) 'dt': parseNum(arg(0))}));
    case 'step':
      final n = int.parse(arg(0) ?? '1');
      out(
        await h.call('step', {
          'n': n,
          if (arg(1) != null) 'dt': parseNum(arg(1)),
        }, defaultTimeout + Duration(seconds: 2 * n)),
      );
    case 'dt':
      out(await h.call('dt', {'value': parseNum(rest[0])}));
    case 'seek':
      // Steps at a fixed dt until a game-time value (a Lua expression, e.g. a
      // controller's time) reaches the target; the last frame's dt is the remainder.
      final expr = rest[0];
      final target = parseNum(rest[1])!.toDouble();
      final dt = (parseNum(arg(2)) ?? 1 / 30).toDouble();
      Future<double> value() async =>
          ((await h.call('lua', {'code': 'return $expr'})) as List).first
              .toDouble();
      var v = await value();
      if (v > target) throw HarnessError('seek: already at $v > $target');
      final n = ((target - v) / dt).floor();
      if (n > 0) {
        await h.call('step', {
          'n': n,
          'dt': dt,
        }, defaultTimeout + Duration(seconds: 2 * n));
      }
      v = await value();
      if (target - v > 1e-6) {
        await h.call('step', {
          'n': 1,
          'dt': target - v,
        }, const Duration(seconds: 60));
      }
      await h.call('dt', {'value': dt});
      out({
        'value': await value(),
        'target': target,
        ...(await h.call('status') as Map),
      });
    case 'wait':
      final t = parseNum(arg(1)) ?? 60;
      out(
        await h.call('wait', {
          'lua': rest[0],
          'timeout': t,
        }, Duration(seconds: t.toInt() + 30)),
      );
    case 'waitframes':
      final t = parseNum(arg(1)) ?? 60;
      out(
        await h.call('wait', {
          'frames': int.parse(rest[0]),
          'timeout': t,
        }, Duration(seconds: t.toInt() + 30)),
      );
    case 'capture':
      out(
        await h.call('capture', {
          'dir': rest[0],
          if (arg(1) != null) 'every': int.parse(arg(1)!),
          if (arg(2) != null && arg(2) != '-') 'count': int.parse(arg(2)!),
          'meta': ?arg(3),
        }),
      );
    case 'shot':
      out(await h.call('shot', {'path': rest[0]}, const Duration(seconds: 60)));
    case 'input':
      out(await h.call('input', {'key': rest[0], 'action': arg(1) ?? 'press'}));
    case 'click':
      out(
        await h.call('h', {
          'fn': 'click',
          'args': [rest[0], arg(1) ?? 'left', arg(2) ?? 'press'],
        }),
      );
    case 'gate':
      out(await h.call('gate', {if (arg(0) != null) 'open': arg(0) == 'open'}));
    case 'debug-buttons':
      out(await h.call('h', {'fn': 'debug_buttons'}));
    case 'debug-start':
      await debugStart(h, rest[0], rest.sublist(1).join(' '));
    case 'events':
      final secs = parseNum(arg(0)) ?? 10;
      IOSink? sink;
      if (arg(1) != null) sink = File(arg(1)!).openWrite();
      h.onEvent = (e) =>
          sink != null ? sink.writeln(jsonEncode(e)) : print(jsonEncode(e));
      await h.call('events.subscribe');
      await h.pump(Duration(milliseconds: (secs * 1000).toInt()));
      await h.call('events.unsubscribe');
      await sink?.close();
    default:
      // Any other command the DLL lists, with key=value arguments (values as JSON when they parse).
      final known = (h.hello['commands'] as List?)?.contains(cmd) ?? false;
      if (!known) return false;
      final m = <String, dynamic>{};
      for (final kv in rest) {
        final i = kv.indexOf('=');
        if (i < 0) throw HarnessError('$cmd: arguments are key=value ($kv)');
        m[kv.substring(0, i)] = parseArg(kv.substring(i + 1));
      }
      out(await h.call(cmd, m, defaultTimeout * 4));
  }
  return true;
}

/// Commands that need no connection.
Future<bool> _local(List<String> a) async {
  final rest = a.sublist(1);
  switch (a[0]) {
    case 'fetch':
      await fetch(rest[0], rest[1]);
    case 'sleep':
      await Future.delayed(
        Duration(milliseconds: ((parseNum(rest[0]) ?? 1) * 1000).toInt()),
      );
    case 'echo':
      print(rest.join(' '));
  }
  return true;
}

Future<void> main(List<String> argv) async {
  final args = <String>[];
  oracle = Platform.environment['MCSM_ORACLE'] ?? oracle;
  int? portArg;
  for (final a in argv) {
    if (a.startsWith('--oracle=')) {
      oracle = a.substring(9);
    } else if (a.startsWith('--season=')) {
      season = int.parse(a.substring(9));
    } else if (a.startsWith('--vm=')) {
      vm = int.parse(a.substring(5));
    } else if (a.startsWith('--port=')) {
      portArg = int.parse(a.substring(7));
    } else if (a.startsWith('--slice=')) {
      slice = a.substring(8);
    } else if (a.startsWith('--timeout=')) {
      defaultTimeout = Duration(
        milliseconds: (double.parse(a.substring(10)) * 1000).round(),
      );
    } else if (a == '--pretty') {
      pretty = true;
    } else {
      args.add(a);
    }
  }
  vm = int.tryParse(Platform.environment['MCSM_VM'] ?? '') ?? vm;
  if (!argv.any((a) => a.startsWith('--season='))) {
    season = int.tryParse(Platform.environment['MCSM_SEASON'] ?? '') ?? 1;
  }
  if (season != 1 && season != 2) {
    stderr.writeln('--season / MCSM_SEASON must be 1 or 2, not $season');
    exit(2);
  }
  // S2's exe runs only under Wine (no VM install).
  if (season == 2) oracle = 'wine';
  if (oracle != 'vm' && oracle != 'wine') {
    stderr.writeln('--oracle / MCSM_ORACLE must be vm or wine, not $oracle');
    exit(2);
  }
  // Wine instance n's harness listens on 7878 + n (MCSM_HARNESS_PORT in
  // wine-oracle.sh): 7879, 7880, 7881; a Minecraft2.exe instance on 7889 + n
  // (wine-oracle-s2.sh): 7890, 7891.
  wineInstance =
      int.tryParse(Platform.environment['MCSM_WINE_INSTANCE'] ?? '') ?? 1;
  if (wineInstance < 1 || wineInstance > 9) {
    stderr.writeln('MCSM_WINE_INSTANCE must be 1-9, not $wineInstance');
    exit(2);
  }
  port =
      portArg ??
      (season == 2
          ? 7889 + wineInstance
          : (oracle == 'wine' ? 7878 + wineInstance : 7878));
  if (args.isEmpty || args[0] == '-h' || args[0] == '--help') {
    stdout.write(usage);
    return;
  }
  var code = 0;
  try {
    if (args[0] == 'run') {
      final script = File(args[1]).readAsLinesSync();
      for (final (i, raw) in script.indexed) {
        final line = raw.trim();
        if (line.isEmpty || line.startsWith('#')) continue;
        // ${NAME} is replaced from the environment (e.g. an output directory).
        final expanded = line.replaceAllMapped(
          RegExp(r'\$\{(\w+)\}'),
          (m) => Platform.environment[m[1]!] ?? '',
        );
        stderr.writeln('> $expanded');
        if (!await runCommand(splitLine(expanded))) {
          throw HarnessError('${args[1]}:${i + 1}: unknown command: $line');
        }
      }
    } else if (!await runCommand(args)) {
      stderr.write(usage);
      code = 2;
    }
  } on HarnessError catch (e) {
    stderr.writeln('error: $e');
    code = 1;
    // The DLL's watchdog gave up on a main-thread command: hung or slow?
    if (e.message.contains('main thread') && await hangCheck()) code = 3;
  } on TimeoutException catch (e) {
    stderr.writeln('timeout: ${e.message}');
    code = await hangCheck() ? 3 : 1;
  } on StateError catch (e) {
    stderr.writeln('error: ${e.message}');
    code = 1;
  } finally {
    await _cur?.close();
  }
  exit(code);
}
