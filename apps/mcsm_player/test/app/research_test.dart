import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/menu/research.dart';
import 'package:mcsm_player/src/app/menu/tab_pages.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

void main() {
  final all = [...researchSources, ...researchTools];

  test('every project has a name, an author, a note and an https page', () {
    for (final r in all) {
      expect(r.name, isNotEmpty);
      expect(r.author, isNotEmpty, reason: r.name);
      expect(r.helped, endsWith('.'), reason: r.name);
      expect(Uri.parse(r.url).scheme, 'https', reason: r.name);
    }
    expect({for (final r in all) r.name}, hasLength(all.length));
  });

  test('the tab has a heading per list and a row per project', () {
    final rows = researchRows();
    expect(rows.whereType<UiSettingHeading>(), hasLength(2));
    final info = rows.whereType<UiSettingInfo>().toList();
    expect([for (final r in info) r.label], [for (final r in all) r.name]);
    expect(info.first.value, researchSources.first.author);
    expect(info.first.description, contains(researchSources.first.url));
  });

  test('README.md acknowledges the same projects with the same pages', () {
    final readme = File('../../README.md').readAsStringSync();
    final start = readme.indexOf('## Acknowledgements');
    expect(start, isNonNegative);
    final section = readme
        .substring(start, readme.indexOf('\n## ', start))
        .replaceAll(RegExp(r'\s+'), ' ')
        .toLowerCase();
    for (final r in all) {
      final link = '[${r.name}](${r.url})'.toLowerCase();
      expect(section, contains(link), reason: r.name);
      final line = section.substring(section.indexOf(link) + link.length);
      expect(
        line.substring(0, line.indexOf(': ')),
        endsWith('by ${r.author.toLowerCase()}'),
        reason: r.name,
      );
    }
  });
}
