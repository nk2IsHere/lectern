// What the dialog executor needs from the engine (docs/formats/dialog-runtime.md).

import '../model/flow.dart';
import '../model/ids.dart';
import '../model/nodes.dart';
import '../model/props.dart';

/// A PlaybackController an Exchange plays.
abstract interface class FlowController {
  /// The finished flag (0x1000): set by the update after the chore reached
  /// its end, or by a kill.
  bool get finished;

  /// Stop + Kill, no fade (Exchange Stop, 0x96e5f0).
  void stopAndKill();

  /// `DlgPause` (0x5fc2f0) and `DlgResume` (played again if paused).
  void pause();
  void resume();
}

/// A ScriptThread a Script node started.
abstract interface class FlowThread {
  bool get finished;
}

/// Agents' properties, as Rules read and write them. A null agent is the
/// Game Logic set (`GameLogicSetAgent`; REPORT-rules Q1).
abstract interface class PropertyAccess {
  /// A Game Logic set is bound (until then every rule test is false).
  bool get hasGameLogic;

  /// [agent] exists in a loaded scene (`Agent::Find`, case-insensitive).
  bool hasAgent(String agent);

  /// The value for Symbol [key]: [agent]'s own keys, then its parents depth
  /// first; null if absent.
  FlowProp? get(String? agent, int key);

  /// Writes [value] into [agent]'s own set (overriding a parent's), firing
  /// the engine's key callbacks.
  void set(String? agent, FlowProp value);
}

/// The engine under the executor: Lua, chores, idles, properties, dialogs.
abstract interface class FlowHost {
  /// Seconds, monotonic (Time conditions accumulate its deltas).
  double get clock;

  /// The active scene's time scale (Time conditions, 0x4949e0).
  double get timeScale;

  /// A dialog by handle (Jump `mhJumpToDlg`), or null if not loaded.
  FlowDoc? dialog(FlowHandle handle);

  /// Plays [node]'s chore (or its Exchange-generated chore) at [priority];
  /// null when nothing could play.
  FlowController? playExchange(ExchangeNode node, int priority);

  /// A Chore node's play (0x969730): [node]'s chore through a new
  /// PlaybackController at [priority] (`mPriority`, an int), bound to the
  /// active scene's time scale; looping (controller flag 0x40) when
  /// `node.looping`; faded in over 0.25 s (0x6eb480) when the chore's
  /// `mFlags & 2`, else played at once. Null when the chore doesn't load.
  FlowController? playChore(ChoreNode node, int priority);

  /// `IdleSlot::Set` in [group]; a null [chore] clears the slot. [style] and
  /// [time] are the node's (1 / −1 = the slot defaults).
  void setIdle(
    String group,
    int slot,
    FlowHandle chore, {
    required int style,
    required double time,
  });

  /// Clears every slot of [group] with the out defaults.
  void clearIdleGroup(String group);

  /// `ScriptManager::DoString` (node callbacks, retire scripts): load and
  /// start a ScriptThread, resumed at once.
  void doString(String text);

  /// `Callbacks::Call` of a `LUAFunction` (dialog begin/end, choices
  /// available): [function] (the ref the registration resolved) on a new
  /// ScriptThread, resumed at once.
  void callFunction(Object function, List<Object?> args);

  /// A Script node's text, loaded with `_ENV` = `{self = nil}` over the
  /// globals and started as a ScriptThread, resumed at once.
  FlowThread startScript(String text);

  /// `DoString` of a visibility [chunk] (chunk name = the text): every
  /// result as `lua_tolstring`/`luaL_tolstring` gives it; `["FAILED"]` when
  /// it doesn't compile; none when it raises (REPORT-rules Q7).
  List<String> visibilityResults(String chunk);

  PropertyAccess get properties;

  /// A ScriptError-channel warning (the 25-step cap, unsupported nodes).
  void warn(String message);
}
