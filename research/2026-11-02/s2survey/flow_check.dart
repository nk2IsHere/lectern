// S2 survey probe: converts S2 dlog typed-JSON (from s2_meta_check.dart
// --out) to our flow format with mcsm_convert's dlogToFlow, then validates.
// dart --packages=<pc_s2.json> flow_check.dart <json_s2/dlog dir> [flow out dir]
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';

void main(List<String> args) {
  var ok = 0, withProblems = 0;
  final errs = <String, List<String>>{};
  final kinds = <String, int>{};
  for (final f in Directory(args[0]).listSync().whereType<File>()) {
    final name = f.uri.pathSegments.last;
    final root = (jsonDecode(f.readAsStringSync()) as Map)['root']
        as Map<String, Object?>;
    try {
      final doc = dlogToFlow(root);
      ok++;
      if (args.length > 1) {
        File('${args[1]}/$name'.replaceAll('.dlog.json', '.flow.json'))
          ..parent.createSync(recursive: true)
          ..writeAsStringSync(jsonEncode(doc.toJson()));
      }
      final j = doc.toJson() as Map;
      for (final n in (j['nodes'] as List? ?? const [])) {
        final k = (n as Map)['kind'] ?? n['type'];
        kinds['$k'] = (kinds['$k'] ?? 0) + 1;
      }
      final p = validateFlow(doc);
      if (p.isNotEmpty) {
        withProblems++;
        (errs['validate: ${p.first}'] ??= []).add(name);
      }
    } catch (e) {
      final m = '$e'.split('\n').first;
      (errs[m.length > 200 ? m.substring(0, 200) : m] ??= []).add(name);
    }
  }
  print('converted $ok, with validation problems $withProblems');
  print('node kinds: $kinds');
  for (final e in errs.entries) {
    print('  ${e.value.length}× ${e.key} (e.g. ${e.value.first})');
  }
}
