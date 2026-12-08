// Refuses the game's own names in code: the declared seasons' ids, labels
// and exes, the slices' names, the episode sets and the options' overlay
// suffixes as string literals, and loops and comparisons over season
// numbers. A season number 0, which stands for every season, is no name. These belong in the declarations of mods/base/. Tests,
// research/ and the files of tools/lint/game_names.yaml are left out, and a
// line with the comment `// game-name: <reason>` on it or above it keeps
// its names. Run it from the repository root. Usage --help.
import 'dart:io';

const usage = '''
dart tools/lint/lint.dart game_names [<path>…]

Lists the season and episode names in the code of packages/, apps/, tools/
and mods/ui/packages/, or of the given files and folders, and exits with 1
when there are any. The names come from mods/base/seasons.yml, slices.yml and
variants.yml. tools/lint/game_names.yaml lists the files that keep their
names, each with its reason.''';

/// The folders of code, as tools/lint/config.yaml gives them.
const codeRoots = ['packages/', 'apps/', 'tools/', 'mods/ui/packages/'];

/// The path parts of files that keep their names: tests and their data.
const testParts = [
  '/test/',
  '/integration_test/',
  '/test_driver/',
  '/fixtures/',
  '/testing/',
];

void main(List<String> args) {
  if (args.contains('--help') || args.contains('-h')) {
    stdout.writeln(usage);
    return;
  }
  final names = GameNames.read('mods/base');
  final allowed = readAllowed('tools/lint/game_names.yaml');
  final files = <String>[];
  for (final root in args.isEmpty ? codeRoots : args) {
    final t = FileSystemEntity.typeSync(root);
    if (t == FileSystemEntityType.file) files.add(root);
    if (t != FileSystemEntityType.directory) continue;
    for (final e in Directory(root).listSync(recursive: true)) {
      if (e is File && e.path.endsWith('.dart')) files.add(e.path);
    }
  }
  var hits = 0;
  for (final f in files..sort()) {
    final path = f.startsWith('./') ? f.substring(2) : f;
    if (testParts.any(path.contains) ||
        path.startsWith('research/') ||
        path.startsWith('tools/lint/') ||
        path.contains('/.dart_tool/') ||
        path.contains('/build/')) {
      continue;
    }
    if (allowed.keys.any(path.startsWith)) continue;
    for (final h in names.hitsIn(File(f).readAsStringSync())) {
      stdout.writeln('$path:${h.line}: ${h.text} (${h.why})');
      hits++;
    }
  }
  if (hits > 0) {
    stdout.writeln(
      '$hits game names in code. Take them from the declarations, or list '
      'the file in tools/lint/game_names.yaml with its reason, or mark the '
      'line with // game-name: <reason>.',
    );
    exitCode = 1;
  }
}

/// The files and folders of tools/lint/game_names.yaml with their reasons.
Map<String, String> readAllowed(String path) => {
  for (final l in File(path).readAsLinesSync())
    if (RegExp(r'^([^#\s][^:]*):\s*(.+)$').firstMatch(l) case final m?)
      m[1]!.trim(): m[2]!.trim(),
};

/// One name found in a line.
typedef GameNameHit = ({int line, String text, String why});

/// The names of the base declarations that code must not hold.
final class GameNames {
  GameNames(this._literals, this._words);

  /// Names that a whole string literal must not be, with their kind.
  final Map<String, String> _literals;

  /// Names that a string literal must not hold as a word or start a word
  /// with, with their kind.
  final Map<String, String> _words;

  static final _field = RegExp(r'^\s*(?:-\s*)?(\w+):\s*(.+?)\s*$');

  /// Reads the names of the declarations in [dir].
  static GameNames read(String dir) {
    final literals = <String, String>{};
    final words = <String, String>{};
    Iterable<(String, String)> fields(String file) sync* {
      for (final l in File('$dir/$file').readAsLinesSync()) {
        if (l.trimLeft().startsWith('#')) continue;
        if (_field.firstMatch(l) case final m?) {
          yield (m[1]!, m[2]!.replaceAll(RegExp(r'''^['"]|['"]$'''), ''));
        }
      }
    }

    for (final (k, v) in fields('seasons.yml')) {
      if (k == 'id') literals[v] = 'season id';
      if (k == 'label') words[v] = 'season label';
      if (k == 'exe') words[v] = 'season exe';
    }
    for (final (k, v) in fields('slices.yml')) {
      if (k == 'name') {
        words[v] = 'slice name';
        // The start of an episode's name before its last digit, such as
        // the prefix that code completes with a number.
        if (RegExp(r'^[a-z]+\d{2,}$').hasMatch(v)) {
          words[v.substring(0, v.length - 1)] = 'slice name prefix';
        }
      }
      if (k == 'episode') {
        words[v] = 'episode set';
        words[v.substring(0, v.length - 1)] = 'episode set prefix';
      }
    }
    for (final (k, v) in fields('variants.yml')) {
      if (k == 'overlay' && v.startsWith('{slice}')) {
        words[v.substring('{slice}'.length)] = 'option overlay suffix';
      }
    }
    return GameNames(literals, words);
  }

  static final _seasonLoop = RegExp(r'\[\s*1\s*,\s*2\s*\]|\[\s*2\s*,\s*1\s*\]');
  static final _seasonCompare = RegExp(
    r'\b\w*[sS]eason\w*\s*[=!]=\s*[1-9]\d*\b|\b[1-9]\d*\s*[=!]=\s*\w*[sS]eason\b',
  );

  /// A season's id or an episode set made from a number, such as
  /// `'s$season'` or `'Minecraft${season}01'`.
  static final _madeName = RegExp(r'(^|[/_])s\$\{?\w*[sS]eason|Minecraft\$');

  /// Returns the names in the Dart source [text].
  List<GameNameHit> hitsIn(String text) {
    final out = <GameNameHit>[];
    final lines = text.split('\n');
    bool marked(int line) =>
        lines[line - 1].contains('// game-name:') ||
        (line > 1 && lines[line - 2].trimLeft().startsWith('// game-name:'));
    for (final p in DartParts.of(text)) {
      if (marked(p.line)) continue;
      if (p.isString) {
        if (_madeName.firstMatch(p.text) case final m?) {
          final line =
              p.line + '\n'.allMatches(p.text.substring(0, m.start)).length;
          if (!marked(line)) {
            out.add((line: line, text: m[0]!, why: 'name made from a number'));
          }
          continue;
        }
        if (_literals[p.text] case final why?) {
          out.add((line: p.line, text: "'${p.text}'", why: why));
          continue;
        }
        for (final MapEntry(key: w, value: why) in _words.entries) {
          final at = p.text.indexOf(w);
          if (at < 0) continue;
          final before = at == 0 ? '' : p.text[at - 1];
          if (RegExp(r'[A-Za-z0-9]').hasMatch(before)) continue;
          final line = p.line + '\n'.allMatches(p.text.substring(0, at)).length;
          if (marked(line)) continue;
          out.add((line: line, text: w, why: why));
          break;
        }
      } else {
        for (final r in [_seasonLoop, _seasonCompare]) {
          for (final m in r.allMatches(p.text)) {
            final line =
                p.line + '\n'.allMatches(p.text.substring(0, m.start)).length;
            if (marked(line)) continue;
            out.add((
              line: line,
              text: m[0]!,
              why: r == _seasonLoop ? 'season loop' : 'season number',
            ));
          }
        }
      }
    }
    return out;
  }
}

/// A run of Dart source that is code or one string literal's text, with the
/// line it starts on. Comments are left out.
typedef DartPart = ({bool isString, String text, int line});

/// Splits Dart source into code and string literals.
abstract final class DartParts {
  static List<DartPart> of(String s) {
    final out = <DartPart>[];
    var i = 0, line = 1, start = 0, startLine = 1;
    final code = StringBuffer();
    void flushCode() {
      if (code.isNotEmpty) {
        out.add((isString: false, text: code.toString(), line: startLine));
        code.clear();
      }
    }

    while (i < s.length) {
      final c = s[i];
      if (s.startsWith('//', i)) {
        final end = s.indexOf('\n', i);
        i = end < 0 ? s.length : end;
        continue;
      }
      if (s.startsWith('/*', i)) {
        final end = s.indexOf('*/', i + 2);
        final stop = end < 0 ? s.length : end + 2;
        line += '\n'.allMatches(s.substring(i, stop)).length;
        i = stop;
        continue;
      }
      final raw =
          c == 'r' && i + 1 < s.length && (s[i + 1] == "'" || s[i + 1] == '"');
      if (c == "'" || c == '"' || raw) {
        if (raw && i > 0 && RegExp(r'\w').hasMatch(s[i - 1])) {
          code.write(c);
          i++;
          continue;
        }
        flushCode();
        final q0 = raw ? i + 1 : i;
        final q = s[q0];
        final triple = s.startsWith('$q$q$q', q0);
        final close = triple ? '$q$q$q' : q;
        var j = q0 + close.length;
        start = j;
        final lineAt = line;
        while (j < s.length && !s.startsWith(close, j)) {
          if (!raw && s[j] == r'\') j++;
          if (j < s.length && s[j] == '\n') line++;
          j++;
        }
        out.add((
          isString: true,
          text: s.substring(start, j.clamp(start, s.length)),
          line: lineAt,
        ));
        i = j + close.length;
        startLine = line;
        continue;
      }
      if (code.isEmpty) startLine = line;
      if (c == '\n') line++;
      code.write(c);
      i++;
    }
    flushCode();
    return out;
  }
}
