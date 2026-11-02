// Read-only views of a look for tests and the frame recorder.
part of 'look_binding.dart';

extension LookBindingDebug on LookBinding {
  /// The light/SH parameters last packed for [agent]'s group [group] (tests).
  Map<String, Vector4>? debugPacked(
    String agent,
    String group, {
    bool lightmapped = false,
  }) => _packed['$agent|$group|$lightmapped'];

  /// The material constants last written to [agent]'s first draw (tests).
  Map<String, Vector4>? debugMaterialParams(String agent) {
    for (final o in _objects) {
      if (o.look.agent == agent && o.draws.isNotEmpty) {
        return o.draws.first.statics;
      }
    }
    return null;
  }

  int get draws => _objects.fold(0, (n, o) => n + o.draws.length);

  /// Every look object as of the last [update], for the player's frame
  /// recorder (debug only; nothing is computed until it is iterated).
  Iterable<LookObjectView> debugObjects() sync* {
    for (final o in _objects) {
      yield LookObjectView(
        o.look,
        o.agentNode,
        o.packed,
        [for (final d in o.draws) d.material],
        shown: o.draws.any((d) {
          if (d.prim?.visible == false) return false;
          for (Node? n = d.node; n != null; n = n.parent) {
            if (!n.visible) return false;
          }
          return true;
        }),
      );
    }
  }
}
