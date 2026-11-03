part of 'slice_walk.dart';

extension _WalkScenes on _Walk {
  void _agents() {
    // The 3D scenes' agents with their scene data (the prop bindings below).
    final placed = <(MetaObject, SliceAgent)>[
      for (final sc in threeD)
        if (roots[sc.toLowerCase()] case final MetaObject scene)
          for (final a
              in (scene.extra['agents'] as List? ?? const [])
                  .cast<MetaObject>())
            (a, _agent(a, chain, sc, unresolved, overlay: tagged ? sc : null)),
    ];
    agents = [
      for (final (_, a) in placed) a,
      for (final o in overlayScenes)
        if (roots[o.toLowerCase()] case final MetaObject os)
          for (final a
              in (os.extra['agents'] as List? ?? const []).cast<MetaObject>())
            if ((a['mAgentName'] as String).toLowerCase() != o.toLowerCase())
              _agent(a, chain, o, unresolved, overlay: o),
      for (final o in addedScenes)
        if (roots[o.toLowerCase()] case final MetaObject os)
          for (final a
              in (os.extra['agents'] as List? ?? const []).cast<MetaObject>())
            _agent(a, chain, o, unresolved, overlay: o),
    ];
    byName = {for (final a in agents) a.name.toLowerCase(): a};
    for (final a in agents) {
      (byScene[(a.scene ?? sceneName).toLowerCase()] ??= {})[a.name
              .toLowerCase()] =
          a;
    }
    // Scenes open together with a scene: a dialog's node-chain scenes
    // with the dialog's own ("Dialog to Scene Map") scene.
    for (final MapEntry(:key, :value) in dialogChainScenes.entries) {
      final host = dialogScene[key.toLowerCase()];
      if (host == null) continue;
      for (final sc in value) {
        if (sc.toLowerCase() != host.toLowerCase()) {
          (liveWith[sc.toLowerCase()] ??= []).add(host);
        }
      }
    }
  }

  void _dialogScenes() {
    // Every 3D scene a dialog plays in: the "Dialog to Scene Map" scene,
    // the scenes whose scene agent's "Scene - Dialog" names it (Game.lua
    // mDialogScene), and the scenes its node chains preload.

    for (final MapEntry(:key, :value) in dialogScene.entries) {
      addDialogScene(key, value);
    }
    if (tagged) {
      final sceneDialogKey = crc64OfName('Scene - Dialog');
      for (final a in agents) {
        if (a.kind != AgentKind.scene || a.scene == null) continue;
        if (!threeDKeys.contains(a.scene!.toLowerCase())) continue;
        final d = fileOf(chain.lookupCrc(a.localProps, sceneDialogKey)?.value);
        if (d != null) addDialogScene(d, a.scene!);
      }
    }
    for (final MapEntry(:key, :value) in dialogChainScenes.entries) {
      for (final sc in value) {
        if (threeDKeys.contains(sc.toLowerCase())) addDialogScene(key, sc);
      }
    }
  }

  void addDialogScene(String dialog, String scene) {
    final l = dialogSceneSets[dialog.toLowerCase()] ??= [];
    if (!l.any((x) => x.toLowerCase() == scene.toLowerCase())) l.add(scene);
  }

  // A root chore's scenes: its dialogs' (above), else its mChoreSceneFile
  // when that is a scene of the set, else unknown (null). Of several
  // dialog scenes, the ones holding the most of the chore's agents.
  List<String?> choreScenes(MetaObject chore, Set<String> from) {
    final byDialog = <String>[];
    for (final r in from.toList()..sort()) {
      for (final sc in dialogSceneSets[r.toLowerCase()] ?? const <String>[]) {
        if (!byDialog.contains(sc)) byDialog.add(sc);
      }
    }
    if (byDialog.length > 1) {
      final names = {
        for (final a
            in (chore.extra['agents'] as List? ?? const []).cast<MetaObject>())
          (a['mAgentName'] as String).toLowerCase(),
      };
      // A chain scene holds its dialog scene's agents too (both open).
      int held(String sc) => names
          .where(
            (n) => [
              sc,
              ...?liveWith[sc.toLowerCase()],
            ].any((x) => byScene[x.toLowerCase()]?.containsKey(n) == true),
          )
          .length;
      final best = byDialog.map(held).reduce((a, b) => a > b ? a : b);
      // None holds any: the dialog's own (first) scene, as before.
      return best == 0
          ? [byDialog.first]
          : [
              for (final sc in byDialog)
                if (held(sc) == best) sc,
            ];
    }
    if (byDialog.isNotEmpty) return byDialog;
    final own = chore['mChoreSceneFile'];
    if (own is String && threeDKeys.contains(own.toLowerCase())) {
      return [threeD.firstWhere((s) => s.toLowerCase() == own.toLowerCase())];
    }
    return const [null];
  }
}
