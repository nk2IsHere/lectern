// The Mac-side client of the exe harness (tools/oracle/harness/README.md):
// talks JSON lines to the harness DLL inside the VM's GameApp.exe through
//   ssh home-workstation ssh -p <vm port> -W 127.0.0.1:7878 mcsm@127.0.0.1
//
//   dart tools/oracle/harness.dart [--vm=N] [--port=P] [--pretty] <command> [args...]
//   dart tools/oracle/harness.dart run <script>   (one command per line, one connection)
//
// Commands: see `usage` below, or `help` for the DLL's own list.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

const usage = '''
usage: dart tools/oracle/harness.dart [--vm=N] [--port=P] [--pretty] <command> [args...]

  hello | help | status | ping          greeting / the DLL's command list / frame, dt, gate, capture
  restart                               restart GameApp.exe in the VM (no clicks) and reconnect
  call <cmd> [json-object]              any command, raw ({"cmd":<cmd>, ...json})
  lua <code>                            Lua on the main state (pcall); prints the returned values
  thread <code>                         Lua as the game's DoString (a script thread)
  h <fn> [json-arg...]                  harness.lua's H.<fn>(args...)
  state [pattern]                       frame, scenes, camera, dialog, agents (names matching), chores
  dialog | choices | choose <i>         the dialog, its node, the choices on screen; pick button i
  pause | resume [dt] | step [n] [dt]   hold / run / run n frames and hold (dt = fixed frame dt)
  dt <seconds>                          fixed frame dt (0 = wall clock)
  wait <lua-expr> [timeout-s]           until the expression is truthy (checked after each frame)
  waitframes <n> [timeout-s]            until n more frames ran
  capture <vm-dir> [every] [count]      save the back buffer at Present to <vm-dir>/f<frame>.png
  capture-stop | capture-flush
  shot <vm-path.png>                    the next presented frame
  input <key> [press|down|up]           a key/button through the engine's input queue (VK names: w, space, f1, 0x57, lmb)
  gate [open|closed]                    the input gate (window-active flag)
  debug-buttons                         the current project's debug-menu buttons
  debug-start <project> <button>        what the debug menu does: switch project if needed, then press the button (text or index)
  events [seconds] [out.jsonl]          stream events (visible, chore_start, sound) for a while
  fetch <vm-dir> <local-dir>            copy a VM directory to the Mac (scp through the workstation)
  <any DLL command> [key=value...]      e.g. trace, mem.read addr=0xdd3ce8 len=4, events.log path=C:/x.jsonl
  run <script>                          a file of these commands (one per line, # comments, `sleep <s>`, `echo <text>`,
                                        \${NAME} from the environment)
''';

class Harness {
  final Process proc;
  final StreamIterator<String> lines;
  Map<String, dynamic> hello = {};
  int nextId = 1;
  final events = <Map<String, dynamic>>[];
  void Function(Map<String, dynamic>)? onEvent;

  Harness(this.proc, this.lines);

  static Future<Harness> connect({int vm = 1, int port = 7878}) async {
    final p = 2221 + vm;
    final proc = await Process.start('ssh', [
      '-T',
      '-o', 'BatchMode=yes',
      'home-workstation',
      'ssh -T -o BatchMode=yes -o LogLevel=ERROR -p $p -W 127.0.0.1:$port mcsm@127.0.0.1',
    ]);
    proc.stderr.transform(utf8.decoder).listen((s) {
      for (final l in const LineSplitter().convert(s)) {
        if (l.contains('post-quantum') || l.contains('may be vulnerable') || l.contains('upgraded') || l.contains('pq.html') || l.trim().isEmpty) continue;
        stderr.writeln('ssh: $l');
      }
    });
    final it = StreamIterator(proc.stdout.transform(utf8.decoder).transform(const LineSplitter()));
    final h = Harness(proc, it);
    if (!await it.moveNext().timeout(const Duration(seconds: 30), onTimeout: () => false)) {
      throw StateError('no greeting from the harness (game not running, DLL not loaded, or VM paused?)');
    }
    h.hello = jsonDecode(it.current) as Map<String, dynamic>;
    return h;
  }

  /// Sends a request and waits for its reply (events seen meanwhile go to onEvent).
  Future<dynamic> call(String cmd, [Map<String, dynamic> args = const {}, Duration? timeout]) async {
    final id = nextId++;
    proc.stdin.writeln(jsonEncode({'id': id, 'cmd': cmd, ...args}));
    await proc.stdin.flush();
    final end = timeout == null ? null : DateTime.now().add(timeout);
    while (true) {
      final left = end?.difference(DateTime.now());
      if (left != null && left.isNegative) throw TimeoutException('$cmd: no reply');
      final ok = await (left == null ? lines.moveNext() : lines.moveNext().timeout(left, onTimeout: () => throw TimeoutException('$cmd: no reply')));
      if (!ok) throw StateError('connection closed');
      final m = jsonDecode(lines.current) as Map<String, dynamic>;
      if (m.containsKey('ev')) {
        final e = (m['ev'] as Map).cast<String, dynamic>();
        events.add(e);
        onEvent?.call(e);
        continue;
      }
      if (m['id'] != id) continue;
      if (m['ok'] == true) return m['result'];
      throw HarnessError('$cmd: ${m['error']}');
    }
  }

  /// Reads event lines for a while (after events.subscribe).
  Future<void> pump(Duration d) async {
    final end = DateTime.now().add(d);
    while (true) {
      final left = end.difference(DateTime.now());
      if (left.isNegative) return;
      final ok = await lines.moveNext().timeout(left, onTimeout: () => false);
      if (!ok) return;
      final m = jsonDecode(lines.current) as Map<String, dynamic>;
      if (m.containsKey('ev')) {
        final e = (m['ev'] as Map).cast<String, dynamic>();
        events.add(e);
        onEvent?.call(e);
      }
    }
  }

  Future<void> close() async {
    await proc.stdin.close();
    proc.kill();
  }
}

class HarnessError implements Exception {
  final String message;
  HarnessError(this.message);
  @override
  String toString() => message;
}

bool pretty = false;

void out(Object? v) {
  if (v is String) {
    print(v);
  } else {
    print(pretty ? const JsonEncoder.withIndent('  ').convert(v) : jsonEncode(v));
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

String luaQuote(String s) => '"${s.replaceAll('\\', '\\\\').replaceAll('"', '\\"')}"';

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

Future<void> fetch(String vmDir, String localDir) async {
  final p = 2221 + vm;
  final w = vm == 1 ? '/mnt/storagelinux/mcsm/oracle' : '/mnt/storagelinux/mcsm/oracle$vm';
  final src = vmDir.replaceAll('\\', '/');
  final name = src.split('/').where((s) => s.isNotEmpty).last;
  final stage = '$w/fetch';
  var r = await Process.run('ssh', [
    '-o', 'BatchMode=yes', 'home-workstation',
    'rm -rf $stage && mkdir -p $stage && scp -q -r -o BatchMode=yes -o LogLevel=ERROR -P $p "mcsm@127.0.0.1:$src" $stage/',
  ]);
  if (r.exitCode != 0) throw HarnessError('fetch (VM → workstation): ${r.stderr}');
  await Directory(localDir).create(recursive: true);
  r = await Process.run('scp', ['-q', '-r', '-o', 'BatchMode=yes', 'home-workstation:$stage/$name', localDir]);
  if (r.exitCode != 0) throw HarnessError('fetch (workstation → Mac): ${r.stderr}');
  print('fetched $vmDir -> $localDir/$name');
}

Future<void> debugStart(Harness h, String project, String button) async {
  final cur = await h.call('h', {'fn': 'project'});
  if (cur != project) {
    stderr.writeln('switching project $cur -> $project');
    await h.call('h', {'fn': 'switch', 'args': [project]});
    // The switch is a ResetGame at the next script update; wait for the new
    // project's debug menu to be registered.
    await h.call('wait', {
      'lua': 'SubProject_GetCurrent() == ${luaQuote(project)} and DebugMenu_AddButton ~= nil and #((function() for i = 1, 255 do local n, v = debug.getupvalue(DebugMenu_AddButton, i); if n == "mButtonInfo" then return v end; if not n then break end end return {} end)()) > 0',
      'timeout': 180,
    }, const Duration(seconds: 200));
  }
  final which = int.tryParse(button) ?? button;
  out(await h.call('h', {'fn': 'debug_press', 'args': [which]}));
}

int port = 7878;
Harness? _cur;

/// The connection, opened on first use (so `restart` works with no game running).
Future<Harness> get curH async => _cur ??= await Harness.connect(vm: vm, port: port);

/// Restarts GameApp.exe in the VM (kills only the VM's GameApp; no clicks) and
/// reconnects once the harness in the new process answers.
Future<void> restart() async {
  await _cur?.close();
  _cur = null;
  final o = File.fromUri(Platform.script).parent.path;
  final r = await Process.run('$o/vm.sh', [
    r'Get-Process GameApp -EA SilentlyContinue | % { Stop-Process -Id $_.Id -Force }; Start-Sleep 2; schtasks /run /tn oracle-game | Out-Null; "started"',
  ], environment: {'MCSM_VM': '$vm'});
  if (!'${r.stdout}'.contains('started')) throw HarnessError('restart: ${r.stdout}${r.stderr}');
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
      if (DateTime.now().isAfter(end)) throw HarnessError('restart: the harness did not answer in 180 s');
    }
  }
  out(await (await curH).call('status'));
}

/// Runs one command; returns false for an unknown one.
Future<bool> runCommand(List<String> a) async {
  if (a.isEmpty) return true;
  if (a[0] == 'restart') {
    await restart();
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
    case 'ping' || 'help' || 'status' || 'pause' || 'capture-stop' || 'capture-flush':
      out(await h.call(cmd.replaceAll('-', '.')));
    case 'call':
      final extra = rest.length > 1 ? (jsonDecode(rest[1]) as Map).cast<String, dynamic>() : <String, dynamic>{};
      out(await h.call(rest[0], extra));
    case 'lua':
      out(await h.call('lua', {'code': rest.join(' ')}));
    case 'thread':
      out(await h.call('lua.thread', {'code': rest.join(' ')}));
    case 'h':
      out(await h.call('h', {'fn': rest[0], 'args': rest.skip(1).map(parseArg).toList()}));
    case 'state':
      out(await h.call('h', {
        'fn': 'state',
        'args': [
          {if (arg(0) != null) 'pattern': arg(0)},
        ],
      }));
    case 'dialog' || 'choices':
      out(await h.call('h', {'fn': cmd}));
    case 'choose':
      out(await h.call('h', {'fn': 'choose', 'args': [int.parse(rest[0])]}));
    case 'resume':
      out(await h.call('resume', {if (arg(0) != null) 'dt': parseNum(arg(0))}));
    case 'step':
      out(await h.call('step', {'n': int.parse(arg(0) ?? '1'), if (arg(1) != null) 'dt': parseNum(arg(1))}));
    case 'dt':
      out(await h.call('dt', {'value': parseNum(rest[0])}));
    case 'wait':
      final t = parseNum(arg(1)) ?? 60;
      out(await h.call('wait', {'lua': rest[0], 'timeout': t}, Duration(seconds: t.toInt() + 30)));
    case 'waitframes':
      final t = parseNum(arg(1)) ?? 60;
      out(await h.call('wait', {'frames': int.parse(rest[0]), 'timeout': t}, Duration(seconds: t.toInt() + 30)));
    case 'capture':
      out(await h.call('capture', {
        'dir': rest[0],
        if (arg(1) != null) 'every': int.parse(arg(1)!),
        if (arg(2) != null) 'count': int.parse(arg(2)!),
      }));
    case 'shot':
      out(await h.call('shot', {'path': rest[0]}, const Duration(seconds: 60)));
    case 'input':
      out(await h.call('input', {'key': rest[0], 'action': arg(1) ?? 'press'}));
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
      h.onEvent = (e) => sink != null ? sink.writeln(jsonEncode(e)) : print(jsonEncode(e));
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
      out(await h.call(cmd, m, const Duration(seconds: 600)));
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
      await Future.delayed(Duration(milliseconds: ((parseNum(rest[0]) ?? 1) * 1000).toInt()));
    case 'echo':
      print(rest.join(' '));
  }
  return true;
}

Future<void> main(List<String> argv) async {
  final args = <String>[];
  for (final a in argv) {
    if (a.startsWith('--vm=')) {
      vm = int.parse(a.substring(5));
    } else if (a.startsWith('--port=')) {
      port = int.parse(a.substring(7));
    } else if (a == '--pretty') {
      pretty = true;
    } else {
      args.add(a);
    }
  }
  vm = int.tryParse(Platform.environment['MCSM_VM'] ?? '') ?? vm;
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
        final expanded = line.replaceAllMapped(RegExp(r'\$\{(\w+)\}'), (m) => Platform.environment[m[1]!] ?? '');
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
  } on TimeoutException catch (e) {
    stderr.writeln('timeout: ${e.message}');
    code = 1;
  } on StateError catch (e) {
    stderr.writeln('error: ${e.message}');
    code = 1;
  } finally {
    await _cur?.close();
  }
  exit(code);
}
