import 'package:telltale/telltale.dart';

/// Where a slice walk reads game files from.
abstract interface class SliceInput {
  /// The parsed MetaFile root of [name], or null when it isn't available.
  /// May throw [TelltaleFormatError] for an unparseable file, and
  /// [ExeCannotLoadError] for one the exe can't load.
  Object? root(String name);

  /// The file name whose `crc64OfName` is [crc] (the install's file dictionary).
  String? nameOf(int crc);
}

enum AgentKind { character, mesh, light, camera, scene, other }

/// A scene agent with its prop chain resolved (docs/formats/narrative.md "Scene").
class SliceAgent {
  SliceAgent({
    required this.name,
    required this.kind,
    required this.attachAgent,
    required this.attachNode,
    required this.rotation,
    required this.translation,
    required this.startVisible,
    required this.meshes,
    required this.skeleton,
    required this.meshProp,
    required this.props,
    required this.localProps,
    this.scene,
  });
  final String name;

  /// The overlay scene the agent comes from (e.g. `ui_overlay.scene`), or
  /// null for the main scene's agents.
  final String? scene;
  final AgentKind kind;

  /// Attachment target; [attachNode] == crc64OfName(attachAgent) means its root node.
  final String? attachAgent;
  final int attachNode;

  /// Local transform in the Telltale frame (right-handed): x, y, z, w and x, y, z.
  final List<double> rotation, translation;
  final bool startVisible;

  /// `D3D Mesh` + `D3D Mesh List`, with `Mesh <stem> - Visible` (default true).
  final List<(String, bool)> meshes;

  /// `Skeleton File`.
  final String? skeleton;

  /// The `.prop` that defines the agent's meshes (`D3D Mesh List`, else `D3D Mesh`);
  /// names the rig. Null when the scene itself sets them.
  final String? meshProp;

  /// Parent props in lookup order.
  final List<String> props;

  /// The agent's own (scene-level) PropertySet; resolve keys through its prop chain.
  final MetaPropertySet localProps;
}

/// One animation to convert against one skeleton (null: a prop clip for a
/// skeleton-less agent, sidecar only), and why.
class AnimBinding {
  AnimBinding(this.animation, this.skeleton, this.agent, this.via);
  final String animation, agent;
  final String? skeleton;

  /// `chore:<chore>#<resource>@<agent>` or `lipsync:<line id>@<agent>`.
  final String via;
}

/// A reference to something that isn't a file (an FMOD event, a procedural look-at, …).
class SliceReference {
  SliceReference(this.ref, this.kind, this.from);

  /// Hex name CRC; [kind] is the object's class (e.g. `SoundEventData`).
  final String ref, kind, from;
}

/// A reference the walk could not follow. Recorded, never dropped.
class Unresolved {
  Unresolved(this.ref, this.kind, this.from, this.reason);
  final String ref, kind, from, reason;
}

/// A clip the game can play that the slice has no binding for: [animation]
/// on [agent] (whose skeleton is unknown: the agent isn't in the scene), by
/// [via], and why.
class ClipGap {
  ClipGap(this.animation, this.agent, this.via, this.reason);
  final String animation, agent, via, reason;
}

class SliceGraph {
  SliceGraph(
    this.scene,
    this.agents,
    this.files,
    this.animations,
    this.references,
    this.unresolved, {
    this.gaps = const [],
  });
  final String scene;
  final List<SliceAgent> agents;

  /// Extension → file names in the transitive closure.
  final Map<String, Set<String>> files;
  final List<AnimBinding> animations;
  final List<SliceReference> references;
  final List<Unresolved> unresolved;

  /// The plays whose agent the walk could not find, one per (animation,
  /// agent, via): their clips are converted for no skeleton.
  final List<ClipGap> gaps;
}

/// The WalkAnimator's base-layer keys: their chores play with the agent's
/// "Idle Agent Remap" (Runtime.walkAnimatorRemap, the WalkAnimator's remap
/// at this+0xc0).
final _baseLayerKeys = {
  for (final k in const [
    'Walk Animation - Idle',
    'Walk Animation - Idle Face',
    'Walk Animation - Eyes',
    'Walk Animation - Forward',
  ])
    crc64OfName(k),
};

/// Resource classes that name something other than a file.
const _nonFile = {
  'SoundEventData',
  'SoundEventSnapshotData',
  'Procedural_LookAt',
};

/// `mResourceProperties` key: nested-chore agent renames (parent agent → nested agent).
const _remapKey = 0xd3f307f7bc0feea8;

/// Files whose contents can reference other files.
const _parsed = {
  'scene',
  'prop',
  'chore',
  'dlog',
  'landb',
  'd3dmesh',
  'sprite',
  'style',
};

/// Extensions a Lua string names a file by, given or appended (as the
/// slicer's Lua-named roots). Walk boxes too: a dialog script switches a
/// scene's boxes by name (`SceneSetWalkBoxes("adv_farlandsMaze.scene",
/// "adv_farlandsMazeTop.wbox")`, Ep104's maze-top free walk).
const _luaNamedExts = ['.prop', '.chore', '.dlog', '.anm', '.imap', '.wbox'];

/// Every quoted string literal in a dialog's script and visibility texts
/// (`mScriptText`, `mScriptVisCond`), anywhere in its tree.
Iterable<String> dlogScriptLiterals(Object? root) sync* {
  final literal = RegExp(
    '"([^"\\\\]*)"'
    r"|'([^'\\]*)'",
  );
  final texts = <String>[];
  void visit(Object? v) {
    switch (v) {
      case MetaObject o:
        for (final MapEntry(:key, :value) in o.fields.entries) {
          if ((key == 'mScriptText' || key == 'mScriptVisCond') &&
              value is String) {
            texts.add(value);
          } else {
            visit(value);
          }
        }
        o.extra.values.forEach(visit);
      case List l:
        l.forEach(visit);
      case MetaMap m:
        for (final (k, val) in m.entries) {
          visit(k);
          visit(val);
        }
    }
  }

  visit(root);
  for (final t in texts) {
    for (final m in literal.allMatches(t)) {
      yield m[1] ?? m[2]!;
    }
  }
}

/// Every quoted string literal in [root]'s keyframed String values (a
/// chore's `Script - Command` track holds Lua the chore runs at its keys,
/// e.g. Ep103 `cs_suitUpRightGlove_1`'s `AgentSetProperty("Jesse",
/// "skM1_jesse - Texture", PlayerChoice_GetTexture("skM1_jesseEnderman_oneGlove"))`).
Iterable<String> choreScriptLiterals(Object? root) sync* {
  final literal = RegExp(
    '"([^"\\\\]*)"'
    r"|'([^'\\]*)'",
  );
  final texts = <String>[];
  void visit(Object? v) {
    switch (v) {
      case MetaObject o:
        if (o.type == 'KeyframedValue<String>') {
          for (final s in (o['mSamples'] as List? ?? const [])) {
            final text = s is MetaObject ? s['mValue'] : null;
            if (text is String && text.contains('(')) texts.add(text);
          }
        }
        o.fields.values.forEach(visit);
        o.extra.values.forEach(visit);
      case List l:
        l.forEach(visit);
      case MetaMap m:
        for (final (k, val) in m.entries) {
          visit(k);
          visit(val);
        }
    }
  }

  visit(root);
  for (final t in texts) {
    for (final m in literal.allMatches(t)) {
      yield m[1] ?? m[2]!;
    }
  }
}

/// Every `LogicGroup::LogicItem` of a dialog's rules (a `LogicGroup`'s
/// `mItems`, agent name → item) with its property set: the values the rule
/// tests or sets on that agent.
List<(String, MetaPropertySet)> _logicItemProps(MetaObject dlog) {
  final out = <(String, MetaPropertySet)>[];
  void walk(Object? v) {
    switch (v) {
      case MetaObject o:
        if (o.type == 'LogicGroup' && o['mItems'] is MetaMap) {
          for (final (k, item) in (o['mItems'] as MetaMap).entries) {
            if (k is! String || item is! MetaObject) continue;
            if (item['Baseclass_PropertySet'] case final MetaPropertySet ps) {
              out.add((k, ps));
            }
          }
        }
        o.fields.values.forEach(walk);
        o.extra.values.forEach(walk);
      case List l:
        l.forEach(walk);
      case MetaMap m:
        for (final (_, x) in m.entries) {
          walk(x);
        }
    }
  }

  walk(dlog);
  return out;
}

/// The animation and chore handles (name CRCs) of the
/// `KeyframedValue<AnimOrChore>` samples in a control animation.
Set<int> _animOrChoreKeys(Object? animation) {
  final out = <int>{};
  void walk(Object? v) {
    switch (v) {
      case MetaObject o:
        if (o.type == 'KeyframedValue<AnimOrChore>') {
          for (final s in (o['mSamples'] as List? ?? const [])) {
            final value = s is MetaObject ? s['mValue'] : null;
            if (value is! MetaObject) continue;
            for (final h in [value['mhAnim'], value['mhChore']]) {
              final crc = switch (h) {
                MetaHandleBase b => b.crc,
                MetaHandle b => b.crc,
                _ => 0,
              };
              if (crc != 0) out.add(crc);
            }
          }
          return;
        }
        o.fields.values.forEach(walk);
        o.extra.values.forEach(walk);
      case List l:
        l.forEach(walk);
    }
  }

  walk(animation);
  return out;
}

/// The Style component's guide keys (REPORT-style Q1).
final _styleGuideKeys = {
  crc64OfName('Style Guide'),
  for (var i = 2; i <= 5; i++) crc64OfName('Style Guide$i'),
};

/// The style guides [root] names: "Style Guide"…"Style Guide5" values in
/// keyframed String tracks (chores) and property sets (props); each is
/// `<value>.style`.
Set<String> styleGuideNames(Object? root) {
  final out = <String>{};
  void walk(Object? v) {
    switch (v) {
      case MetaObject o:
        if (o.type.startsWith('KeyframedValue<')) {
          final base =
              (o['Baseclass_AnimatedValueInterface<T>']
                  as MetaObject?)?['Baseclass_AnimationValueInterfaceBase'];
          final name = base is MetaObject ? base['mName'] : null;
          if (name is MetaSymbol && _styleGuideKeys.contains(name.crc)) {
            for (final s in (o['mSamples'] as List? ?? const [])) {
              final g = s is MetaObject ? s['mValue'] : null;
              if (g is String && g.isNotEmpty) out.add(g);
            }
          }
        }
        o.fields.values.forEach(walk);
        o.extra.values.forEach(walk);
      case MetaPropertySet p:
        for (final g in p.groups) {
          for (final (k, val) in g.entries) {
            if (_styleGuideKeys.contains(k) &&
                val is String &&
                val.isNotEmpty) {
              out.add(val);
            }
            walk(val);
          }
        }
        walk(p.embedded);
      case List l:
        l.forEach(walk);
      case MetaMap m:
        for (final (a, b) in m.entries) {
          walk(a);
          walk(b);
        }
    }
  }

  walk(root);
  return out;
}

final _textureOverridesKey = crc64OfName('Render Texture Overrides');

/// The textures [root]'s "Render Texture Overrides" values name
/// (`Map<String, String>`: texture → replacement texture file, both by name;
/// the setter 0x6a79d0 loads the replacement by that name and swaps it into
/// each texture instance of the key's name, an empty value hides it).
/// TownFair's clouds take `tile_cloudsTownFairNight.d3dtx` this way.
Set<String> textureOverrideNames(Object? root) {
  final out = <String>{};
  void walk(Object? v) {
    switch (v) {
      case MetaObject o:
        o.fields.values.forEach(walk);
        o.extra.values.forEach(walk);
      case MetaPropertySet p:
        for (final g in p.groups) {
          for (final (k, val) in g.entries) {
            if (k == _textureOverridesKey && val is MetaMap) {
              for (final (_, to) in val.entries) {
                if (to is String && to.isNotEmpty) out.add(to);
              }
            }
            walk(val);
          }
        }
        walk(p.embedded);
      case List l:
        l.forEach(walk);
      case MetaMap m:
        for (final (a, b) in m.entries) {
          walk(a);
          walk(b);
        }
    }
  }

  walk(root);
  return out;
}

/// The textures [root]'s T3Texture chore values swap in by name: every
/// sample of a `KeyframedValue<String>` of value kind 0x16 (mFlags' top
/// byte; the render object's texture slot +0x34, which loads the sample's
/// name and swaps it into the instance, 0x6a8298–0x6a8387). Ep107/108
/// PAMA's faces (`obj_screenBadlandsTown_<mood>.d3dtx`) are named only so.
Set<String> choreTextureNames(Object? root) {
  final out = <String>{};
  void walk(Object? v) {
    switch (v) {
      case MetaObject o:
        if (o.type == 'KeyframedValue<String>') {
          final base =
              (o['Baseclass_AnimatedValueInterface<T>'] as MetaObject?)?[
                      'Baseclass_AnimationValueInterfaceBase']
                  as MetaObject?;
          final flags = base?['mFlags'];
          if (flags is int && (flags >>> 24) & 0xff == 0x16) {
            for (final smp in (o['mSamples'] as List?) ?? const []) {
              if (smp case MetaObject(fields: {'mValue': final String n})
                  when n.isNotEmpty) {
                out.add(n);
              }
            }
          }
        }
        o.fields.values.forEach(walk);
        o.extra.values.forEach(walk);
      case MetaPropertySet p:
        for (final g in p.groups) {
          for (final (_, val) in g.entries) {
            walk(val);
          }
        }
        walk(p.embedded);
      case List l:
        l.forEach(walk);
      case MetaMap m:
        for (final (a, b) in m.entries) {
          walk(a);
          walk(b);
        }
    }
  }

  walk(root);
  return out;
}

String _ext(String n) =>
    n.contains('.') ? n.substring(n.lastIndexOf('.') + 1).toLowerCase() : '';
String _stem(String n) =>
    n.contains('.') ? n.substring(0, n.lastIndexOf('.')) : n;

/// Walks a scene's references (research/2026-10-10/REPORT-slice-2d.md; plan 2d-1).
class SliceWalk {
  SliceWalk(this.input, {this.language = 'english', this.outsideBoot});
  final SliceInput input;
  final String language;

  /// Names files that exist in the install but not in this boot (another
  /// episode's archives), so unresolved references say so instead of "not in
  /// install". [SliceInput.nameOf] still resolves only what the boot loads.
  final String? Function(int crc)? outsideBoot;

  /// [overlayScenes] are scenes the game adds over every scene (UI.lua
  /// `SceneAdd("ui_overlay")`): their files are walked and their agents,
  /// except each scene's own agent, follow the main scene's.
  ///
  /// [addedScenes] are scenes the game's Lua adds (`SceneAdd`: logic, UI):
  /// walked the same way, but every agent is kept, the scene's own agent
  /// included (kind scene), each tagged with its scene.
  ///
  /// [extraRoots] are other files the game's Lua names (the boot's project
  /// props): walked with their closure, adding no agents.
  ///
  /// [sceneSet] (episode mode, plan episode-m0a): the 3D scenes walked like
  /// [sceneName] (which is one of them), every agent tagged with its scene;
  /// chores bind within their scene, from [dialogScenes] (lowercased dialog
  /// → scene, "Dialog to Scene Map"), else the chore's `mChoreSceneFile`
  /// when it names a scene of the set, else the agent's own scene for what
  /// its props name. Empty: one untagged main scene, as before.
  /// A dialog also plays in every 3D scene whose scene agent's
  /// `Scene - Dialog` names it (Ep102's adv_templeHubDusk runs
  /// env_templeHub.dlog) and in the scenes its node chains preload
  /// ([dialogChainScenes], SceneLoader.lua); of those, a chore binds in the
  /// scenes holding the most of its agents (Game.lua plays the scene
  /// dialog in whichever of them is open).
  ///
  /// [luaCallbacks] (prop callbacks): a global Lua function's name → the
  /// chores its defining script names. An agent whose props hold the
  /// name as a String value ("Combat Enemy - Hit Function" = "ZombieHit")
  /// is the agent that script plays those chores on as `default`
  /// (CombatZombieAI.lua: `ChorePlay(kHitReactChore, 70, "default",
  /// agentName)`): each such chore with a `default` agent is walked with
  /// `default` bound to it, instead of once with `default` runtime-only.
  ///
  /// [animCover] (the share of a skeleton's joints an animation moves) lets
  /// agents the Lua picks at run time bind their clips: see "Agents the Lua
  /// picks" below.
  SliceGraph walk(
    String sceneName, {
    List<String> overlayScenes = const [],
    List<String> addedScenes = const [],
    List<String> extraRoots = const [],
    List<String> sceneSet = const [],
    Map<String, String> dialogScenes = const {},
    Map<String, List<String>> dialogChainScenes = const {},
    Map<String, Set<String>> luaCallbacks = const {},
    double Function(String animation, String skeleton)? animCover,
  }) {
    final tagged = sceneSet.isNotEmpty;
    final threeD = [
      if (tagged &&
          !sceneSet.any((s) => s.toLowerCase() == sceneName.toLowerCase()))
        sceneName,
      if (tagged) ...sceneSet else sceneName,
    ];
    final threeDKeys = {for (final s in threeD) s.toLowerCase()};
    final dialogScene = {
      for (final MapEntry(:key, :value) in dialogScenes.entries)
        key.toLowerCase(): value,
    };
    final files = <String, Set<String>>{};
    final canonical = <String, String>{}; // lowercased → name as found
    final referrers = <String, Set<String>>{};
    final roots = <String, Object?>{};
    final unnamed = <int, (String, int)>{}; // crc → (first referrer, type crc)
    final embedded =
        <int>{}; // name CRCs of embedded chores (no file of their own)
    final unresolved = <Unresolved>[];
    final queue = <String>[];

    void add(String name, String? from) {
      final low = name.toLowerCase();
      if (from != null) (referrers[low] ??= {}).add(from);
      if (canonical.containsKey(low)) return;
      canonical[low] = name;
      (files[_ext(name)] ??= {}).add(name);
      queue.add(name);
    }

    for (final o in [
      ...threeD,
      ...overlayScenes,
      ...addedScenes,
      ...extraRoots,
    ]) {
      add(o, null);
    }
    for (final c in {for (final cs in luaCallbacks.values) ...cs}) {
      if (input.nameOf(crc64OfName(c)) case final String n) add(n, null);
    }
    for (var i = 0; i < queue.length; i++) {
      final name = queue[i];
      final ext = _ext(name);
      if (!_parsed.contains(ext)) continue;
      Object? r;
      try {
        r = input.root(name);
      } on ExeCannotLoadError catch (e) {
        // The game's load fails: the resource is missing to it, and the
        // slice doesn't carry it.
        files[ext]?.remove(name);
        unresolved.add(
          Unresolved(name, ext, name, 'exe cannot load: ${e.message}'),
        );
        continue;
      } on TelltaleFormatError catch (e) {
        unresolved.add(
          Unresolved(name, ext, name, 'parse error: ${e.message}'),
        );
        continue;
      }
      if (r == null) continue;
      roots[name.toLowerCase()] = r;
      if (ext == 'chore' && r is MetaObject) _embeddedCrcs(r, embedded);
      // The Style component plays idles from the guides these name.
      for (final g in styleGuideNames(r)) {
        final n = input.nameOf(crc64OfName('$g.style'));
        if (n != null) add(n, name);
      }
      // Replacement textures named by string (Render Texture Overrides).
      for (final t in textureOverrideNames(r)) {
        final n =
            input.nameOf(crc64OfName(t)) ??
            input.nameOf(crc64OfName('${_stem(t)}.d3dtx'));
        if (n != null) add(n, name);
      }
      // Textures a chore's T3Texture values swap in by name (kind 0x16).
      if (ext == 'chore') {
        for (final t in choreTextureNames(r)) {
          final n =
              input.nameOf(crc64OfName(t)) ??
              input.nameOf(crc64OfName('${_stem(t)}.d3dtx'));
          if (n != null) add(n, name);
        }
      }
      for (final MapEntry(key: crc, value: type) in handleRefs(r).entries) {
        final n = input.nameOf(crc);
        if (n == null) {
          unnamed.putIfAbsent(crc, () => (name, type));
        } else {
          add(n, name);
        }
      }
      if (ext == 'landb' && r is MetaObject) {
        // Text2 inline images (`<texture.d3dtx:dy>`, markup 0x9f9ad0) in
        // the lines' text: the button glyphs of the UI prompts.
        for (final t in landbTextImages(r)) {
          final n = input.nameOf(crc64OfName(t));
          if (n != null) add(n, name);
        }
      }
      if (ext == 'chore') {
        // Files its Lua key values name by string, as the dialogs' (below);
        // a texture also as PlayerChoice_GetTexture builds it (PlayerChoice
        // .lua: the name, or with "A"/"B" for the other Jesse choices).
        for (final lit in choreScriptLiterals(r)) {
          for (final cand in [
            if ([..._luaNamedExts, '.d3dtx'].any(lit.toLowerCase().endsWith))
              lit,
            if (!lit.contains('.')) ...[
              for (final e in _luaNamedExts) '$lit$e',
              for (final s in const ['', 'A', 'B']) '$lit$s.d3dtx',
            ],
          ]) {
            final n = input.nameOf(crc64OfName(cand));
            if (n != null) add(n, name);
          }
        }
      }
      if (ext == 'dlog') {
        // Files its script and visibility texts name by string (ChorePlay
        // "x" → x.chore; sp4g gap 5): the Lua resolves them by name.
        for (final lit in dlogScriptLiterals(r)) {
          for (final cand in [
            if (_luaNamedExts.any(lit.toLowerCase().endsWith)) lit,
            if (!lit.contains('.'))
              for (final e in _luaNamedExts) '$lit$e',
          ]) {
            final n = input.nameOf(crc64OfName(cand));
            if (n != null) add(n, name);
          }
        }
        // The dialog holds no landb handle; the language DB follows the naming convention.
        final landb = input.nameOf(
          crc64OfName('${_stem(name).toLowerCase()}_$language.landb'),
        );
        if (landb != null) add(landb, name);
      }
    }

    // Voice lines: chore LanguageRes handles are crc64("<id>.lang"), not files.
    final lines = <int, (int, MetaObject)>{};
    for (final l in files['landb'] ?? const <String>{}) {
      final r = roots[l.toLowerCase()];
      final map = r is MetaObject ? r['mLanguageResources'] : null;
      if (map is! MetaMap) continue;
      for (final (id, res) in map.entries) {
        if (id is int && res is MetaObject) {
          lines[crc64OfName('$id.lang')] = (id, res);
        }
      }
    }
    final kinds = {for (final k in _nonFile) crc64OfName(k): k};
    final references = <SliceReference>[];
    for (final MapEntry(key: crc, value: (from, type)) in unnamed.entries) {
      if (lines.containsKey(crc) || embedded.contains(crc)) continue;
      final kind = kinds[type];
      if (kind != null) {
        references.add(SliceReference(hex64(crc), kind, from));
      } else if (type == crc64OfName('LanguageRes')) {
        unresolved.add(
          Unresolved(
            hex64(crc),
            'voiceLine',
            from,
            'line not in the language DB',
          ),
        );
      } else if (outsideBoot?.call(crc) case final String name) {
        unresolved.add(
          Unresolved(name, 'handle', from, 'named, but not in this boot'),
        );
      } else {
        unresolved.add(
          Unresolved(hex64(crc), 'handle', from, 'name not in install'),
        );
      }
    }

    MetaPropertySet? loadProp(int crc) {
      final n = input.nameOf(crc);
      if (n == null) return null;
      final r = roots[n.toLowerCase()] ?? _tryRoot(n);
      return r is MetaPropertySet ? r : null;
    }

    final chain = PropChain(loadProp);
    // The 3D scenes' agents with their scene data (the prop bindings below).
    final placed = <(MetaObject, SliceAgent)>[
      for (final sc in threeD)
        if (roots[sc.toLowerCase()] case final MetaObject scene)
          for (final a
              in (scene.extra['agents'] as List? ?? const [])
                  .cast<MetaObject>())
            (a, _agent(a, chain, sc, unresolved, overlay: tagged ? sc : null)),
    ];
    final agents = [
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
    final gaps = <ClipGap>[];

    final byName = {for (final a in agents) a.name.toLowerCase(): a};
    final byScene = <String, Map<String, SliceAgent>>{};
    for (final a in agents) {
      (byScene[(a.scene ?? sceneName).toLowerCase()] ??= {})[a.name
              .toLowerCase()] =
          a;
    }
    // Scenes open together with a scene: a dialog's node-chain scenes
    // with the dialog's own ("Dialog to Scene Map") scene.
    final liveWith = <String, List<String>>{};
    for (final MapEntry(:key, :value) in dialogChainScenes.entries) {
      final host = dialogScene[key.toLowerCase()];
      if (host == null) continue;
      for (final sc in value) {
        if (sc.toLowerCase() != host.toLowerCase()) {
          (liveWith[sc.toLowerCase()] ??= []).add(host);
        }
      }
    }
    final bindings = <AnimBinding>[];
    final attempted = <String>{}; // every animation something tried to play
    // A skeleton-less agent (a prop) gets a sidecar-only prop clip. In
    // episode mode the via names the agent's scene (`…@<agent>@<scene>`).
    void bindTo(String anm, SliceAgent a, String via) => bindings.add(
      AnimBinding(
        anm,
        a.skeleton,
        a.name,
        tagged && a.scene != null ? '$via@${a.scene}' : via,
      ),
    );
    void bind(String anm, String agentName, String via, String? scene) {
      attempted.add(anm.toLowerCase());
      final low = agentName.toLowerCase();
      if (!tagged) {
        final a = byName[low];
        if (a == null) {
          unresolved.add(
            Unresolved(agentName, 'agent', via, 'not in scene (runtime-only)'),
          );
          gaps.add(ClipGap(anm, agentName, via, 'not in scene (runtime-only)'));
        } else {
          bindTo(anm, a, via);
        }
        return;
      }
      if (scene != null) {
        if (byScene[scene.toLowerCase()]?[low] case final a?) {
          return bindTo(anm, a, via);
        }
        // A node chain's scene is added over its dialog's scene, which
        // stays open (SceneLoader.lua): the recap's Narrator.
        for (final host in liveWith[scene.toLowerCase()] ?? const <String>[]) {
          if (byScene[host.toLowerCase()]?[low] case final a?) {
            return bindTo(anm, a, via);
          }
        }
      }
      // The UI, logic and overlay scenes are live beside every 3D scene.
      final global = [
        for (final MapEntry(:key, :value) in byScene.entries)
          if (!threeDKeys.contains(key)) ?value[low],
      ];
      if (global.isNotEmpty) return bindTo(anm, global.last, via);
      if (scene != null) {
        unresolved.add(
          Unresolved(agentName, 'agent', via, 'not in scene $scene'),
        );
        gaps.add(ClipGap(anm, agentName, via, 'not in scene $scene'));
        return;
      }
      final candidates = [
        for (final sc in threeD) ?byScene[sc.toLowerCase()]?[low],
      ];
      if (candidates.isEmpty) {
        unresolved.add(
          Unresolved(agentName, 'agent', via, 'not in scene (runtime-only)'),
        );
        gaps.add(ClipGap(anm, agentName, via, 'not in scene (runtime-only)'));
        return;
      }
      // The chore's scene is unknown: it may play in any of them.
      for (final a in candidates) {
        bindTo(anm, a, via);
      }
      if (candidates.map((a) => a.skeleton).toSet().length > 1) {
        unresolved.add(
          Unresolved(
            agentName,
            'agent',
            via,
            'scene unknown: $agentName in '
                '${candidates.map((a) => a.scene).join(', ')}',
          ),
        );
      }
    }

    String? fileOf(Object? h) {
      final crc = _crc(h);
      return crc == 0 ? null : input.nameOf(crc);
    }

    // A voice line's lipsync clip and recording: the LanguageRes's own handles first
    // (lines can reuse another line's recording), else the <id>.anm/.wav convention.
    void voice(int crc, String agentName, String from, String? scene) {
      final (id, res) = lines[crc]!;
      final anm =
          fileOf(res['mhAnimation']) ?? input.nameOf(crc64OfName('$id.anm'));
      final wav =
          fileOf(res['mhVoiceData']) ?? input.nameOf(crc64OfName('$id.wav'));
      if (wav != null) add(wav, from);
      if (anm != null) {
        add(anm, from);
        bind(anm, agentName, 'lipsync:$id@$agentName', scene);
      } else if (((res['mFlags'] as int?) ?? 0) & 32 == 0) {
        // Flag 32: the line has no lipsync animation.
        unresolved.add(
          Unresolved(
            '$id',
            'voiceLine',
            'lipsync:$id@$agentName',
            'no lipsync animation',
          ),
        );
      }
    }

    // Style guides (REPORT-style): an agent a chore or its props set a
    // "Style Guide" on plays the guide's idle chores and animations, the
    // chores with default/Default/DEFAULT → the agent (style.dart _apply,
    // 0x61a2d0). Chores a guide bound to an agent (lowercased).
    final styleBound = <String>{};
    final styled = <String>{};
    late final void Function(String guide, String agent, String? scene) style;

    final visited = <String>{};
    void process(
      MetaObject chore,
      String choreName,
      Map<String, String> remap,
      Map<int, (MetaObject, MetaObject)> scope,
      String? scene, {
      ({String parent, String agent})? nestedFrom,
    }) {
      final sig =
          '${choreName.toLowerCase()}|${(remap.entries.map((e) => '${e.key}=${e.value}').toList()..sort()).join(',')}|${scene?.toLowerCase()}'
          '|${nestedFrom?.parent.toLowerCase()}=${nestedFrom?.agent.toLowerCase()}';
      if (!visited.add(sig)) return;
      final resources = (chore.extra['resources'] as List? ?? const [])
          .cast<MetaObject>();
      final agents = (chore.extra['agents'] as List? ?? const [])
          .cast<MetaObject>();
      // A nested chore played by a parent chore agent instantiates exactly
      // one of its agents (narrative.md "Nested chores", 0x6ee1b6; mcsm_chore
      // ChoreInst): the parent's name through the resource's `Chore- Agent
      // Name Remap`, else the nested `default`. It drives the parent's agent.
      MetaObject? only;
      if (nestedFrom != null) {
        MetaObject? find(String n) {
          final low = n.toLowerCase();
          for (final a in agents) {
            if ((a['mAgentName'] as String).toLowerCase() == low) return a;
          }
          return null;
        }

        only = find(nestedFrom.parent) ?? find('default');
      }
      // This level's embedded chores by name CRC: siblings play each other by it.
      final local = <int, (MetaObject, MetaObject)>{};
      for (final res in resources) {
        final e = res.extra['embedded'];
        final crc = _crc(res['mhObject']);
        if (res['mbEmbedded'] == true &&
            e is MetaObject &&
            e.type == 'Chore' &&
            crc != 0) {
          local[crc] = (res, e);
        }
      }
      final inScope = {...scope, ...local};
      final walked = <int>{};
      String embeddedName(int crc) => '$choreName#${hex64(crc)}';

      for (final ca in agents) {
        if (nestedFrom != null && !identical(ca, only)) continue;
        final raw = ca['mAgentName'] as String;
        final agentName = nestedFrom?.agent ?? remap[raw] ?? raw;
        // This agent's nested chores: their agent named by this level's
        // name through the resource's remap.
        ({String parent, String agent}) from(MetaObject res) =>
            (parent: _nestedName(res, raw, chain), agent: agentName);
        for (final idx in (ca['mResources'] as List? ?? const []).cast<int>()) {
          if (idx < 0 || idx >= resources.length) continue;
          final res = resources[idx];
          final via = 'chore:$choreName#$idx@$agentName';
          final child = _childRemap(res, remap, chain);
          for (final guide in styleGuideNames(res['mControlAnimation'])) {
            style(guide, agentName, scene);
          }
          // AnimOrChore values the resource keys on this agent (cs_competition_21
          // sets Petra's "Walk Animation - Forward" to her pickaxe walk chore):
          // the WalkAnimator and the base layers play them on it, a chore
          // addressing it as `default` (0x6ddbb0's remap).
          for (final h in _animOrChoreKeys(res['mControlAnimation'])) {
            final n = input.nameOf(h);
            if (n == null) continue;
            switch (_ext(n)) {
              case 'anm':
                bind(n, agentName, 'key:$choreName#$idx@$agentName', scene);
              case 'chore':
                final c = roots[n.toLowerCase()];
                if (c is MetaObject) {
                  process(c, n, {'default': agentName}, const {}, scene);
                }
            }
          }
          final crc = _crc(res['mhObject']);
          // A Procedural_LookAt plays its X/Y Axis Chore (resource
          // properties, AnimOrChore) on this agent: an axis chore addresses
          // it as `default` (REPORT-lookat §2.1–2.2).
          if (res['mhObject'] case MetaHandleBase(
            :final typeCrc,
          ) when typeCrc == _lookAtType) {
            final props = res['mResourceProperties'];
            if (props is MetaPropertySet) {
              for (final key in const ['X Axis Chore', 'Y Axis Chore']) {
                final v = chain.lookup(props, key)?.value;
                if (v is! MetaObject) continue;
                for (final h in [v['mhAnim'], v['mhChore']]) {
                  final n = input.nameOf(_crc(h));
                  if (n == null) continue;
                  switch (_ext(n)) {
                    case 'anm':
                      bind(
                        n,
                        agentName,
                        'lookat:$choreName#$idx@$agentName',
                        scene,
                      );
                    case 'chore':
                      final c = roots[n.toLowerCase()];
                      if (c is MetaObject) {
                        process(c, n, {'default': agentName}, const {}, scene);
                      }
                  }
                }
              }
            }
            continue;
          }
          final own = local[crc];
          if (own != null && identical(own.$1, res)) {
            process(
              own.$2,
              embeddedName(crc),
              child,
              inScope,
              scene,
              nestedFrom: from(res),
            );
            walked.add(crc);
            continue;
          }
          if (crc == 0) continue;
          if (lines.containsKey(crc)) {
            voice(crc, agentName, choreName, scene);
            continue;
          }
          final n = input.nameOf(crc);
          if (n == null) {
            final sibling = inScope[crc];
            if (sibling != null) {
              process(
                sibling.$2,
                embeddedName(crc),
                child,
                inScope,
                scene,
                nestedFrom: from(res),
              );
              walked.add(crc);
            }
            continue; // otherwise listed as an unnamed handle
          }
          switch (_ext(n)) {
            case 'anm':
              bind(n, agentName, via, scene);
            case 'chore':
              final c = roots[n.toLowerCase()];
              if (c is MetaObject) {
                process(c, n, child, const {}, scene, nestedFrom: from(res));
              }
          }
        }
      }
      // Embedded chores no agent holds and no sibling plays still run (most do).
      final played = {
        for (final (_, e) in local.values)
          for (final r
              in (e.extra['resources'] as List? ?? const []).cast<MetaObject>())
            _crc(r['mhObject']),
      };
      for (final MapEntry(key: crc, value: (res, e)) in local.entries) {
        if (walked.contains(crc) || played.contains(crc)) continue;
        process(
          e,
          embeddedName(crc),
          _childRemap(res, remap, chain),
          inScope,
          scene,
        );
      }
    }

    // Whether [agentName] is an agent where a chore of [scene] plays (as
    // [bind] finds it): only a live agent has a Style component.
    bool live(String agentName, String? scene) {
      final low = agentName.toLowerCase();
      if (!tagged) return byName.containsKey(low);
      if (scene != null) {
        return byScene[scene.toLowerCase()]?.containsKey(low) == true ||
            byScene.entries.any(
              (e) => !threeDKeys.contains(e.key) && e.value.containsKey(low),
            );
      }
      return byScene.values.any((m) => m.containsKey(low));
    }

    style = (guide, agentName, scene) {
      if (!live(agentName, scene)) return;
      final key =
          '${guide.toLowerCase()}|${agentName.toLowerCase()}|'
          '${scene?.toLowerCase()}';
      if (!styled.add(key)) return;
      final n = input.nameOf(crc64OfName('$guide.style'));
      final r = n == null ? null : roots[n.toLowerCase()];
      if (r == null) return;
      for (final crc in handleRefs(r).keys) {
        final f = input.nameOf(crc);
        if (f == null) continue;
        switch (_ext(f)) {
          case 'anm':
            bind(f, agentName, 'style:$guide@$agentName', scene);
          case 'chore':
            final c = roots[f.toLowerCase()];
            if (c is! MetaObject) continue;
            styleBound.add(f.toLowerCase());
            process(
              c,
              f,
              {
                'default': agentName,
                'Default': agentName,
                'DEFAULT': agentName,
              },
              const {},
              scene,
            );
        }
      }
    };

    // Every 3D scene a dialog plays in: the "Dialog to Scene Map" scene,
    // the scenes whose scene agent's "Scene - Dialog" names it (Game.lua
    // mDialogScene), and the scenes its node chains preload.
    final dialogSceneSets = <String, List<String>>{};
    void addDialogScene(String dialog, String scene) {
      final l = dialogSceneSets[dialog.toLowerCase()] ??= [];
      if (!l.any((x) => x.toLowerCase() == scene.toLowerCase())) l.add(scene);
    }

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
              in (chore.extra['agents'] as List? ?? const [])
                  .cast<MetaObject>())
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

    // Prop callbacks ([luaCallbacks]): (chore, agent) pairs, each chore
    // walked with `default` bound to the agent below, not as a root.
    final callbackPlays = <(String, MetaObject, SliceAgent)>[];
    if (luaCallbacks.isNotEmpty) {
      for (final agent in agents) {
        final local = agent.localProps;
        final named = <String>{};
        for (final set in [
          local,
          for (final p in chain.parentsInOrder(local)) ?loadProp(p),
        ]) {
          for (final g in set.groups) {
            for (final (_, v) in g.entries) {
              if (v is String) named.addAll(luaCallbacks[v] ?? const {});
            }
          }
        }
        for (final c in named.toList()..sort()) {
          final n = input.nameOf(crc64OfName(c));
          final r = n == null ? null : roots[n.toLowerCase()];
          if (r is MetaObject && _hasAgent(r, 'default')) {
            callbackPlays.add((n!, r, agent));
          }
        }
      }
    }
    final callbackBound = {
      for (final (c, _, _) in callbackPlays) c.toLowerCase(),
    };

    // Bulk idles (ChoreUtilities.lua AgentSetBulkIdles and its scene-local
    // copies, e.g. SkylandTownDestroyed_SetBulkIdles): the Lua sets each
    // listed agent's "Walk Animation - Idle" to `<base>_<Skeleton Face>
    // .chore`, a base-layer chore whose one agent is `default`. The base
    // and the agent list are built at run time, so: a `default`-only chore
    // of a scene (its mChoreSceneFile, or named after it) ending in
    // `_<face>.chore` plays as a base layer on every agent of that scene
    // whose "Skeleton Face" is <face> (Ep105's crowd in
    // adv_skylandTownDestroyed: genericStandAction_jesse/ivor/petra).
    final bulkPlays = <(String, MetaObject, SliceAgent)>[];
    {
      final byFace = <(String, String), List<SliceAgent>>{};
      for (final agent in agents) {
        // A single-scene slice tags no agent: the walked scene.
        final sc = agent.scene ?? sceneName;
        final face = chain.lookup(agent.localProps, 'Skeleton Face')?.value;
        if (face is! String || face.isEmpty) continue;
        byFace
            .putIfAbsent((sc.toLowerCase(), face.toLowerCase()), () => [])
            .add(agent);
      }
      if (byFace.isNotEmpty) {
        for (final c in (files['chore'] ?? const <String>{}).toList()..sort()) {
          final r = roots[c.toLowerCase()];
          if (r is! MetaObject) continue;
          final names = [
            for (final a
                in (r.extra['agents'] as List? ?? const []).cast<MetaObject>())
              (a['mAgentName'] as String).toLowerCase(),
          ];
          if (names.length != 1 || names.single != 'default') continue;
          final stem = _stem(c).toLowerCase();
          final own = (r['mChoreSceneFile'] as String? ?? '').toLowerCase();
          for (final MapEntry(key: (sc, face), value: list) in byFace.entries) {
            if (!stem.endsWith('_$face')) continue;
            if (own != sc && !stem.startsWith('${_stem(sc)}_')) continue;
            for (final agent in list) {
              bulkPlays.add((c, r, agent));
            }
          }
        }
      }
    }
    final bulkBound = {for (final (c, _, _) in bulkPlays) c.toLowerCase()};

    // Chore roots: referenced by a file that isn't a chore, prop or scene (the
    // dialog), or named by the game's Lua (an extra root: Notification.lua's
    // ui_notification_backgroundWidth.chore, whose clip animates a UI agent).
    final luaNamed = {for (final r in extraRoots) r.toLowerCase()};
    final chores = (files['chore'] ?? const <String>{}).toList()..sort();
    // Chores only style guides name: played on the styled agents found
    // below, else (no agent sets the guide) walked as roots at the end.
    final styleOnly = <String>[];
    for (final c in chores) {
      final from = referrers[c.toLowerCase()] ?? const <String>{};
      final rootFrom = from.where(
        (r) => !const {'chore', 'prop', 'scene'}.contains(_ext(r)),
      );
      if (!luaNamed.contains(c.toLowerCase())) {
        if (rootFrom.isEmpty) continue;
        if (rootFrom.every((r) => _ext(r) == 'style')) {
          styleOnly.add(c);
          continue;
        }
      }
      // A prop callback's chore plays on the agents that name it (below).
      if (callbackBound.contains(c.toLowerCase())) continue;
      // A bulk idle plays on the agents of its face (below).
      if (bulkBound.contains(c.toLowerCase())) continue;
      final r = roots[c.toLowerCase()];
      if (r is! MetaObject) continue;
      for (final sc in tagged ? choreScenes(r, from) : const [null]) {
        process(r, c, const {}, const {}, sc);
      }
    }
    for (final (n, r, agent) in callbackPlays) {
      process(r, n, {'default': agent.name}, const {}, agent.scene);
    }
    for (final (n, r, agent) in bulkPlays) {
      final local = agent.localProps;
      process(
        r,
        n,
        {
          if (chain.lookup(local, 'Idle Agent Remap')?.value
              case final MetaMap m)
            for (final (k, v) in m.entries)
              if (k is String && v is String) k: v,
          'default': agent.name,
        },
        const {},
        agent.scene,
      );
    }

    // Animations and chores an agent's props name play on that agent; such chores
    // address it as "default" (inferred from the data; research REPORT-slice-2d),
    // a base layer's with the agent's "Idle Agent Remap" too. Every scene's
    // agents: the UI scenes' play their base layers as well (0x6e0bd0).
    for (final agent in agents) {
      final agentName = agent.name;
      final local = agent.localProps;
      final idleRemap = <String, String>{
        if (chain.lookup(local, 'Idle Agent Remap')?.value case final MetaMap m)
          for (final (k, v) in m.entries)
            if (k is String && v is String) k: v,
        'default': agentName,
      };
      final sets = <(String, MetaPropertySet)>[
        ('scene', local),
        for (final p in chain.parentsInOrder(local))
          if (loadProp(p) case final MetaPropertySet ps)
            (input.nameOf(p) ?? hex64(p), ps),
      ];
      for (final (propName, ps) in sets) {
        for (final guide in styleGuideNames(ps)) {
          style(guide, agentName, agent.scene);
        }
        for (final g in ps.groups) {
          for (final (key, v) in g.entries) {
            for (final crc in handleRefs(v).keys) {
              final n = input.nameOf(crc);
              if (n == null) continue;
              switch (_ext(n)) {
                case 'anm':
                  bind(n, agentName, 'prop:$propName@$agentName', agent.scene);
                case 'chore':
                  final c = roots[n.toLowerCase()];
                  if (c is MetaObject) {
                    process(
                      c,
                      n,
                      _baseLayerKeys.contains(key)
                          ? idleRemap
                          : {'default': agentName},
                      const {},
                      agent.scene,
                    );
                  }
              }
            }
          }
        }
      }
    }

    for (final c in styleOnly) {
      if (styleBound.contains(c.toLowerCase())) continue;
      final r = roots[c.toLowerCase()];
      if (r is! MetaObject) continue;
      final from = referrers[c.toLowerCase()] ?? const <String>{};
      for (final sc in tagged ? choreScenes(r, from) : const [null]) {
        process(r, c, const {}, const {}, sc);
      }
    }

    // AnimOrChore values a dialog's logic items set on an agent (the
    // temple hub interior's rule sets Jesse's "Walk Animation - Forward" to
    // skM1_move_minecraftGMWalkSlow.anm): the WalkAnimator and the base
    // layers play them on that agent, in the dialog's scene.
    for (final d in (files['dlog'] ?? const <String>{}).toList()..sort()) {
      final r = roots[d.toLowerCase()];
      if (r is! MetaObject) continue;
      final scene = dialogScene[d.toLowerCase()];
      for (final (agentName, ps) in _logicItemProps(r)) {
        for (final crc in handleRefs(ps).keys) {
          final n = input.nameOf(crc);
          if (n == null) continue;
          switch (_ext(n)) {
            case 'anm':
              bind(n, agentName, 'dlog:$d@$agentName', scene);
            case 'chore':
              final c = roots[n.toLowerCase()];
              if (c is MetaObject && _hasAgent(c, 'default')) {
                process(c, n, {'default': agentName}, const {}, scene);
              }
          }
        }
      }
    }

    // Agents the Lua picks: a chore the Lua plays onto an agent it names at
    // run time (`ChorePlay(chore, p, "default", agent)`: the arrows
    // QuickTimeEvent_UI creates from ui_action_arrowCurved.prop, the stat
    // bars Menu_Stats fills) has a `default` agent no scene holds, and
    // PlayAnimation plays an animation the Lua names on such an agent
    // (ui_action_arrowCurved.anm). The exe matches an animation's values
    // to the agent's joints by name at play time. Each such animation binds
    // to the skeleton it was made for: of the Lua's props' and the slice's
    // agents' skeletons that it moves a joint of, the one whose name shares
    // the longest start with the animation's (ui_cubeStat_barPercentage →
    // ui_cubeStat_bar; Telltale names an animation after its rig), then the
    // one whose joints it covers best (a shared root joint alone would pick
    // any 1-joint prop: Ep101's obj_beamBeaconTownFair). The gap stays
    // listed for `default`; the clip is there for the skeleton.
    if (animCover != null) {
      final skeletons = <String>{
        for (final r in extraRoots)
          if (_ext(r) == 'prop')
            if (loadProp(crc64OfName(r)) case final MetaPropertySet ps)
              ?fileOf(chain.lookup(ps, 'Skeleton File')?.value),
        for (final a in agents) ?a.skeleton,
        for (final b in bindings) ?b.skeleton,
      };
      // An animation a chore already binds to a skeleton is played there;
      // only one with no skeleton binding at all waits for an agent the Lua
      // picks.
      final boundToSkeleton = {
        for (final b in bindings)
          if (b.skeleton != null) b.animation.toLowerCase(),
      };
      final wanted = <String>{
        for (final x in gaps)
          if (x.reason.contains('runtime-only') &&
              x.agent.toLowerCase() == 'default')
            x.animation,
        for (final r in extraRoots)
          if (_ext(r) == 'anm') r,
      }..removeWhere((a) => boundToSkeleton.contains(a.toLowerCase()));
      final have = {
        for (final b in bindings)
          if (b.skeleton != null)
            '${b.animation.toLowerCase()}|${b.skeleton!.toLowerCase()}',
      };
      int shared(String a, String b) {
        final x = _stem(a).toLowerCase(), y = _stem(b).toLowerCase();
        var n = 0;
        while (n < x.length && n < y.length && x[n] == y[n]) {
          n++;
        }
        return n;
      }

      final sorted = skeletons.toList()..sort();
      for (final anm in wanted.toList()..sort()) {
        var best = (0, 0.0);
        var at = <String>[];
        for (final skl in sorted) {
          final c = animCover(anm, skl);
          if (c <= 0) continue;
          final score = (shared(anm, skl), c);
          final cmp = score.$1 != best.$1
              ? score.$1.compareTo(best.$1)
              : score.$2.compareTo(best.$2);
          if (cmp < 0) continue;
          if (cmp > 0) at = [];
          best = score;
          at.add(skl);
        }
        for (final skl in at) {
          if (have.contains('${anm.toLowerCase()}|${skl.toLowerCase()}')) {
            continue;
          }
          attempted.add(anm.toLowerCase());
          bindings.add(AnimBinding(anm, skl, '', 'lua-agent:$skl'));
        }
      }
    }

    // Nothing dropped silently: an animation nobody plays is listed.
    for (final anm in (files['anm'] ?? const <String>{}).toList()..sort()) {
      if (attempted.contains(anm.toLowerCase())) continue;
      unresolved.add(
        Unresolved(
          anm,
          'animation',
          ((referrers[anm.toLowerCase()] ?? const <String>{}).toList()..sort())
              .join(', '),
          'no player found',
        ),
      );
    }

    // One unresolved entry per (ref, kind, source, reason).
    final seen = <String>{};
    final unique = [
      for (final u in unresolved)
        if (seen.add('${u.ref}|${u.kind}|${u.from}|${u.reason}')) u,
    ];
    final seenGaps = <String>{};
    return SliceGraph(
      sceneName,
      agents,
      files,
      bindings,
      references,
      unique,
      gaps: [
        for (final x in gaps)
          if (seenGaps.add('${x.animation}|${x.agent}|${x.via}')) x,
      ],
    );
  }

  /// Whether [chore] has an agent named [name] (Symbol compare: any case).
  static bool _hasAgent(MetaObject chore, String name) =>
      (chore.extra['agents'] as List? ?? const []).cast<MetaObject>().any(
        (a) => (a['mAgentName'] as String).toLowerCase() == name.toLowerCase(),
      );

  /// CRC64("Procedural_LookAt"): a chore resource's handle type.
  static final _lookAtType = crc64OfName('Procedural_LookAt');

  static int _crc(Object? h) => switch (h) {
    MetaHandleBase b => b.crc,
    MetaHandle b => b.crc,
    _ => 0,
  };

  /// Name CRCs of embedded chores (no file of their own), recursively.
  static void _embeddedCrcs(MetaObject chore, Set<int> out) {
    for (final res
        in (chore.extra['resources'] as List? ?? const []).cast<MetaObject>()) {
      final e = res.extra['embedded'];
      if (res['mbEmbedded'] != true || e is! MetaObject) continue;
      final h = res['mhObject'];
      if (h is MetaHandleBase) out.add(h.crc);
      if (e.type == 'Chore') _embeddedCrcs(e, out);
    }
  }

  Object? _tryRoot(String name) {
    try {
      return input.root(name);
    } on TelltaleFormatError {
      return null;
    }
  }

  /// The nested agent a parent chore agent named [parent] plays: [parent]
  /// through the resource's `Chore- Agent Name Remap` (parent → nested).
  String _nestedName(MetaObject res, String parent, PropChain chain) {
    final props = res['mResourceProperties'];
    final m = props is MetaPropertySet
        ? chain.lookupCrc(props, _remapKey)?.value
        : null;
    if (m is MetaMap) {
      // A String-keyed map: an exact key (as mcsm_chore's lookup).
      for (final (p, nested) in m.entries) {
        if (p == parent && nested is String) return nested;
      }
    }
    return parent;
  }

  /// The nested chore's agent names mapped back to this level's (then through [remap]).
  Map<String, String> _childRemap(
    MetaObject res,
    Map<String, String> remap,
    PropChain chain,
  ) {
    final props = res['mResourceProperties'];
    final m = props is MetaPropertySet
        ? chain.lookupCrc(props, _remapKey)?.value
        : null;
    if (m is! MetaMap || m.entries.isEmpty) return remap;
    return {
      ...remap,
      for (final (parent, nested) in m.entries)
        if (parent is String && nested is String)
          nested: remap[parent] ?? parent,
    };
  }

  SliceAgent _agent(
    MetaObject a,
    PropChain chain,
    String sceneName,
    List<Unresolved> unresolved, {
    String? overlay,
  }) {
    final name = a['mAgentName'] as String;
    final ps = a['mAgentSceneProps'] as MetaPropertySet;
    String? fileOf(Object? v) {
      final crc = switch (v) {
        MetaHandle h => h.crc,
        MetaHandleBase h => h.crc,
        _ => 0,
      };
      return crc == 0 ? null : input.nameOf(crc);
    }

    double finite(Object? v, String what) {
      if (v is num && v.isFinite) return v.toDouble();
      unresolved.add(
        Unresolved(name, 'transform', sceneName, 'non-finite $what'),
      );
      return 0;
    }

    final loc = chain.lookup(ps, 'Scene: Location Info')?.value;
    final attach = loc is MetaObject
        ? loc['mAttachmentAgent'] as String?
        : null;
    final node = loc is MetaObject ? loc['mAttachmentNode'] : null;
    final tr = loc is MetaObject ? loc['mInitialLocalTransform'] : null;
    final rot = tr is MetaObject
        ? tr['mRot'] as List
        : const [0.0, 0.0, 0.0, 1.0];
    final trans = tr is MetaObject
        ? tr['mTrans'] as List
        : const [0.0, 0.0, 0.0];

    final meshNames = <String>[
      ?fileOf(chain.lookup(ps, 'D3D Mesh')?.value),
      for (final h
          in (chain.lookup(ps, 'D3D Mesh List')?.value as List? ?? const []))
        ?fileOf(h),
    ];
    final meshes = [
      for (final m in meshNames)
        (
          m,
          chain.lookup(ps, 'Mesh ${_stem(m)} - Visible')?.value as bool? ??
              true,
        ),
    ];
    final skeleton = fileOf(chain.lookup(ps, 'Skeleton File')?.value);
    // The rig is named after the prop that sets the meshes: the list, else the single mesh.
    final listDef = chain.lookup(ps, 'D3D Mesh List');
    final oneDef = chain.lookup(ps, 'D3D Mesh');
    final meshDef = (listDef?.value as List? ?? const []).isNotEmpty
        ? listDef
        : fileOf(oneDef?.value) != null
        ? oneDef
        : null;
    final meshProp = meshDef?.definedIn == null
        ? null
        : input.nameOf(meshDef!.definedIn!);
    final props = [
      for (final p in chain.parentsInOrder(ps)) input.nameOf(p) ?? hex64(p),
    ];
    final lower = props.map((p) => p.toLowerCase()).toSet();
    final kind = name.toLowerCase() == sceneName.toLowerCase()
        ? AgentKind.scene
        : skeleton != null && meshes.isNotEmpty
        ? AgentKind.character
        : meshes.isNotEmpty
        ? AgentKind.mesh
        : lower.contains('module_light.prop')
        ? AgentKind.light
        : lower.contains('module_camera.prop')
        ? AgentKind.camera
        : AgentKind.other;
    return SliceAgent(
      name: name,
      kind: kind,
      attachAgent: attach == null || attach.isEmpty ? null : attach,
      attachNode: node is MetaSymbol ? node.crc : 0,
      rotation: [for (final (i, v) in rot.indexed) finite(v, 'rotation $i')],
      translation: [
        for (final (i, v) in trans.indexed) finite(v, 'translation $i'),
      ],
      startVisible:
          chain.lookup(ps, 'Scene: Start Visibility')?.value as bool? ?? true,
      meshes: meshes,
      skeleton: skeleton,
      meshProp: meshProp,
      props: props,
      localProps: ps,
      scene: overlay,
    );
  }
}

/// The textures a language DB's lines name in Text2 image markup
/// (`<name.d3dtx:dy>`; research/2026-10-13/REPORT-text2-render.md §3).
Set<String> landbTextImages(MetaObject landb) {
  final out = <String>{};
  final map = landb['mLanguageResources'];
  if (map is! MetaMap) return out;
  final re = RegExp(r'<\s*([^<>:]+?\.d3dtx)\s*[:>]', caseSensitive: false);
  void scan(Object? o) {
    if (o is String) {
      for (final m in re.allMatches(o)) {
        out.add(m.group(1)!.trim());
      }
    } else if (o is MetaObject) {
      o.fields.values.forEach(scan);
    } else if (o is List) {
      o.forEach(scan);
    }
  }

  for (final (_, res) in map.entries) {
    scan(res);
  }
  return out;
}
