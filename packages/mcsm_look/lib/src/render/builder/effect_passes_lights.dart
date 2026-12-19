part of 'effect_passes.dart';

/// The kinds of light agent that an agent can be, as bits: an EnvLight, an
/// Environment and an EnvLightGroup.
const lightKind = 1, envKind = 2, groupKind = 4;

/// The light kinds of a source's agents by their places in the agent list
/// [agents], as of the source's walk [walk], and the places of the agents
/// of a kind in order. [every] is set when the next frame reads every
/// agent's kinds.
final class LightKinds {
  List<SceneAgent>? agents;
  int walk = -1;
  bool every = true;
  // alloc: once per source
  var kinds = Uint8List(0);

  // alloc: once per source
  final listed = KeptList<int>();

  /// Each agent's place by its number, -1 for none.
  // alloc: once per source
  var _placeOf = Int32List(0);

  // alloc-cold: more agents than any list before
  void _grow(int n) => kinds = Uint8List(n * 2);

  void _placeAt(int id, int at) {
    if (id >= _placeOf.length) _growPlaces(id);
    _placeOf[id] = at;
  }

  // alloc-cold: an agent number past the places
  void _growPlaces(int id) {
    final n = id + 1 > _placeOf.length * 2 ? id + 1 : _placeOf.length * 2;
    _placeOf = Int32List(n)
      ..fillRange(0, n, -1)
      ..setRange(0, _placeOf.length, _placeOf);
  }

  int _placeOfId(int id) => id >= 0 && id < _placeOf.length ? _placeOf[id] : -1;
}

final _lightKinds = Expando<LightKinds>('light kinds');

/// The light kinds of [agents], [f]'s source's agent list: last frame's with
/// the kinds of the agents that the source made again since, else every
/// agent's read.
LightKinds lightKindsOf(BuildFrame f, List<SceneAgent> agents) {
  // alloc: once per source
  final k = _lightKinds[f.source] ??= LightKinds();
  if (!_lightKindsOfChanged(f, agents, k)) _lightKindsOfEvery(f, agents, k);
  return k;
}

/// Reads the kinds of every agent of [agents] into [k].
void _lightKindsOfEvery(BuildFrame f, List<SceneAgent> agents, LightKinds k) {
  if (k.kinds.length < agents.length) k._grow(agents.length);
  k
    ..every = false
    .._placeOf.fillRange(0, k._placeOf.length, -1)
    ..listed.clear();
  for (var i = 0; i < agents.length; i++) {
    final a = agents[i];
    // An agent without a number or a keys' version is read in every frame.
    if (a.id >= 0 && a.keysVersion != null) {
      k._placeAt(a.id, i);
    } else {
      k.every = true;
    }
    final kind = k.kinds[i] = _kindOf(f, a);
    if (kind != 0) k.listed.add(i);
  }
  final source = f.source;
  k
    ..agents = agents
    ..walk = source is ChangedAgents ? (source as ChangedAgents).walks : -1;
}

/// Reads the kinds of the agents that [f]'s source made again since [k]'s
/// walk. Returns false when every agent's kinds must be read: the source does
/// not list its changes, the list is another, an agent is not at its place
/// or an agent came to be or stopped being of a light kind.
bool _lightKindsOfChanged(BuildFrame f, List<SceneAgent> agents, LightKinds k) {
  final source = f.source;
  if (source is! ChangedAgents || k.every || !identical(agents, k.agents)) {
    return false;
  }
  final changes = source as ChangedAgents;
  final changed = _kindsChanged..clear();
  if (!changes.changedSince(k.walk, changed)) return false;
  // More changes than agents cost more than a walk of every agent.
  if (changed.length > agents.length) return false;
  for (var i = 0; i < changed.length; i++) {
    final a = changed[i];
    final at = k._placeOfId(a.id);
    if (at < 0 || !identical(agents[at], a)) return false;
    final kind = _kindOf(f, a);
    if ((kind == 0) != (k.kinds[at] == 0)) return false;
    k.kinds[at] = kind;
  }
  k.walk = changes.walks;
  return true;
}

/// The agents that the source made again since the kinds, in scratch.
// alloc: once per isolate
final _kindsChanged = KeptList<SceneAgent>();

/// Which of the light kinds [a] is, from its keys, kept by the frame memory.
int _kindOf(BuildFrame f, SceneAgent a) {
  // alloc: the slot's first memo
  final kinds = f.memory.agentMemo['light kinds'] ??= AgentMemo();
  var kind = agentMemoGet(kinds, a);
  if (identical(kind, agentMemoMiss)) {
    kind = agentMemoPut(kinds, a, (
      a.keys('EnvLight - Type') != null,
      a.keys('Env - Groups') != null,
      a.keys('EnvLightGroup - Groups') != null,
    ));
  }
  final (isLight, isEnv, isGroup) = kind as (bool, bool, bool);
  return (isLight ? lightKind : 0) |
      (isEnv ? envKind : 0) |
      (isGroup ? groupKind : 0);
}
