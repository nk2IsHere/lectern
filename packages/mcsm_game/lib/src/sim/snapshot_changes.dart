import 'package:mcsm_runtime/mcsm_runtime.dart'
    show PropSet, Runtime, lowerName;
import 'package:prismarine_kept/prismarine_kept.dart';

/// The agents that each snapshot applied to a replica changed, by
/// lower-cased name and, for the changes that the sim's store logs, by
/// entity. These are the agents whose anchors, poses, property sets or
/// attachments it changed. A snapshot that changed the live agents, the
/// scenes, the skeletons or the texture swaps changes every agent, as does
/// a change of attachments in a replica without the sim's store. The names
/// of a snapshot were added before its entities.
final class SnapshotChanges {
  /// The count of snapshots applied.
  int get serial => _serial;
  int _serial = 0;

  /// The serial of the last snapshot that changed every agent.
  int _everyAt = 0;

  /// The names and the entities of the last [_ring] snapshots by serial. A
  /// build that lags behind the sim applies many snapshots between two
  /// plans. A lag of more than the ring makes the plan walk every agent,
  /// which makes the build slower still.
  static const _ring = 128;
  final _names = [for (var i = 0; i < _ring; i++) KeptList<String>()];
  final _entities = [for (var i = 0; i < _ring; i++) KeptList<int>()];
  final _located = [for (var i = 0; i < _ring; i++) KeptList<String>()];

  /// The world's location version after the last snapshot whose changes of
  /// attachments are in [locatedOf], or -1.
  int locationsAt = -1;

  /// Starts the changes of the next snapshot.
  void begin() {
    _serial++;
    _names[_serial & (_ring - 1)].clear();
    _entities[_serial & (_ring - 1)].clear();
    _located[_serial & (_ring - 1)].clear();
  }

  /// Notes that the current snapshot changed the agent of lower-cased
  /// [name].
  void add(String name) => _names[_serial & (_ring - 1)].add(name);

  /// Notes that the current snapshot changed the agent of entity [id] of
  /// the sim's store.
  void addEntity(int id) => _entities[_serial & (_ring - 1)].add(id);

  /// Notes that the current snapshot changed the attachment of the agent of
  /// lower-cased [name], and the agent itself.
  void addLocated(String name) {
    add(name);
    _located[_serial & (_ring - 1)].add(name);
  }

  /// Notes that the current snapshot changed every agent.
  void every() => _everyAt = _serial;

  /// Returns true when the names of every snapshot after serial [since] are
  /// kept and none of those snapshots changed every agent.
  bool knownSince(int since) =>
      since >= _everyAt && since <= _serial && _serial - since <= _ring;

  /// The names that snapshot [serial] changed, while [knownSince] holds.
  List<String> namesOf(int serial) => _names[serial & (_ring - 1)];

  /// The entities that snapshot [serial] changed, while [knownSince] holds.
  List<int> entitiesOf(int serial) => _entities[serial & (_ring - 1)];

  /// The agents whose attachment snapshot [serial] changed, while
  /// [knownSince] holds.
  List<String> locatedOf(int serial) => _located[serial & (_ring - 1)];

  /// Notes the agents of [sets] and of the sets that inherit from them, the
  /// property sets of [runtime] that the current snapshot changed. More
  /// than [_setWalk] sets reached change every agent.
  void addSets(Runtime runtime, List<PropSet> sets) {
    if (sets.isEmpty) return;
    final seen = _seen..clear();
    final stack = _stack..clear();
    for (var i = 0; i < sets.length; i++) {
      if (seen.add(sets[i])) stack.add(sets[i]);
    }
    while (stack.isNotEmpty) {
      final s = stack.removeLast();
      if (runtime.agentsOfSet(s) case final names?) {
        for (var i = 0; i < names.length; i++) {
          add(lowerName(names[i]));
        }
      }
      final children = s.children;
      for (var i = 0; i < children.length; i++) {
        if (seen.add(children[i])) stack.add(children[i]);
      }
      if (seen.length > _setWalk) {
        every();
        break;
      }
    }
    seen.clear();
    stack.clear();
  }

  static const _setWalk = 4096;
  final _seen = KeptSet<PropSet>.identity();
  final _stack = KeptList<PropSet>();
}
