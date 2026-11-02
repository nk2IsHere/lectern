part of 'scene_binding.dart';

// SceneBinding.apply's phases: poses, placements, the agents whose
// properties changed, then their Location Info, visibility and meshes,
// and shared skeletons.
extension _BindingApply on SceneBinding {
  void _applyPoses(
    Map<String, AgentState> states,
    int Function(String agent)? versionOf,
  ) {
    // forEach: no MapEntry per agent per binding (perf4).
    states.forEach((agent, state) {
      final a = _agent(agent);
      if (a == null) {
        // Only this scene's agents are this binding's to find.
        if (_agentNames.contains(lowerName(agent)) &&
            !(_runtimeOnly?.call(agent) ?? false)) {
          _once('no node for agent $agent');
        }
        return;
      }
      final pose = state.pose;
      if (pose is PackedPose && pose.poseKeys != null) {
        _applyPacked(
          agent,
          a,
          pose,
          pose.poseKeys!,
          _settledShareCover(agent, a, versionOf),
        );
        return;
      }
      pose.forEach((joint, v) {
        final n = a.joints[joint];
        if (n == null) {
          _once('$agent: no joint node $joint');
          return;
        }
        // An unchanged value on a node still holding the last write is
        // skipped (perf spec R3 A3).
        final w = _writes[n];
        if (w != null && w.holds(v) && n.localTransform == w.written) return;
        _writeJoint(a, n, a.scales[joint]!, w, v);
      });
    });
  }

  void _applyPlacements(Map<String, AgentState> states) {
    // Every agent's node takes its placement from the world model each
    // frame (one node per agent: chore movers, AgentSetPos, the path mover,
    // NavCams all write it; 0x7daf10 for the Mover), scale kept; unchanged
    // placements are skipped.
    if (_localOf case final localOf?) {
      // The agents a chore moves, made only when an agent has no anchor
      // (perf4: the walks below without a MapEntry per node; the last
      // placement and the node's matrix written in place while the node
      // holds the one this binding gave it).
      Set<String>? moved;
      final anchorOf = _anchorOf;
      _nodes.forEach((name, node) {
        var v = anchorOf?.call(name);
        if (v == null) {
          final m = moved ??= {
            for (final MapEntry(key: agent, value: st) in states.entries)
              if (st.mover != null || st.moverAdditive != null)
                lowerName(agent),
          };
          if (m.contains(name)) v = localOf(name);
        }
        if (v == null) return;
        final last = _placed[name];
        if (last != null &&
            last.translation == v.translation &&
            last.rotation.x == v.rotation.x &&
            last.rotation.y == v.rotation.y &&
            last.rotation.z == v.rotation.z &&
            last.rotation.w == v.rotation.w) {
          return;
        }
        if (last == null) {
          _placed[name] = JointValue(
            Quaternion.copy(v.rotation),
            Vector3.copy(v.translation),
          );
        } else {
          last.rotation.setFrom(v.rotation);
          last.translation.setFrom(v.translation);
        }
        final scale = _scaleOf(node);
        final own = _placeOwn[node];
        if (own != null && identical(node.localTransform, own)) {
          SceneBinding._setMirrored(own, v, scale);
          node.localTransform = own;
        } else {
          node.localTransform = _placeOwn[node] = SceneBinding._mirrored(
            v,
            scale,
          );
        }
      });
    }
  }

  Set<String> _touchedAgents(
    Map<String, AgentState> states,
    List<String> viewAgents,
    Iterable<String> propertyAgents,
    int Function(String agent)? versionOf,
  ) {
    // With versions, only agents whose properties changed are re-read; only
    // this scene's agents have nodes to write (a UI host sees every agent
    // the game holds properties for).
    final touched = <String>{};
    void consider(String agent) {
      final lower = lowerName(agent);
      if (!_nodes.containsKey(lower)) return;
      if (versionOf == null || _changed(agent, lower, versionOf)) {
        touched.add(agent);
      }
    }

    states.keys.forEach(consider);
    // The view agents without a node here are what consider skips anyway.
    _viewAgentsHere(viewAgents).forEach(consider);
    propertyAgents.forEach(consider);
    _added
      ..forEach(consider)
      ..clear();
    return touched;
  }

  void _applyLocations(Set<String> touched, PropertyLookup props) {
    for (final agent in touched) {
      final li = LocationInfo.parse(props(agent, 'Scene: Location Info'));
      if (li == null) continue;
      final key = lowerName(agent);
      final was = _applied.putIfAbsent(
        key,
        () => LocationInfo.parse(
          _sceneValues?.call(agent, 'Scene: Location Info'),
        ),
      );
      if (li == was) continue;
      final a = _agent(agent);
      if (a != null && _reparent(agent, a, li)) _applied[key] = li;
    }
  }

  void _applyVisibility(Set<String> touched, PropertyLookup props) {
    for (final agent in touched) {
      final a = _agent(agent);
      if (a == null) continue;
      if (props(agent, 'Runtime: Visible') case final bool v
          when v != a.visible) {
        a.visible = v;
        for (final n in a.drawables) {
          n.visible = v && (_own[n] ?? true);
        }
      }
      // A chore key may lack its name (the hash); the scene's props have it.
      for (final (node, name, hash) in a.meshKeys) {
        if (props(agent, hash) ?? props(agent, name) case final bool v) {
          _setOwn(a, node, v);
        }
      }
      // "D3D Mesh" set at run time (a prompt icon's key mesh): the mesh node
      // it names shows, the agent's other mesh nodes hide.
      // "D3D Mesh" (the render object's mesh) against the scene's own
      // value: unchanged (or the key removed) → the meshes as loaded; a stem
      // the agent has → that mesh alone (a prompt icon's key mesh, SP4f);
      // empty → none of them (Reticle.lua's cursor mode blanks the
      // face-button icons with AgentSetProperty(agent, "D3D Mesh", "")).
      final cur = SceneBinding._meshStem(props(agent, 'D3D Mesh'));
      if (a.meshByStem.isNotEmpty || (cur != null && cur.isNotEmpty)) {
        final scene = SceneBinding._meshStem(
          _sceneValues?.call(agent, 'D3D Mesh'),
        );
        final want = cur == null || cur == scene ? null : cur;
        // A mesh the agent didn't load (Crafting.lua's items, an
        // AgentCreate agent's prop mesh): the host realizes it (addMesh),
        // then this switches to it.
        if (want != null &&
            want.isNotEmpty &&
            !a.meshByStem.containsKey(want) &&
            _requestedMeshes.add('${lowerName(agent)}|$want')) {
          missingMeshes.add((agent, want));
        }
        if (want != a.shownMesh &&
            (want == null || want.isEmpty || a.meshByStem.containsKey(want))) {
          a.shownMesh = want;
          for (final MapEntry(:key, :value) in a.meshByStem.entries) {
            _setOwn(
              a,
              value,
              want == null ? a.loaded[value] ?? true : key == want,
            );
          }
        }
      }
      // The mouth meshes are not set here: S1's Mouth.lua (run by the game)
      // turns "Speaker - Mouth Shape" into the rig's "Mesh <skeleton>_mouth<X>
      // - Visible" keys, which the mesh keys above apply, so a chore's
      // transient key (adv_magnusCourtyard_locateMagnusWithAmulet hides
      // Jesse's head, face and mouths for the first-person amulet view)
      // wins over the shape while it plays, as in the exe. Until 2026-10-22
      // the binding re-derived the shape's mesh itself after the keys, and
      // the spoken shape's inner mouth box drew in front of that camera.
    }
  }

  void _applyShares(Set<String> touched, PropertyLookup props) {
    if (!_shareScanned) {
      _shareScanned = true;
      for (final lower in _agentNames) {
        if (_nodes[lower] case final n?) _readShare(n.name, props);
      }
    } else {
      for (final agent in touched) {
        _readShare(agent, props);
      }
    }
    _copySharedPoses();
  }
}
