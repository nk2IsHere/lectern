// The slice manifest's entries: agents, voice lines and scenes.
part of 'slice_index.dart';

final _origins = Expando<(SliceAgent, String, bool, List<Object>)>(
  'manifest value origin',
);

/// Where a container in a manifest entry's key values came from (the entry,
/// the key, whether it is a `localKeys` value, else a `keys` one, and its
/// path inside the value), or null: a property set holds such values as
/// they are, so a snapshot names them so (their reader holds the same
/// entry's own objects).
(SliceAgent, String, bool, List<Object>)? manifestValueOrigin(Object value) =>
    _origins[value];

/// A scene agent from the slice manifest.
class SliceAgent {
  SliceAgent(this.name, this.kind, this.skeleton, Map<String, Object?> json)
    : _json = json,
      scene = json['scene'] as String?,
      props = json['props'] as List? ?? const [],
      _scan = null,
      _start = 0,
      _end = 0 {
    _noteOrigins(json);
  }

  /// A manifest entry decoded when [json] is first read (perf: an episode
  /// manifest holds tens of thousands of entries, ~180 MB of maps, lists
  /// and strings per isolate once decoded, most of them for scenes never
  /// loaded; the GC walked all of them).
  SliceAgent._lazy(
    this.name,
    this.kind,
    this.skeleton,
    this.scene,
    this.props,
    this._scan,
    this._start,
    this._end,
  );

  final String name, kind;

  /// [name] lower-cased, made once: the game's lookups by name scan a
  /// scene's entries (AgentCreate per agent of an open: ~1,000 entries
  /// each, lower-cased per look).
  late final String nameLower = name.toLowerCase();

  /// The scene this entry belongs to (`json['scene']`); null for the main
  /// scene of a single-scene slice. Agents are (name, scene) as in the exe
  /// (runtime props keyed `<agent>:<scene>`; see
  /// formats/telltale/engine-api/properties.md, "Property sets").
  final String? scene;

  /// The skeleton's stem (`skM1_olivia`), or null for agents without one.
  final String? skeleton;

  /// `json['props']` (its prop files), or empty: read without decoding the
  /// entry (every agent's is read at the audio bridge's start).
  final List<Object?> props;

  /// The manifest entry (meshes, transform, props, keys).
  Map<String, Object?> get json => _json ??= _noteOrigins(
    internJson(_scan!.decode(_start, _end), _strings)! as Map<String, Object?>,
  );
  Map<String, Object?>? _json;

  /// The keys and strings of the entries that this isolate decoded, one of
  /// each: most repeat in every entry.
  static final _strings = <String, String>{};

  /// Records where [json]'s key values come from ([manifestValueOrigin]),
  /// containers inside them too (by their path from the value).
  Map<String, Object?> _noteOrigins(Map<String, Object?> json) {
    void note(Object? v, String key, bool local, List<Object> path) {
      if (v is Map) {
        _origins[v] = (this, key, local, path);
        v.forEach((k, x) => note(x, key, local, [...path, k as Object]));
      } else if (v is List) {
        _origins[v] = (this, key, local, path);
        for (var i = 0; i < v.length; i++) {
          note(v[i], key, local, [...path, i]);
        }
      }
    }

    if (json['localKeys'] case final Map local) {
      local.forEach((k, v) {
        if (v is Map) note(v['value'], '$k', true, const []);
      });
    }
    if (json['keys'] case final Map keys) {
      keys.forEach((k, v) => note(v, '$k', false, const []));
    }
    return json;
  }

  /// The value [manifestValueOrigin] names: [key]'s value in the entry's
  /// `localKeys` ([local]) or `keys`, then along [path] inside it.
  Object manifestValue(
    String key,
    bool local, [
    List<Object?> path = const [],
  ]) {
    final j = json;
    Object? v = local
        ? ((j['localKeys']! as Map)[key]! as Map)['value']
        : (j['keys']! as Map)[key];
    for (final p in path) {
      v = v is List ? v[p! as int] : (v! as Map)[p];
    }
    if (v == null) throw StateError('no manifest value $name/$key$path');
    return v;
  }

  final JsonScan? _scan;
  final int _start, _end;

  /// The entry's place in [SliceIndex.allAgents] (a replica of the game's
  /// state names entries by it).
  int index = -1;

  /// The agent key of [name], equal for every entry whose name lower-cases
  /// to the same string ([SliceIndex.agentKey]).
  int key = -1;
}

/// A voice line from the slice's language DBs.
class VoiceLine {
  VoiceLine(
    this.id,
    this.nameCrc,
    this.clip,
    this.speaker,
    this.text,
    this.flags, {
    String? voice,
  }) : voice = voice ?? '$id';
  final int id;

  /// The recording's stem (`audio/voice/<voice>.mp3`, `.ogg` on S2: see
  /// `SliceIndex.voiceFile`): the line's own `mhVoiceData` when set (a line
  /// can borrow another's recording, e.g. the narrator's 367346032 plays
  /// 367078220), else `<id>`.
  final String voice;

  /// crc64(`"<id>.lang"`): the chore LanguageRes resource name.
  final String nameCrc;

  /// The lipsync clip's stem: the line's own `mhAnimation` when set (a line can
  /// borrow another's recording), else `<id>`.
  final String clip;
  final String speaker, text;
  final int flags;

  // alloc-cold: a language file's load.
  /// This line with another [text].
  VoiceLine withText(String text) =>
      VoiceLine(id, nameCrc, clip, speaker, text, flags, voice: voice);
}

/// A manifest scene entry.
class SliceScene {
  const SliceScene(this.name, this.kind, this.fscene, this.renderPriority);
  final String name;

  /// `3d`, `ui` or `logic` (null in single-scene slices before M0).
  final String? kind;

  /// `scenes/<stem>.fscene` for a 3D scene.
  final String? fscene;
  final int? renderPriority;
}
