import 'dart:io';

class Probe {
  Probe(this.kind, this.id, this.label, this.args);
  final String kind, id, label;
  final List<String> args;
  int exitCode = -1, wall = 0;
  String stdout = '';

  List<String> _lines(String f) {
    final file = File('${args[2]}/$f');
    return file.existsSync()
        ? file.readAsLinesSync().where((l) => l.trim().isNotEmpty).toList()
        : const [];
  }

  Map<String, Object?> summary() {
    final marks = _lines('marks.txt');
    final log = _lines('log.txt');
    final problems = _lines('problems.txt');
    final crashed =
        exitCode != 0 ||
        stdout.contains('Unhandled exception') ||
        !File('${args[2]}/marks.txt').existsSync();
    // Problems and warnings by their kind (the text before the first name).
    Map<String, int> kinds(Iterable<String> lines) {
      final m = <String, int>{};
      for (final l in lines) {
        final k = l
            .replaceAll(
              RegExp(r'\S+\.(anm|chore|d3dtx|glb|wbox|prop)\b'),
              '<f>',
            )
            .replaceAll(RegExp(r'\b\d+\b'), '<n>')
            .replaceAll(RegExp(r'\bfor \S+'), 'for <agent>');
        m.update(k, (n) => n + 1, ifAbsent: () => 1);
      }
      return m;
    }

    return {
      'id': id,
      'label': label,
      'exitCode': exitCode,
      'wallSeconds': wall,
      'crashed': crashed,
      'tail': crashed
          ? stdout
                .trim()
                .split('\n')
                .reversed
                .take(3)
                .toList()
                .reversed
                .join(' | ')
          : null,
      'opened': [
        for (final m in marks)
          if (m.contains(' OPEN ')) m,
      ],
      'stops': [
        for (final m in marks)
          if (m.contains('STALL') ||
              m.startsWith('    dlg') ||
              m.startsWith('end '))
            m,
      ],
      'lastMarks': marks.length > 12 ? marks.sublist(marks.length - 12) : marks,
      // Where the free-walk driver ran out of ideas: the uses it repeats
      // since the last progress (a scene, a choice, a resume).
      'loop': () {
        final tail = <String>[];
        for (final m in marks.reversed) {
          if (m.contains(' OPEN ') ||
              m.contains(' resumed') ||
              m.contains(' choice ')) {
            break;
          }
          final u = RegExp(r'freewalk (?:use|pick) (\S+)').firstMatch(m);
          if (u != null) tail.add(u[1]!);
        }
        final set = tail.toSet();
        return tail.length >= 2 * set.length && set.isNotEmpty
            ? (set.toList()..sort()).join(', ')
            : null;
      }(),
      'unbound': _lines('unbound.txt'),
      'scriptErrors': [
        for (final l in log)
          if (l.startsWith('ScriptError')) l,
      ],
      'missing': [
        for (final l in log)
          if (l.contains('not in the slice') ||
              l.contains('missing') ||
              l.contains('not found'))
            l,
      ],
      'problemKinds': kinds(problems),
    };
  }
}
