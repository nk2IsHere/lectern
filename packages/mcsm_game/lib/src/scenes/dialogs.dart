// The slice's dialogs (`flows/<name>.flow.json`), loaded on demand by the
// dlog's Symbol.
import 'dart:convert';

import 'package:mcsm_flow/mcsm_flow.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../lua/objects.dart';

class DialogLibrary {
  DialogLibrary(String slicePath) : _slice = slicePath;

  final String _slice;
  Map<int, GameFile>? _files;
  final _docs = <int, FlowDoc?>{};

  /// `<stem>.dlog`'s Symbol → its flow file.
  Map<int, GameFile> get _index => _files ??= {
    for (final f in sliceFiles(_slice, 'flows'))
      if (f.baseName.endsWith('.flow.json'))
        symbolOfLua(
          '${f.baseName.replaceFirst(RegExp(r'\.flow\.json$'), '')}.dlog',
        ): f,
  };

  /// The dialog whose resource name has Symbol [crc], or null.
  FlowDoc? byCrc(int crc) => _docs.putIfAbsent(crc, () {
    final f = _index[crc];
    if (f == null) return null;
    final doc = FlowDoc.fromJson(
      (jsonDecode(f.readAsString()) as Map).cast<String, Object?>(),
    );
    // Its rule values know where they come from (snapshots).
    flowRuleValues(doc);
    return doc;
  });

  /// The dialog named [file] (`<name>.dlog`), or null.
  FlowDoc? byName(String file) => byCrc(symbolOfLua(file));

  // alloc-cold: a lookup by name for a tool or a mod.
  /// The name of [d]'s flow file without its extension, by which the branch
  /// table and the story give the dialog. The dialog's own name can differ in
  /// upper and lower case.
  String nameOf(FlowDoc d) =>
      _index[symbolOfLua(d.dlog)]?.baseName.replaceFirst('.flow.json', '') ??
      d.dlog;

  /// Every dialog in the slice (loaded on first use).
  Iterable<FlowDoc> get all => [for (final crc in _index.keys) ?byCrc(crc)];
}
