import 'package:telltale/telltale.dart';

/// Where a slice walk reads game files from.
abstract interface class SliceInput {
  /// The parsed MetaFile root of [name], or null when it isn't available.
  /// May throw [TelltaleFormatError] for an unparseable file.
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
  });
  final String name;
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
}

/// One animation to convert against one skeleton, and why.
class AnimBinding {
  AnimBinding(this.animation, this.skeleton, this.agent, this.via);
  final String animation, skeleton, agent;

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

class SliceGraph {
  SliceGraph(
    this.scene,
    this.agents,
    this.files,
    this.animations,
    this.references,
    this.unresolved,
  );
  final String scene;
  final List<SliceAgent> agents;

  /// Extension → file names in the transitive closure.
  final Map<String, Set<String>> files;
  final List<AnimBinding> animations;
  final List<SliceReference> references;
  final List<Unresolved> unresolved;
}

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
};

String _ext(String n) =>
    n.contains('.') ? n.substring(n.lastIndexOf('.') + 1).toLowerCase() : '';
String _stem(String n) =>
    n.contains('.') ? n.substring(0, n.lastIndexOf('.')) : n;

/// Walks a scene's references (research/2026-10-10/REPORT-slice-2d.md; plan 2d-1).
class SliceWalk {
  SliceWalk(this.input, {this.language = 'english'});
  final SliceInput input;
  final String language;

  SliceGraph walk(String sceneName) {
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

    add(sceneName, null);
    for (var i = 0; i < queue.length; i++) {
      final name = queue[i];
      final ext = _ext(name);
      if (!_parsed.contains(ext)) continue;
      Object? r;
      try {
        r = input.root(name);
      } on TelltaleFormatError catch (e) {
        unresolved.add(
          Unresolved(name, ext, name, 'parse error: ${e.message}'),
        );
        continue;
      }
      if (r == null) continue;
      roots[name.toLowerCase()] = r;
      if (ext == 'chore' && r is MetaObject) _embeddedCrcs(r, embedded);
      for (final MapEntry(key: crc, value: type) in handleRefs(r).entries) {
        final n = input.nameOf(crc);
        if (n == null) {
          unnamed.putIfAbsent(crc, () => (name, type));
        } else {
          add(n, name);
        }
      }
      if (ext == 'dlog') {
        // The dialog holds no landb handle; the language DB follows the naming convention.
        final landb = input.nameOf(
          crc64OfName('${_stem(name).toLowerCase()}_$language.landb'),
        );
        if (landb != null) add(landb, name);
      }
    }

    // Voice lines: chore LanguageRes handles are crc64("<id>.lang"), not files.
    final lines = <int, int>{};
    for (final l in files['landb'] ?? const <String>{}) {
      final r = roots[l.toLowerCase()];
      final map = r is MetaObject ? r['mLanguageResources'] : null;
      if (map is! MetaMap) continue;
      for (final (id, _) in map.entries) {
        if (id is int) lines[crc64OfName('$id.lang')] = id;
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
    final scene = roots[sceneName.toLowerCase()];
    final agents = <SliceAgent>[
      if (scene is MetaObject)
        for (final a
            in (scene.extra['agents'] as List? ?? const []).cast<MetaObject>())
          _agent(a, chain, sceneName, unresolved),
    ];

    // Chores: roots are those referenced by any non-chore file.
    final byName = {for (final a in agents) a.name.toLowerCase(): a};
    final bindings = <AnimBinding>[];
    void bind(String anm, String agentName, String via) {
      final a = byName[agentName.toLowerCase()];
      if (a == null) {
        unresolved.add(
          Unresolved(agentName, 'agent', via, 'not in scene (runtime-only)'),
        );
      } else if (a.skeleton == null) {
        unresolved.add(
          Unresolved(anm, 'animation', via, 'agent ${a.name} has no skeleton'),
        );
      } else {
        bindings.add(AnimBinding(anm, a.skeleton!, a.name, via));
      }
    }

    final visited = <String>{};
    void process(
      MetaObject chore,
      String choreName,
      Map<String, String> remap,
    ) {
      final sig =
          '${choreName.toLowerCase()}|${(remap.entries.map((e) => '${e.key}=${e.value}').toList()..sort()).join(',')}';
      if (!visited.add(sig)) return;
      final resources = (chore.extra['resources'] as List? ?? const [])
          .cast<MetaObject>();
      for (final ca
          in (chore.extra['agents'] as List? ?? const []).cast<MetaObject>()) {
        final raw = ca['mAgentName'] as String;
        final agentName = remap[raw] ?? raw;
        for (final idx in (ca['mResources'] as List? ?? const []).cast<int>()) {
          if (idx < 0 || idx >= resources.length) continue;
          final res = resources[idx];
          final via = 'chore:$choreName#$idx@$agentName';
          final child = _childRemap(res, remap, chain);
          final embedded = res.extra['embedded'];
          if (res['mbEmbedded'] == true &&
              embedded is MetaObject &&
              embedded.type == 'Chore') {
            process(embedded, '$choreName#$idx', child);
            continue;
          }
          final h = res['mhObject'];
          final crc = switch (h) {
            MetaHandleBase b => b.crc,
            MetaHandle b => b.crc,
            _ => 0,
          };
          if (crc == 0) continue;
          final line = lines[crc];
          if (line != null) {
            final anm = input.nameOf(crc64OfName('$line.anm'));
            final wav = input.nameOf(crc64OfName('$line.wav'));
            if (wav != null) add(wav, choreName);
            if (anm != null) {
              add(anm, choreName);
              bind(anm, agentName, 'lipsync:$line@$agentName');
            }
            continue;
          }
          final n = input.nameOf(crc);
          if (n == null) continue; // already listed as an unnamed handle
          switch (_ext(n)) {
            case 'anm':
              bind(n, agentName, via);
            case 'chore':
              final c = roots[n.toLowerCase()];
              if (c is MetaObject) process(c, n, child);
          }
        }
      }
    }

    final chores = (files['chore'] ?? const <String>{}).toList()..sort();
    for (final c in chores) {
      final from = referrers[c.toLowerCase()] ?? const <String>{};
      if (!from.any((r) => _ext(r) != 'chore')) continue;
      final r = roots[c.toLowerCase()];
      if (r is MetaObject) process(r, c, const {});
    }

    // One unresolved entry per (ref, kind, reason).
    final seen = <String>{};
    final unique = [
      for (final u in unresolved)
        if (seen.add('${u.ref}|${u.kind}|${u.reason}')) u,
    ];
    return SliceGraph(sceneName, agents, files, bindings, references, unique);
  }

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
    List<Unresolved> unresolved,
  ) {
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
      if (v is num) return v.toDouble();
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
    );
  }
}
