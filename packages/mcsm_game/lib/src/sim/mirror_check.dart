// The boundary's self-check (perf plan C2): where a GameView's answers
// differ from the live game's. Used by the mirror tests and route_bench
// --mirror.
import 'dart:typed_data';

import 'package:mcsm_runtime/mcsm_runtime.dart';

import '../session/session.dart';
import 'game_view.dart';

String _jv(JointValue? v) =>
    v == null ? 'null' : '${v.rotation.storage} ${v.translation.storage}';

String _bits(List<double> m) =>
    [for (final v in m) (ByteData(8)..setFloat64(0, v)).getUint64(0)].join(',');

String _pose(Map<String, JointValue> p) => [
  for (final MapEntry(:key, :value) in p.entries)
    '$key ${_bits(value.rotation.storage)} ${_bits(value.translation.storage)}',
].join(';');

/// The replica's state as the player reads it: whether a chore moves the
/// agent (its poses are the world's, checked per agent).
bool _sameState(AgentState? a, AgentState b) {
  if (identical(a, b)) return true;
  if (a == null) return false;
  return (a.mover != null || a.moverAdditive != null) ==
      (b.mover != null || b.moverAdditive != null);
}

/// The differences between [v] and [g] (empty: the view mirrors the game):
/// time, frame, states (their order, and whether a chore moves each),
/// property agents, scenes, every live agent's lookup, anchor, local
/// transform, attachment, pose and world transform, and with [stores] every
/// named property set's parents and own keys. At most [limit] are listed.
/// A view over the sim's store gets no chore states and keeps no absolute
/// poses, which are left out.
List<String> mirrorDiff(
  GameSession g,
  GameView v, {
  bool stores = true,
  int limit = 20,
}) {
  final out = <String>[];
  void check(bool ok, String what) {
    if (!ok && out.length < limit) out.add(what);
  }

  final rt = g.runtime, vr = v.runtime;
  check(vr.time == rt.time, 'time ${vr.time} vs ${rt.time}');
  check(v.frame == g.frame, 'frame ${v.frame} vs ${g.frame}');
  final fromStore = v.store != null;
  final sk = rt.states.keys.toList(), vk = vr.states.keys.toList();
  check(fromStore || '$sk' == '$vk', 'state order');
  for (final MapEntry(:key, :value) in rt.states.entries) {
    check(fromStore || _sameState(vr.states[key], value), 'state $key');
    // The store holds the poses of live names only.
    if (fromStore && v.store!.liveIdOf(key) < 0) continue;
    for (final absolute in fromStore ? const [false] : const [false, true]) {
      check(
        _pose(vr.world.pose(key, absolute: absolute) ?? const {}) ==
            _pose(rt.world.pose(key, absolute: absolute) ?? const {}),
        'state pose $key${absolute ? ' (absolute)' : ''}',
      );
    }
  }
  check(
    '${v.propertyAgents}' == '${rt.propertyAgents.toList()}',
    'property agents ${v.propertyAgents.length} vs ${rt.propertyAgents.length}',
  );
  final scenes = [
    for (final s in g.scenes.active)
      '${s.name} ${s.hidden} ${s.renderPriority}',
  ];
  check(
    '$scenes' ==
        '${[for (final s in v.active) '${s.name} ${s.hidden} ${s.renderPriority}']}',
    'scenes',
  );
  final names = <String>{};
  for (final a in g.scenes.liveAgents) {
    if (!names.add(a.name.toLowerCase())) continue;
    final n = a.name;
    check(
      v.findAgent(n)?.data.index == g.scenes.findAgent(n)?.data.index,
      'findAgent $n',
    );
    check(v.slice.agent(n)?.index == g.slice.agent(n)?.index, 'slice $n');
    check(_jv(vr.world.anchor(n)) == _jv(rt.world.anchor(n)), 'anchor $n');
    check(_jv(vr.world.local(n)) == _jv(rt.world.local(n)), 'local $n');
    check(vr.world.parentOf(n) == rt.world.parentOf(n), 'parentOf $n');
    check(
      '${vr.world.pose(n)?.keys.toList()}' ==
          '${rt.world.pose(n)?.keys.toList()}',
      'pose $n',
    );
    check(
      _bits(vr.world.worldOf(n).storage) == _bits(rt.world.worldOf(n).storage),
      'worldOf $n',
    );
  }
  final b = vr.props.backing;
  if (stores && b != null && !vr.props.appliesDelta) {
    // A view that reads the published store in place: every set of the
    // game's, with its parents, its own keys in order and their values.
    for (final s in rt.props.sets) {
      final key = s.storeKey;
      if (key == null) continue;
      final e = b.setOf(key);
      if (!b.live(e)) {
        check(false, 'no set $key in the published store');
        continue;
      }
      check(
        '${[for (final p in b.parentsOf(e)) b.keyOf[p] ?? b.nameOf[p]]}' ==
            '${[for (final p in s.parents) p.storeKey ?? p.name]}',
        '$key parents',
      );
      final keys = b.ownKeysOf(e);
      check('$keys' == '${s.ownKeys.toList()}', '$key keys');
      for (final k in s.ownKeys) {
        final had = '${b.ownPropValue(e, k)}', want = '${s.own(k)}';
        if (had != want) {
          check(
            false,
            '$key ${k.toRadixString(16)}: $had in place (frame '
            '${b.reader?.frame} of store ${b.store}, ${b.missed} missed), '
            '$want',
          );
        }
      }
    }
  } else if (stores) {
    for (final s in rt.props.sets) {
      final key = s.storeKey;
      if (key == null) continue;
      final r = vr.props.byStoreKey(key);
      if (r == null) {
        check(false, 'no set $key');
        continue;
      }
      check(
        '${[for (final p in r.parents) p.storeKey ?? p.name]}' ==
            '${[for (final p in s.parents) p.storeKey ?? p.name]}',
        '$key parents',
      );
      final rk = r.ownKeys.toList(), sk = s.ownKeys.toList();
      check(
        '$rk' == '$sk',
        '$key keys: the game\'s only '
        '${[for (final k in sk)
          if (!rk.contains(k)) k.toRadixString(16)]}, '
        'the view\'s only '
        '${[for (final k in rk)
          if (!sk.contains(k)) k.toRadixString(16)]}',
      );
      for (final k in s.ownKeys) {
        check('${r.own(k)}' == '${s.own(k)}', '$key ${k.toRadixString(16)}');
      }
    }
  }
  return out;
}
