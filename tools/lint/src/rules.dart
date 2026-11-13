// The code_shape rules: what counts as an exe address, as history in a
// comment, as an over-long comment block or function.
import 'lexer.dart';

const hardLimit = 1000;
const softLimit = 500;
const commentBlockLimit = 12;
const headerBlockLimit = 20;
const functionLimit = 150;

class Hit {
  Hit(this.check, this.rule, this.line, this.text);

  /// The ratcheted category: exe-address, history or long-comment.
  final String check;

  /// The rule within it (for the listing).
  final String rule;
  final int line;
  final String text;
}

// ---------------------------------------------------------------------------
// Exe addresses
//
// A comment or string cites an exe address when it holds:
//  - a source tag `[EXE …]` or `[EXE2 …]`;
//  - a disassembler name (sub_826C50, loc_…, dword_…, FUN_…, DAT_…);
//  - a hex number of 6 to 9 digits that falls where code and data of the
//    shipped executables load: GameApp.exe (S1, 32-bit, image base 0x400000)
//    from 0x401000 to 0xefffff, Minecraft2.exe (S2, 64-bit, image base
//    0x140000000) from 0x140001000 to 0x14fffffff, and DLLs at the default
//    DLL base (FMOD's, 0x10000000) from 0x10001000 to 0x10ffffff.
// Not counted, as they are constants rather than citations: hex literals in
// code (values); numbers outside both ranges (masks such as 0xffffff or
// 0x00ff00ff, magic numbers, offsets and sizes, which are short); numbers in
// range that are 4 KiB aligned (0x800000 is a float bit or a size far more
// often than an address); runs of one repeated digit (0xaaaaaa).

final _exeTag = RegExp(r'\[EXE2?\b');
final _disasmName = RegExp(
  r'\b(sub|loc|off|dword|qword|word|byte|unk|stru|FUN|DAT|LAB|PTR)_[0-9A-Fa-f]{6,9}\b',
);
final _hex = RegExp(
  r'(?<![0-9A-Za-z_])0[xX]([0-9a-fA-F]{6,9})(?![0-9A-Za-z_])',
);

bool looksLikeAddress(String digits) {
  final v = int.parse(digits, radix: 16);
  if ((v & 0xfff) == 0) return false;
  if (RegExp(r'^(.)\1+$').hasMatch(digits.toLowerCase())) return false;
  final s1 = digits.length <= 8 && v >= 0x401000 && v <= 0xefffff;
  final s2 = v >= 0x140001000 && v <= 0x14fffffff;
  final dll = digits.length == 8 && v >= 0x10001000 && v <= 0x10ffffff;
  return s1 || s2 || dll;
}

/// The exe-address rule that [text] breaks, or null.
String? exeAddressRule(String text) {
  if (_exeTag.hasMatch(text)) return 'exe-tag';
  if (_disasmName.hasMatch(text)) return 'disasm-name';
  for (final m in _hex.allMatches(text)) {
    if (looksLikeAddress(m.group(1)!)) return 'hex-address';
  }
  return null;
}

// ---------------------------------------------------------------------------
// History in comments
//
// Comments say why and carry no history: no dates, run ids, agent or branch
// names, commit hashes, "the port used to…" narrative, pointers into plans,
// reports, memory files or research/, and no "the user" meaning the
// developer. Names of agents that ran on the project are listed below; ones
// that are ordinary words (bow, cuts, looks) cannot be told from prose and
// are left out.

const agentNames = {
  'anim5',
  'audio5',
  'check1',
  'ctl1',
  'd1reg',
  'doc2a',
  'doc2b',
  'doc2c',
  'enchant1',
  'engine7',
  'engine8',
  'fog1',
  'fx3',
  'fx3b',
  'fx3g',
  'fx3p',
  'fx4',
  'fx5',
  'light1',
  'lint3',
  'loc1',
  'looks2',
  'loose1',
  'pad3',
  'perf2',
  'perf3',
  'perf4',
  'pops1',
  'priv1',
  'recap6',
  'refactor1',
  'regress1',
  'replay5',
  'resume1',
  's1bugs',
  's2h1',
  's2h2',
  's2survey',
  'seed1',
  'seed2',
  'sky1',
  'snap2',
  'stop1',
  'struct1',
  'sweep102',
  'timing1',
  'tri1',
  'ui1',
  'verify1',
  'vfx1',
  'vfx2',
  'woolfog1',
};

final _historyRules = <String, RegExp>{
  'run-id': RegExp(r'\b20\d{6}-\d{6}\b'),
  'date': RegExp(r'\b20[12]\d-[01]\d(-[0-3]\d)?\b'),
  'branch': RegExp(r'\bfix-(?!up\b)[a-z]+\d*\b'),
  'agent': RegExp('\\b(${agentNames.join('|')})\\b'),
  'narrative': RegExp(
    r'\bthe port (had|used to|was|did|drew|played|kept|left|sent|lost)\b'
    r'|\bpreviously\b|\b(we|it|this|they|that|which) used to\b'
    r'|\bfixed (in|by)\b|\bwas (wrong|broken|buggy)\b'
    r'|\(was\b|\b(before|after) the fix\b|\bregress(ed|ion from)\b',
    caseSensitive: false,
  ),
  'pointer': RegExp(
    r'\bREPORT\b|REPORT-|\bSP\d[a-z]?\d?(-\d)?\b|docs/memory/'
    r'|\bstatus-[a-z0-9-]+\.md\b|superpowers/plans|\bresearch/'
    r'|\bS2[a-h]\b',
  ),
  // "the user store" and "the user location" are the game's own terms.
  'user': RegExp(
    r'\bthe user\b(?![- ](store|location|bundle|profile|prefs)|-)'
    r"|\buser's\b",
  ),
};

// Commit hashes: 7 to 12 hex digits with a letter and a digit, counted only
// when git knows them as commits (see [hashCandidates]), so CRCs and type
// version hashes in comments are left alone.
final _hashCandidate = RegExp(
  r'(?<![0-9A-Za-z_#])(?=[0-9a-f]*[a-f])(?=[0-9a-f]*[0-9])[0-9a-f]{7,12}(?![0-9A-Za-z_])',
);

/// Hash-shaped words in comment line [text].
Iterable<String> hashCandidates(String text) =>
    _hashCandidate.allMatches(text).map((m) => m.group(0)!);

/// The history rule that comment line [text] breaks, or null.
String? historyRule(String text) {
  for (final e in _historyRules.entries) {
    if (e.value.hasMatch(text)) return e.key;
  }
  return null;
}

// ---------------------------------------------------------------------------

/// Every comment and string hit in [toks].
List<Hit> commentHits(List<Tok> toks, Lang lang) {
  final hits = <Hit>[];
  for (final t in toks) {
    if (t.kind == TokKind.comment) {
      final lines = t.text.split('\n');
      for (var k = 0; k < lines.length; k++) {
        final l = lines[k];
        final e = exeAddressRule(l);
        if (e != null) hits.add(Hit('exe-address', e, t.line + k, l.trim()));
        final h = historyRule(l);
        if (h != null) hits.add(Hit('history', h, t.line + k, l.trim()));
      }
    } else if (t.kind == TokKind.string && isExact(lang)) {
      final e = exeAddressRule(t.text);
      if (e != null) {
        hits.add(
          Hit(
            'exe-address',
            'string-$e',
            t.line,
            t.text.split('\n').first.trim(),
          ),
        );
      }
    }
  }
  return hits;
}

/// Runs of consecutive comment lines longer than the limit (the file's
/// leading header has the larger limit).
List<Hit> longCommentHits(List<Tok> toks) {
  // Lines that hold code, and lines that hold comments.
  final code = <int>{};
  final comment = <int>{};
  for (final t in toks) {
    for (var n = t.line; n <= t.endLine; n++) {
      (t.isCode ? code : comment).add(n);
    }
  }
  final firstCode = code.isEmpty
      ? 1 << 30
      : code.reduce((a, b) => a < b ? a : b);
  final lines = comment.difference(code).toList()..sort();
  final hits = <Hit>[];
  var start = 0;
  for (var k = 1; k <= lines.length; k++) {
    if (k == lines.length || lines[k] != lines[k - 1] + 1) {
      final first = lines[start], last = lines[k - 1];
      final len = last - first + 1;
      final header = last < firstCode;
      final limit = header ? headerBlockLimit : commentBlockLimit;
      if (len > limit) {
        hits.add(
          Hit(
            'long-comment',
            header ? 'header' : 'block',
            first,
            '$len comment lines (limit $limit)',
          ),
        );
      }
      start = k;
    }
  }
  return hits;
}

class FunctionSpan {
  FunctionSpan(this.name, this.start, this.end);
  final String name;
  final int start, end;
  int get lines => end - start + 1;
}

/// Function bodies longer than [functionLimit] lines (an approximation by
/// brace matching over the code tokens; warnings only).
List<FunctionSpan> longFunctions(List<Tok> toks, Lang lang) {
  final code = toks.where((t) => t.isCode).toList();
  final spans = lang == Lang.rust
      ? _rustFunctions(code)
      : lang == Lang.dart
      ? _dartFunctions(code)
      : const <FunctionSpan>[];
  return spans.where((f) => f.lines > functionLimit).toList();
}

int _matchBrace(List<Tok> code, int open) {
  var depth = 0;
  for (var k = open; k < code.length; k++) {
    final t = code[k];
    if (t.kind != TokKind.punct) continue;
    if (t.text == '{') depth++;
    if (t.text == '}' && --depth == 0) return k;
  }
  return code.length - 1;
}

List<FunctionSpan> _rustFunctions(List<Tok> code) {
  final out = <FunctionSpan>[];
  for (var k = 0; k < code.length; k++) {
    if (code[k].kind != TokKind.word || code[k].text != 'fn') continue;
    if (k + 1 >= code.length || code[k + 1].kind != TokKind.word) continue;
    var paren = 0;
    for (var j = k + 2; j < code.length; j++) {
      final t = code[j];
      if (t.kind != TokKind.punct) continue;
      if (t.text == '(' || t.text == '[') paren++;
      if (t.text == ')' || t.text == ']') paren--;
      if (paren == 0 && t.text == ';') break;
      if (paren == 0 && t.text == '{') {
        out.add(
          FunctionSpan(
            code[k + 1].text,
            code[k].line,
            code[_matchBrace(code, j)].endLine,
          ),
        );
        break;
      }
    }
  }
  return out;
}

// Dart: at top level or in a class-like body, a `{` that opens neither a
// class-like body nor a variable's literal is a function body.
List<FunctionSpan> _dartFunctions(List<Tok> code) {
  final out = <FunctionSpan>[];
  const classy = {'class', 'mixin', 'enum', 'extension'};
  void scan(int from, int to) {
    var stmt = from;
    var paren = 0;
    for (var k = from; k < to; k++) {
      final t = code[k];
      if (t.kind != TokKind.punct) continue;
      if (t.text == '(' || t.text == '[') paren++;
      if (t.text == ')' || t.text == ']') paren--;
      if (paren != 0) continue;
      if (t.text == ';') {
        stmt = k + 1;
        continue;
      }
      if (t.text != '{') continue;
      final end = _matchBrace(code, k);
      final head = code.sublist(stmt, k);
      if (head.any((h) => h.kind == TokKind.word && classy.contains(h.text))) {
        scan(k + 1, end);
      } else {
        final firstParen = head.indexWhere((h) => h.text == '(');
        final firstEq = head.indexWhere((h) => h.text == '=');
        final isVar = firstEq >= 0 && (firstParen < 0 || firstEq < firstParen);
        if (!isVar && head.isNotEmpty) {
          final name = firstParen > 0
              ? head[firstParen - 1].text
              : head
                    .lastWhere(
                      (h) => h.kind == TokKind.word,
                      orElse: () => head.last,
                    )
                    .text;
          out.add(FunctionSpan(name, head.first.line, code[end].endLine));
        }
      }
      k = end;
      stmt = end + 1;
    }
  }

  scan(0, code.length);
  return out;
}

// A season in a code name: an identifier part `S1`/`S2`/`Season2` (or a
// leading `s1`/`s2`/`season2` before another part), or a path part `s1`/`s2`/`season2`. Code is
// named by what it does; only a season table, a table generated from one
// exe, the oracle's per-exe harness and a data test's slice keep one
// (docs/superpowers/specs/2026-11-13-season-neutral-code-design.md, rule 4),
// and those are the baseline's.
final _seasonWord = RegExp(
  r'(^|[a-z0-9_])(S1|S2|Season2)(?=[A-Z_0-9]|$)|^_*(s1|s2|season2)(?=[A-Z_])',
);
final _seasonPath = RegExp(r'(^|[/_])(s1|s2|season2)(?=[/_.])');

/// The season names in [path] and its code words [toks].
List<Hit> seasonNameHits(String path, List<Tok> toks) => [
  if (_seasonPath.hasMatch(path)) Hit('season-name', 'path', 1, path),
  for (final t in toks)
    if (t.kind == TokKind.word && _seasonWord.hasMatch(t.text))
      Hit('season-name', 'word', t.line, t.text),
];
