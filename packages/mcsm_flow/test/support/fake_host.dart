// A recording FlowHost for executor tests: chores finish the update after
// they reach their length (as PlaybackController::UpdateAll sets 0x1000),
// scripts finish when told, visibility scripts answer from a table, and every
// call is logged in order.
import 'package:mcsm_flow/mcsm_flow.dart';

class FakeController implements FlowController {
  FakeController(this.chore, this.priority, this.length);
  final String chore;
  final int priority;
  final double length;
  double time = 0;
  bool _ended = false, _finished = false, killed = false;

  @override
  bool get finished => _finished;

  /// One frame of `PlaybackController::UpdateAll`: the update after the end
  /// sets the finished flag.
  void advance(double dt) {
    if (_finished) return;
    if (_ended) {
      _finished = true;
      return;
    }
    time += dt;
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
  FakeHost({this.lengths = const {}, this.dialogs = const {}});

  /// Chore lengths by file name (default 1 s).
  final Map<String, double> lengths;

  /// Other dialogs by handle crc (Jump `mhJumpToDlg`).
  final Map<int, FlowDoc> dialogs;

  final log = <String>[];
  final controllers = <FakeController>[];
  final threads = <FakeThread>[];

  /// Visibility answers by script text (the chunk as the executor builds it).
  final visibility = <String, String?>{};

  /// Blocking scripts stay running until a test finishes them.
  bool scriptsFinishAtOnce = true;

  @override
  final properties = FakeProperties();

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
    final file = node.chore.file ?? node.chore.toString();
    log.add('play $file @$priority');
    final c = FakeController(file, priority, lengths[file] ?? 1);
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
  void doString(String text) => log.add('do $text');

  @override
  void callFunction(String name, List<Object?> args) =>
      log.add('call $name(${args.join(', ')})');

  @override
  FlowThread startScript(String text) {
    log.add('script $text');
    final t = FakeThread(text, finished: scriptsFinishAtOnce);
    threads.add(t);
    return t;
  }

  @override
  String? visibilityResult(String chunk) {
    log.add('vis $chunk');
    return visibility.containsKey(chunk) ? visibility[chunk] : 'true';
  }

  @override
  void warn(String message) => log.add('warn $message');
}
