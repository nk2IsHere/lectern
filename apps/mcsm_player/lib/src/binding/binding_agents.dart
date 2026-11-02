// An agent's nodes found and recorded on first use, and its re-parenting
// by `Scene: Location Info`.
part of 'scene_binding.dart';

extension _BindingAgents on SceneBinding {
  _AgentNodes? _agent(String name) {
    // A hit without putIfAbsent's capturing closure (perf4: every binding,
    // the UI hosts' too, looks every agent of the game's states up each
    // frame).
    final key = lowerName(name);
    final hit = _agents[key];
    if (hit != null || _agents.containsKey(key)) return hit;
    return _agents[key] = _newAgent(name);
  }

  _AgentNodes? _newAgent(String name) {
    final node = _nodes[lowerName(name)];
    if (node == null) return null;
    final a = _AgentNodes(node);
    void walk(Node n) {
      for (final c in n.children) {
        // Another agent's node ends the walk; a mesh node that merely
        // shares its agent's name (a rigid mesh agent) is the agent's own.
        if (identical(_nodes[lowerName(c.name)], c)) continue;
        if (c.mesh != null || c.children.isEmpty) a.drawables.add(c);
        a.joints.putIfAbsent(c.name, () {
          final t = Vector3.zero(), s = Vector3.zero();
          c.localTransform.decompose(t, Quaternion.identity(), s);
          a.scales[c.name] = s;
          a.rest[c] = c.localTransform.clone();
          return c;
        });
        final prefix = '${node.name}/';
        if (c.name.startsWith(prefix)) {
          a.meshByStem[c.name.substring(prefix.length).toLowerCase()] = c;
          // As loaded: the prop's mesh shows, the alternates are hidden. A
          // mesh node from a prefab has children, so it isn't one of the
          // drawables below; without this, going back to the loaded meshes
          // showed every alternate at once (a struggle's A prompt after a
          // keyboard struggle drew all ten key and button meshes, 2026-10-24).
          a.loaded[c] = c.visible;
          if (c.getComponents<ForeignComponent>().any(
            (f) => f.spec.type == 'telltale.altMesh',
          )) {
            a.hasAltMeshes = true;
          }
        }
        walk(c);
      }
    }

    walk(node);
    // The .fscene's start visibility sits on the agent node: it moves to the
    // agent's own drawables, so attached agents draw on.
    for (final d in a.drawables) {
      _own[d] = d.visible;
      a.loaded[d] = d.visible;
    }
    if (!node.visible) {
      node.visible = true;
      a.visible = false;
      for (final d in a.drawables) {
        d.visible = false;
      }
    }
    for (final stem in _meshes[lowerName(name)] ?? const <String>[]) {
      final n = a.joints['${node.name}/$stem'] ?? a.joints[stem];
      if (n == null) continue;
      final key = 'Mesh $stem - Visible';
      a.meshKeys.add((n, key, symbolOf(key)));
    }
    return a;
  }

  /// `Scene: Location Info`'s handler (0x4ebfa0): the node moves under the
  /// target agent's root (node [LocationInfo.rootNode] or the agent's own
  /// Symbol) or the joint whose name or Symbol is the node, else under the
  /// scene root when unattached; its local transform becomes the info's
  /// (mirrored) and the Mover restarts there. A target agent that isn't
  /// there detaches the node to the scene root (0x6d8de0 returns no node,
  /// 0x4ebfa0 → 0x6b1fd0); one live in another scene host is left alone.
  bool _reparent(String agent, _AgentNodes a, LocationInfo li) {
    Node target;
    if (!li.attached) {
      target = root;
    } else if (_agent(li.agent) case final t?) {
      // 0x6d8de0: the agent's root node, replaced by the skeleton bone whose
      // Symbol is the node (0x68d8d0) when there is one; a node the skeleton
      // lacks keeps the root (the mine-cart riders: their carts' skeleton
      // has no bone of the authored seat Symbol).
      target = t.node;
      if (li.node != LocationInfo.rootNode && li.node != symbolOf(li.agent)) {
        for (final MapEntry(key: name, value: n) in t.joints.entries) {
          if (name == li.node || symbolOf(name) == li.node) {
            target = n;
            break;
          }
        }
      }
    } else if (_agentLive?.call(li.agent) ?? false) {
      // Live in another scene host: not this binding's to place.
      _once('$agent: attach target ${li.agent} not in this scene');
      return false;
    } else {
      _once('$agent: attach target ${li.agent} not found (detached)');
      target = root;
    }
    if (!identical(a.node.parent, target)) {
      a.node.parent?.remove(a.node);
      target.add(a.node);
    }
    final s = _scaleOf(a.node);
    // The world model restarted the anchor at the info's transform.
    final local =
        _localOf?.call(agent) ??
        JointValue(
          Quaternion(
            li.rotation[0],
            li.rotation[1],
            li.rotation[2],
            li.rotation[3],
          ),
          Vector3(li.translation[0], li.translation[1], li.translation[2]),
        );
    a.node.localTransform = SceneBinding._mirrored(local, s);
    return true;
  }
}
