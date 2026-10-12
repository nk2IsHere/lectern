// The dialog executor's engine side over a GameSession (FlowHost). Lua,
// properties and the clock; Exchanges, idles, jumps and Script nodes are
// bound with the Dlg* API.
import 'package:mcsm_flow/mcsm_flow.dart';

import 'session.dart';

class SessionFlowHost implements FlowHost {
  SessionFlowHost(this.session) : properties = SessionProperties(session);
  final GameSession session;

  @override
  final PropertyAccess properties;

  @override
  double get clock => session.clock;

  @override
  double get timeScale => session.scenes.bottomScene?.timeScale ?? 1;

  @override
  FlowDoc? dialog(FlowHandle handle) => null;

  @override
  FlowController? playExchange(ExchangeNode node, int priority) => null;

  @override
  void setIdle(
    String group,
    int slot,
    FlowHandle chore, {
    required int style,
    required double time,
  }) {}

  @override
  void clearIdleGroup(String group) {}

  @override
  void doString(String text) => session.lua.sm.doString(text);

  @override
  void callFunction(Object function, List<Object?> args) =>
      session.lua.sm.start(function, args);

  @override
  FlowThread startScript(String text) =>
      throw UnsupportedError('Script nodes need the Dlg API binding');

  @override
  List<String> visibilityResults(String chunk) =>
      session.lua.sm.doString(chunk);

  @override
  void warn(String message) => session.log('ScriptError: $message');
}

/// Rules' property access: agents by name, the Game Logic set when bound.
class SessionProperties implements PropertyAccess {
  SessionProperties(this.session);
  final GameSession session;

  /// `GameLogicSetAgent`'s agent name.
  String? gameLogicAgent;

  @override
  bool get hasGameLogic => gameLogicAgent != null;

  @override
  bool hasAgent(String agent) => session.scenes.findAgent(agent) != null;

  @override
  FlowProp? get(String? agent, int key) {
    final name = agent ?? gameLogicAgent;
    if (name == null) return null;
    final v = session.agentProps(name).get(key);
    return v == null ? null : FlowProp(FlowSym(key), v.type, v.value);
  }

  @override
  void set(String? agent, FlowProp value) {
    final name = agent ?? gameLogicAgent;
    if (name == null) return;
    final s = session.agentProps(name);
    if (s.get(value.key.crc) == null) {
      s.create(value.key.crc, value.type, value.value);
    } else {
      s.set(value.key.crc, value.value);
    }
  }
}
