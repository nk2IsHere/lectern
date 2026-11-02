import 'dart:convert';
import 'dart:io';

void writeReport(
  Directory out,
  Map<String, Object?> report,
  List<String> broken,
  List<String> check,
) {
  report['broken'] = broken;
  report['check'] = check;
  File(
    '${out.path}/report.json',
  ).writeAsStringSync(const JsonEncoder.withIndent(' ').convert(report));
  final md = StringBuffer()
    ..writeln('# Episode check: ${report['set']}')
    ..writeln()
    ..writeln(
      'Slice: `${report['slice']}`. Started ${report['started']}, '
      'finished ${report['finished'] ?? '-'}.',
    )
    ..writeln()
    ..writeln('## Broken (${broken.length})')
    ..writeln();
  for (final b in broken) {
    md.writeln('- $b');
  }
  if (broken.isEmpty) md.writeln('Nothing.');
  if (check.isNotEmpty) {
    md
      ..writeln()
      ..writeln('## To check (${check.length})')
      ..writeln();
    for (final c in check) {
      md.writeln('- $c');
    }
  }
  if (report['reslice'] case final Map r) {
    md
      ..writeln()
      ..writeln('## Reslice')
      ..writeln()
      ..writeln('${r['summary']} (exit ${r['exitCode']}, ${r['seconds']} s)');
  }
  if (report['sliceCheck'] case final Map s) {
    md
      ..writeln()
      ..writeln('## Slice')
      ..writeln()
      ..writeln(
        '- assets: ${s['assets']}, '
        '${((s['sizeBytes'] as int) / 1e9).toStringAsFixed(1)} GB',
      )
      ..writeln('- unresolved ${s['unresolved']}: ${s['unresolvedByReason']}')
      ..writeln('- clip gaps ${s['clipGaps']}: ${s['clipGapsByReason']}')
      ..writeln(
        '- files named by string: ${s['namedByString']}, '
        'not in the slice: ${(s['namedMissing'] as List).length} '
        '(episode scripts/dialogs: '
        '${(s['namedMissing'] as List).where((m) => (m as Map)['episode'] == true).length})',
      );
    final ep = [
      for (final m in (s['namedMissing'] as List).cast<Map>())
        if (m['episode'] == true) m,
    ];
    if (ep.isNotEmpty) {
      md.writeln(
        '\n| named by the episode, not in the slice | in install | '
        'not in this boot | from |\n|---|---|---|---|',
      );
      for (final m in ep) {
        md.writeln(
          '| ${m['name']} | ${m['inInstall'] ?? '?'} | '
          '${m['notInBoot']} | ${(m['from'] as List).take(3).join(', ')} |',
        );
      }
    }
  }
  if (report['boot'] case final Map b) {
    md
      ..writeln()
      ..writeln('## Boot and hand-over')
      ..writeln()
      ..writeln('- config: ${b['config']}')
      ..writeln(
        '- first script: ${b['firstScript']}; recap copies: '
        '${(b['recapCopies'] as List).isEmpty ? 'none' : (b['recapCopies'] as List).join(', ')}',
      )
      ..writeln(
        '- choice logs: ${(b['choiceLogs'] as Map)['want']} '
        '(missing ${(b['choiceLogs'] as Map)['missing']})',
      )
      ..writeln('- choice sets used: ${b['choiceSets']}');
    final values = (b['values'] as Map).cast<String, Map>();
    if (values.isNotEmpty) {
      md.writeln('\n| key | A | B |\n|---|---|---|');
      for (final MapEntry(:key, :value) in values.entries) {
        md.writeln('| $key | ${value['A']} | ${value['B']} |');
      }
    }
  }
  if (report['census'] case final Map c) {
    md
      ..writeln()
      ..writeln('## Unbound names')
      ..writeln()
      ..writeln(
        '${c['unboundReferenced']} unbound names appear in the '
        'scripts; called by the episode\'s own scripts or dialogs: '
        '${(c['episode'] as Map).isEmpty ? 'none' : (c['episode'] as Map).keys.join(', ')}.',
      );
  }
  for (final (key, title) in [
    ('menuRuns', 'Debug-menu entries'),
    ('newGames', 'New games'),
  ]) {
    final list = (report[key] as List?)?.cast<Map>();
    if (list == null) continue;
    md
      ..writeln()
      ..writeln('## $title')
      ..writeln();
    for (final r in list) {
      final opened = [
        for (final o in r['opened'] as List)
          '$o'.replaceAll(RegExp(r' \(wall.*'), '').replaceAll(' OPEN ', ' '),
      ];
      md.writeln(
        '### ${r['label']}${r['crashed'] == true ? ' — CRASHED' : ''}',
      );
      md.writeln();
      md.writeln('- opened: ${opened.join(' → ')}');
      md.writeln('- stops: ${(r['stops'] as List).join(' / ')}');
      if ((r['unbound'] as List).isNotEmpty) {
        md.writeln('- unbound: ${(r['unbound'] as List).join(', ')}');
      }
      if ((r['scriptErrors'] as List).isNotEmpty) {
        md.writeln(
          '- ScriptErrors: ${(r['scriptErrors'] as List).join(' / ')}',
        );
      }
      if ((r['missing'] as List).isNotEmpty) {
        md.writeln(
          '- missing: ${(r['missing'] as List).take(8).join(' / ')}'
          '${(r['missing'] as List).length > 8 ? ' …' : ''}',
        );
      }
      final kinds = (r['problemKinds'] as Map).entries.toList()
        ..sort((a, b) => (b.value as int).compareTo(a.value as int));
      if (kinds.isNotEmpty) {
        md.writeln(
          '- problems: ${[for (final k in kinds.take(6)) '${k.key} ×${k.value}'].join('; ')}',
        );
      }
      if (key == 'newGames') {
        md.writeln('- last marks:\n');
        for (final m in r['lastMarks'] as List) {
          md.writeln('      $m');
        }
      }
      md.writeln();
    }
  }
  File('${out.path}/report.md').writeAsStringSync(md.toString());
}
