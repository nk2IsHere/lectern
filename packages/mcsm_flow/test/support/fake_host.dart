// A recording FlowHost for executor tests: chores finish the update after
// they reach their length (as PlaybackController::UpdateAll sets 0x1000),
// scripts finish when told, visibility scripts answer from a table, and every
// call is logged in order.
import 'package:mcsm_flow/mcsm_flow.dart';

class FakeController implements FlowController {
  FakeController(
    this.chore,
    this.priority,
    this.length, {
    this.looping = false,
  });
  final String chore;
  final int priority;
  final double length;

  /// A looping chore wraps at its end and never finishes by itself.
  final bool looping;
  double time = 0;
  bool _ended = false, _finished = false, killed = false;

  @override
  bool get finished => _finished;

  /// One frame of `PlaybackController::UpdateAll`: the update after the end
  /// sets the finished flag.
  void advance(double dt) {
    if (_finished || paused) return;
    if (_ended) {
      _finished = true;
      return;
    }
    time += dt;
    if (looping) {
      if (length > 0) time %= length;
      return;
    }
    if (time >= length) {
      time = length;
      _ended = true;
    }
  }

  @override
  void stopAndKill() {
    killed = true;
    _finished = true;
  }

  bool paused = false;

  @override
  void pause() => paused = true;

  @override
  void resume() => paused = false;
}

class FakeThread implements FlowThread {
  FakeThread(this.text, {this.finished = true});
  final String text;
  @override
  bool finished;
}

class FakeProperties implements PropertyAccess {
  final values = <String, Map<int, FlowProp>>{};
  final writes = <String>[];

  /// The agent bound as Game Logic (null: none).
  String? gameLogicAgent = 'logic_game';

  void seed(String agent, FlowSym key, String type, Object? value) =>
      (values[agent.toLowerCase()] ??= {})[key.crc] = FlowProp(
        key,
        type,
        value,
      );

  String? _resolve(String? agent) => agent ?? gameLogicAgent;

  @override
  bool get hasGameLogic => gameLogicAgent != null;

  @override
  bool hasAgent(String agent) => values.containsKey(agent.toLowerCase());

  @override
  FlowProp? get(String? agent, int key) =>
      values[_resolve(agent)?.toLowerCase()]?[key];

  @override
  void set(String? agent, FlowProp value) {
    final a = _resolve(agent)!;
    writes.add('$a.${value.key}=${value.value}');
    (values[a.toLowerCase()] ??= {})[value.key.crc] = value;
  }
}

class FakeHost implements FlowHost {
  FakeHost({Map<String, double>? lengths, Map<int, FlowDoc>? dialogs})
    : lengths = lengths ?? {},
      dialogs = dialogs ?? {};

  /// Chore lengths by file name (default 1 s).
  final Map<String, double> lengths;

  /// Other dialogs by handle crc (Jump `mhJumpToDlg`).
  final Map<int, FlowDoc> dialogs;

  final log = <String>[];

  /// `DlgManager+0x40` as each Exchange/Chore play saw it (with [manager]).
  DlgManager? manager;
  final playedInstances = <int?>[];
  final controllers = <FakeController>[];
  final threads = <FakeThread>[];

  /// Visibility results by chunk (as the executor builds it); default
  /// `["true"]`.
  final visibility = <String, List<String>>{};

  /// Runs inside [doString] (a test can stop or run dialogs from a callback).
  void Function(String text)? onDo;

  /// Blocking scripts stay running until a test finishes them.
  bool scriptsFinishAtOnce = true;

  @override
  final FakeProperties properties = FakeProperties();

  @override
  double clock = 0;

  @override
  double timeScale = 1;

  /// One frame before `DlgManager.update`: the clock and every controller.
  void frame(double dt) {
    clock += dt;
    for (final c in controllers) {
      c.advance(dt);
    }
  }

  @override
  FlowDoc? dialog(FlowHandle handle) => dialogs[handle.crc];

  @override
  FlowController? playExchange(ExchangeNode node, int priority) {
    playedInstances.add(manager?.lastExchangeInstance);
    final file = node.chore.file ?? node.chore.toString();
    log.add('play $file @$priority');
    final c = FakeController(file, priority, lengths[file] ?? 1);
    controllers.add(c);
    return c;
  }

  @override
  FlowController? playChore(ChoreNode node, int priority) {
    playedInstances.add(manager?.lastExchangeInstance);
    final file = node.chore.file ?? node.chore.toString();
    log.add('chore $file @$priority${node.looping ? ' loop' : ''}');
    final c = FakeController(
      file,
      priority,
      lengths[file] ?? 1,
      looping: node.looping,
    );
    controllers.add(c);
    return c;
  }

  @override
  void setIdle(
    String group,
    int slot,
    FlowHandle chore, {
    required int style,
    required double time,
  }) => log.add(
    'idle $group/$slot ${chore.isNull ? 'null' : chore} style $style time $time',
  );

  @override
  void clearIdleGroup(String group) => log.add('idle clear $group');

  @override
  void doString(String text) {
    log.add('do $text');
    onDo?.call(text);
  }

  /// Runs after each [callFunction] is logged (a test's Lua callback).
  void Function(Object function, List<Object?> args)? onCall;

  @override
  void callFunction(Object function, List<Object?> args) {
    log.add('call $function(${args.join(', ')})');
    onCall?.call(function, args);
  }

  @override
  FlowThread startScript(String text) {
    log.add('script $text');
    final t = FakeThread(text, finished: scriptsFinishAtOnce);
    threads.add(t);
    return t;
  }

  @override
  List<String> visibilityResults(String chunk) {
    log.add('vis $chunk');
    return visibility[chunk] ?? const ['true'];
  }

  /// [log] lines starting with [prefix].
  List<String> lines(String prefix) => [
    for (final l in log)
      if (l.startsWith(prefix)) l,
  ];

  @override
  void warn(String message) => log.add('warn $message');
}
