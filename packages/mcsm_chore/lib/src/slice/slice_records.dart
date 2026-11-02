// Property records, prop values and voice lines from the slice.
part of 'slice_index.dart';

extension SliceIndexRecords on SliceIndex {
  Map<String, VoiceLine> _allLines() {
    return _lines ??= () {
      final out = <String, VoiceLine>{};
      final dir = Directory('$root/json/landb');
      if (!dir.existsSync()) return out;
      for (final f in dir.listSync().whereType<File>()) {
        final r = (jsonDecode(f.readAsStringSync()) as Map)['root'] as Map;
        for (final e
            in ((r['mLanguageResources'] as Map)[r'$map'] as List)
                .cast<List>()) {
          final v = e[1] as Map;
          final crc = (v['mResName'] as Map)[r'$sym'] as String;
          final id = v['mID'] as int;
          final anim = (v['mhAnimation'] as Map?)?['file'] as String? ?? '';
          final wav = (v['mhVoiceData'] as Map?)?['file'] as String? ?? '';
          final local = (v['mResolvedLocalData'] as Map?) ?? const {};
          out[crc] = VoiceLine(
            id,
            crc,
            anim.isEmpty ? '$id' : SliceIndex._stem(anim),
            local['mPrefix'] as String? ?? '',
            local['mText'] as String? ?? '',
            v['mFlags'] as int? ?? 0,
            voice: wav.isEmpty ? null : SliceIndex._stem(wav),
          );
        }
      }
      return out;
    }();
  }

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
    return (_json(f.path.substring(root.length + 1))!['root'] as Map)
        .cast<String, Object?>();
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
    _prefetchInto('prop $key', f.path, _loadPropRecord, (r) {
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

  static Map<Object?, Object?>? _loadPropRecord(String path) =>
      (jsonDecode(File(path).readAsStringSync()) as Map)['root'] as Map?;

  Map<String, Object?>? _prop(String file, Set<String> seen) {
    if (!seen.add(lowerName(file))) return null;
    final f = _find('json/prop', '$file.json');
    if (f == null) return null;
    final set = _json(f.path.substring(root.length + 1))!['root'] as Map;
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
