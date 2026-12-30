// Property records, prop values and voice lines from the slice.
part of 'slice_index.dart';

extension SliceIndexRecords on SliceIndex {
  // alloc-cold: once per slice.
  Map<String, VoiceLine> _allLines() => _lines ??= () {
    final out = <String, VoiceLine>{};
    for (final e in sliceEntries(root, 'json/landb')) {
      final f = e.file;
      if (f == null) continue;
      for (final l in _linesIn(f)) {
        out[l.nameCrc] = l;
      }
    }
    for (final (b, dirs) in SliceOverlays.of(root).borrows) {
      if (b.lines.isEmpty) continue;
      for (final rel in b.files) {
        final f = dirs.map((d) => overlayGameFile(d, rel)).nonNulls.firstOrNull;
        if (f == null) continue;
        for (final l in _linesIn(f)) {
          final had = b.lines.contains(l.id) ? out[l.nameCrc] : null;
          if (had != null) out[l.nameCrc] = had.withText(l.text);
        }
      }
    }
    return out;
  }();

  // alloc-cold: once per language file.
  static List<VoiceLine> _linesIn(GameFile f) {
    final r = (jsonDecode(f.readAsString()) as Map)['root'] as Map;
    return [
      for (final e
          in ((r['mLanguageResources'] as Map)[r'$map'] as List).cast<List>())
        _line(e[1] as Map),
    ];
  }

  static VoiceLine _line(Map v) {
    final crc = (v['mResName'] as Map)[r'$sym'] as String;
    final id = v['mID'] as int;
    final anim = (v['mhAnimation'] as Map?)?['file'] as String? ?? '';
    final wav = (v['mhVoiceData'] as Map?)?['file'] as String? ?? '';
    final local = (v['mResolvedLocalData'] as Map?) ?? const {};
    return VoiceLine(
      id,
      crc,
      anim.isEmpty ? '$id' : SliceIndex._stem(anim),
      local['mPrefix'] as String? ?? '',
      local['mText'] as String? ?? '',
      v['mFlags'] as int? ?? 0,
      voice: wav.isEmpty ? null : SliceIndex._stem(wav),
    );
  }

  // alloc-cold: once per line.
  /// The chore named `say_<id>.chore`, in which somebody says the voice line [id]
  /// of any scene. No file of the game has such a name.
  ChoreData? _choreOfLine(String file) {
    final id = _sayForm.firstMatch(file)?.group(1);
    final line = id == null ? null : lineById(int.parse(id));
    if (line == null) return null;
    final voice = _voiceOf(line);
    final seconds = voice == null ? null : voiceSeconds(voice);
    return ChoreData.ofLine(file, line.nameCrc, seconds ?? 1.5);
  }

  static final _sayForm = RegExp(r'^say_(\d+)\.chore$');

  // alloc-cold: once per chore.
  /// The file of the chore [file], or null. The chore of a line has none, and
  /// [_find] would read the listing of the whole folder for it, which takes 0.3 s.
  GameFile? _choreFile(String file) => _sayForm.hasMatch(file)
      ? sliceGameFile(root, 'json/chore/$file.json')
      : _find('json/chore', '$file.json');

  GameFile? _voiceOf(VoiceLine line) =>
      sliceGameFile(root, 'audio/voice/${line.voice}.mp3') ??
      sliceGameFile(root, 'audio/voice/${line.voice}.ogg');

  // alloc-cold: once per line of a chore that loads with the mod.
  /// The seconds of the recording of the line [nameCrc]. Null for a line with
  /// stage directions alone, such as a laugh, or without a recording.
  double? _spokenSeconds(String nameCrc) {
    final line = this.line(nameCrc);
    if (line == null || line.text.replaceAll(_directions, '').trim().isEmpty) {
      return null;
    }
    final file = _voiceOf(line);
    return file == null ? null : voiceSeconds(file);
  }

  /// The directions to the actor, the markup of the face and that of the font.
  static final _directions = RegExp(r'\[[^\]]*\]|\{[^}]*\}|<[^>]*>');

  /// The typed record (the PropertySet root: version, flags, parents,
  /// typed props) of `.prop` [file], or null when the slice doesn't have it.
  /// A record [prefetchPropRecord] parsed is handed over (once; the same
  /// data a read gives).
  Map<String, Object?>? propRecord(String file) {
    final key = lowerName(file);
    _recordsAsked.add(key);
    if (_records.remove(key) case final r?) return r.cast<String, Object?>();
    return _timed('prop', key, () => _propRecord(file));
  }

  Map<String, Object?>? _propRecord(String file) {
    final f = _find('json/prop', '$file.json');
    if (f == null) return null;
    return (_jsonAt(f)!['root'] as Map).cast<String, Object?>();
  }

  /// [file]'s record parsed on a worker for [propRecord], then its parents'
  /// (perf: a scene's setup reads every agent's props).
  void prefetchPropRecord(
    String file, {
    JobPriority priority = JobPriority.preload,
  }) {
    final key = lowerName(file);
    if (_recordsAsked.contains(key) || _records.containsKey(key)) return;
    final f = _find('json/prop', '$file.json');
    if (f == null) return;
    _prefetchInto('prop $key', f, _loadPropRecord, (r) {
      // Asked meanwhile: the game read it itself.
      if (r == null || _recordsAsked.contains(key)) return;
      _records[key] = r;
      for (final p in (r['parents'] as List? ?? const [])) {
        if (p case {'file': final String parent} when parent.isNotEmpty) {
          prefetchPropRecord(parent, priority: priority);
        }
      }
    }, priority);
  }

  static Map<Object?, Object?>? _loadPropRecord(GameFile f) =>
      (jsonDecode(f.readAsString()) as Map)['root'] as Map?;

  Map<String, Object?>? _prop(String file, Set<String> seen) {
    if (!seen.add(lowerName(file))) return null;
    final f = _find('json/prop', '$file.json');
    if (f == null) return null;
    final set = _jsonAt(f)!['root'] as Map;
    final out = <String, Object?>{};
    for (final p in (set['parents'] as List? ?? const []).cast<Map>()) {
      if (p['file'] case final String parent when parent.isNotEmpty) {
        out.addAll(_prop(parent, seen) ?? const {});
      }
    }
    for (final p in (set['props'] as List? ?? const []).cast<Map>()) {
      out[(p['key'] as Map)[r'$sym'] as String] = p['value'];
    }
    return out;
  }
}
