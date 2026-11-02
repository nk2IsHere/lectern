// Which agents are drawn camera facing, and their facing type.
part of 'scene_binding.dart';

extension _BindingFacing on SceneBinding {
  void _readCameraFacing(Iterable<String> agents, PropertyLookup props) {
    for (final agent in agents) {
      final key = lowerName(agent);
      final on = props(agent, 'Camera Facing') == true;
      if (on) {
        final t = props(agent, 'Camera Facing Type');
        _facing[key] = switch (t) {
          {'mCameraFacingType': final num n} => n.toInt(),
          final num n => n.toInt(),
          _ => 0,
        };
      } else if (_facing.remove(key) != null) {
        // Back to the agent's own orientation (render scale kept).
        final a = _agent(agent);
        if (a == null) continue;
        for (final c in a.node.children) {
          if (_agentNames.contains(lowerName(c.name))) continue;
          if (a.base[c] case final m?) c.localTransform = a.scaled(m);
        }
      }
    }
  }
}
