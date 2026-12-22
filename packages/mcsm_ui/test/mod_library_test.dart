// The tables of mcsm_mod_screens beside the widgets that they describe, and
// its copy of rfw's text format beside the package.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_mod_screens/mcsm_mod_screens.dart';
import 'package:mcsm_ui/src/mods/mod_library.dart';

/// The folder of [package] as this package resolves it.
String _folder(String package) {
  final config = File('.dart_tool/package_config.json').absolute;
  final j = jsonDecode(config.readAsStringSync()) as Map<String, Object?>;
  final p = (j['packages']! as List).cast<Map<String, Object?>>().firstWhere(
    (p) => p['name'] == package,
  );
  return config.uri.resolve('${p['rootUri']}/').toFilePath();
}

/// [dart] without its layout and comments, which the formatter changes.
String _plain(String dart) => dart
    .replaceAll(RegExp('//[^\n]*'), '')
    .replaceAll(RegExp(r'\s+'), '')
    .replaceAll(RegExp(r',(?=[)\]}])'), '');

void main() {
  test('each widget of the tables exists and no other', () {
    expect(coreWidgetLibrary.widgets.keys, unorderedEquals(coreWidgets.keys));
    expect(
      lecternWidgetLibrary.widgets.keys,
      unorderedEquals(lecternWidgets.keys),
    );
  });

  test("the core widgets' arguments are those that rfw reads and the lists' "
      'own', () {
    final code = File(
      '${_folder('rfw')}lib/src/flutter/core_widgets.dart',
    ).readAsStringSync();
    for (final MapEntry(key: name, value: arguments) in coreWidgets.entries) {
      final from = code.indexOf("'$name': (");
      expect(from, greaterThan(0), reason: name);
      final end = code.indexOf(RegExp(r"\n *'[A-Z]\w+': \("), from + 1);
      final body = code.substring(from, end < 0 ? null : end);
      final read = {
        for (final m in RegExp(r"\['(\w+)'[\],]").allMatches(body)) m[1]!,
      };
      expect(
        arguments.difference(listArguments),
        unorderedEquals(read),
        reason: name,
      );
    }
  });

  test("the copy of the core widgets is rfw's, without the icons", () {
    final rfw = _plain(
      File(
        '${_folder('rfw')}lib/src/flutter/core_widgets.dart',
      ).readAsStringSync(),
    );
    final own = _plain(
      File('lib/src/mods/mod_core_widgets.dart').readAsStringSync(),
    );
    final starts = [...RegExp(r"'([A-Z]\w+)':\(").allMatches(own)];
    expect([for (final m in starts) m[1]], unorderedEquals(coreWidgets.keys));
    for (final (i, m) in starts.indexed) {
      final end = i + 1 < starts.length ? starts[i + 1].start : own.length;
      final body = own
          .substring(m.start, end)
          .replaceAll(RegExp(r'[,};]+$'), '');
      expect(rfw.contains(body), isTrue, reason: m[1]);
    }
    expect(own, isNot(contains('Icon')));
  });

  test("the lectern widgets' arguments are those that they read", () {
    final code = File('lib/src/mods/mod_library.dart').readAsStringSync();
    for (final MapEntry(key: name, value: arguments)
        in lecternWidgets.entries) {
      final f = '_${name[0].toLowerCase()}${name.substring(1)}';
      final from = code.indexOf('Widget $f(');
      expect(from, greaterThan(0), reason: name);
      final end = code.indexOf('\nWidget ', from + 1);
      final body = code.substring(from, end < 0 ? null : end);
      final read = {
        for (final m in RegExp(
          r"(?:s\.\w+\(|\[)'(\w+)'(?=[\)\],])",
        ).allMatches(body))
          m[1]!,
      };
      expect(read, unorderedEquals(arguments), reason: name);
    }
  });

  test("the copy of the text format is rfw's", () {
    final rfw = _folder('rfw'), own = _folder('mcsm_mod_screens');
    for (final f in ['model.dart', 'text.dart']) {
      expect(
        _plain(File('${own}lib/src/rfw/$f').readAsStringSync()),
        _plain(File('${rfw}lib/src/dart/$f').readAsStringSync()),
        reason: f,
      );
    }
  });
}
