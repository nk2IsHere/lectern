// The slice's dialogs (`flows/<name>.flow.json`), loaded on demand by the
// dlog's Symbol.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_flow/mcsm_flow.dart';

import '../lua/objects.dart';

class DialogLibrary {
  DialogLibrary(String slicePath) : _dir = Directory('$slicePath/flows');

  final Directory _dir;
  Map<int, File>? _files;
  final _docs = <int, FlowDoc?>{};

  /// `<stem>.dlog`'s Symbol → its flow file.
  Map<int, File> get _index => _files ??= {
    if (_dir.existsSync())
      for (final f in _dir.listSync().whereType<File>())
        if (f.path.endsWith('.flow.json'))
          symbolOfLua(
            '${f.uri.pathSegments.last.replaceFirst(RegExp(r'\.flow\.json$'), '')}.dlog',
          ): f,
  };

  /// The dialog whose resource name has Symbol [crc], or null.
  FlowDoc? byCrc(int crc) => _docs.putIfAbsent(crc, () {
    final f = _index[crc];
    if (f == null) return null;
    final doc = FlowDoc.fromJson(
      (jsonDecode(f.readAsStringSync()) as Map).cast<String, Object?>(),
    );
    // Its rule values know where they come from (snapshots).
    flowRuleValues(doc);
    return doc;
  });

  /// The dialog named [file] (`<name>.dlog`), or null.
  FlowDoc? byName(String file) => byCrc(symbolOfLua(file));

  /// Every dialog in the slice (loaded on first use).
  Iterable<FlowDoc> get all => [for (final crc in _index.keys) ?byCrc(crc)];
}
