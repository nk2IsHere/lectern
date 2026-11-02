// formats_facts: checks that an edit of docs/formats keeps every traced fact.
//
//   dart tools/lint/formats_facts.dart [--base <git ref>] [--old <path>...]
//       [--new <path>...] [--list]
//
// Compares the formats docs at <base> (default HEAD) with the working tree.
// --old names files or directories as they were at <base> (default
// docs/formats); --new names files or directories in the working tree
// (default docs/formats). An --old file may name line ranges to count only
// part of it: `docs/formats/visual.md:222-238,269-340`.
// docs/formats/README.md, the tag legend, is never counted.
//
// It counts three kinds of fact:
// - addresses and constants: every `0x…` token of three or more hex digits
//   (exe addresses, offsets, data addresses, codes); none may be lost;
// - oracle facts: every `ORACLE` tag, plus the old fmod-bank `O` markers;
//   the count may not drop;
// - bare hex ids (8 or 16 hex digits: CRCs, version hashes); losses are
//   listed as warnings, since narrative also held commit hashes.
//
// Exit codes: 0 nothing lost, 1 an address lost or fewer oracle facts.
import 'dart:io';

final _addr = RegExp(r'0x[0-9a-fA-F]{3,}');
final _bareHex = RegExp(
  r'(?<![0-9A-Za-z_])(?:[0-9a-f]{16}|[0-9a-f]{8})(?![0-9A-Za-z_])',
);
final _oracle = RegExp(r'\bORACLE2?\b');
final _fmodO = RegExp(r'\*\*O –|\(O[:)]|\[O[\],:]');

void main(List<String> args) {
  var base = 'HEAD';
  var list = false;
  final oldPaths = <String>[];
  final newPaths = <String>[];
  List<String>? target;
  for (var i = 0; i < args.length; i++) {
    final a = args[i];
    if (a == '--base' && i + 1 < args.length) {
      base = args[++i];
      target = null;
    } else if (a == '--old') {
      target = oldPaths;
    } else if (a == '--new') {
      target = newPaths;
    } else if (a == '--list') {
      list = true;
    } else if (a == '--help' || a == '-h') {
      stdout.writeln(
        'usage: dart tools/lint/formats_facts.dart '
        '[--base <ref>] [--old <path>...] [--new <path>...] [--list]',
      );
      return;
    } else if (target != null) {
      target.add(a);
    } else {
      stderr.writeln('formats_facts: unexpected argument $a');
      exit(2);
    }
  }
  if (oldPaths.isEmpty) oldPaths.add('docs/formats');
  if (newPaths.isEmpty) newPaths.add('docs/formats');

  final before = _Facts()..addAll(_readAtRef(base, oldPaths));
  final after = _Facts()..addAll(_readTree(newPaths));

  final lostAddr = before.addresses.difference(after.addresses).toList()
    ..sort();
  final lostHex = before.hexIds.difference(after.hexIds).toList()..sort();
  stdout.writeln(
    'addresses: ${before.addresses.length} before, '
    '${after.addresses.length} after, ${lostAddr.length} lost',
  );
  stdout.writeln(
    'oracle facts: ${before.oracle} before, ${after.oracle} after',
  );
  stdout.writeln(
    'hex ids: ${before.hexIds.length} before, '
    '${after.hexIds.length} after, ${lostHex.length} lost (warning)',
  );
  if (lostAddr.isNotEmpty) {
    stdout.writeln('lost addresses: ${lostAddr.join(' ')}');
  }
  if (lostHex.isNotEmpty && list) {
    stdout.writeln('lost hex ids: ${lostHex.join(' ')}');
  }
  if (list) {
    final gained = after.addresses.difference(before.addresses).toList()
      ..sort();
    stdout.writeln('new addresses: ${gained.join(' ')}');
  }
  if (lostAddr.isNotEmpty || after.oracle < before.oracle) exitCode = 1;
}

class _Facts {
  final addresses = <String>{};
  final hexIds = <String>{};
  var oracle = 0;

  void addAll(Iterable<String> texts) {
    for (final t in texts) {
      for (final m in _addr.allMatches(t)) {
        addresses.add(m.group(0)!.toLowerCase());
      }
      for (final m in _bareHex.allMatches(t)) {
        final s = m.group(0)!;
        if (s.contains(RegExp(r'[a-f]')) && s.contains(RegExp(r'[0-9]'))) {
          hexIds.add(s);
        }
      }
      oracle += _oracle.allMatches(t).length + _fmodO.allMatches(t).length;
    }
  }
}

bool _counted(String path) =>
    path.endsWith('.md') && !path.endsWith('docs/formats/README.md');

Iterable<String> _readAtRef(String ref, List<String> paths) sync* {
  for (final spec in paths) {
    final colon = spec.indexOf(':');
    final path = colon < 0 ? spec : spec.substring(0, colon);
    final ranges = colon < 0 ? null : _ranges(spec.substring(colon + 1));
    final ls = Process.runSync('git', [
      'ls-tree',
      '-r',
      '--name-only',
      ref,
      '--',
      path,
    ]);
    if (ls.exitCode != 0) {
      stderr.writeln('formats_facts: git ls-tree failed: ${ls.stderr}');
      exit(2);
    }
    for (final p in (ls.stdout as String).split('\n')) {
      if (p.isEmpty || !_counted(p)) continue;
      final show = Process.runSync('git', ['show', '$ref:$p']);
      if (show.exitCode != 0) continue;
      final text = show.stdout as String;
      if (ranges == null) {
        yield text;
      } else {
        final lines = text.split('\n');
        for (final r in ranges) {
          final end = r.$2 < lines.length ? r.$2 : lines.length;
          if (r.$1 <= end) yield lines.sublist(r.$1 - 1, end).join('\n');
        }
      }
    }
  }
}

List<(int, int)> _ranges(String s) => [
  for (final part in s.split(','))
    if (part.contains('-'))
      (int.parse(part.split('-')[0]), int.parse(part.split('-')[1]))
    else
      (int.parse(part), int.parse(part)),
];

Iterable<String> _readTree(List<String> paths) sync* {
  for (final p in paths) {
    if (FileSystemEntity.isDirectorySync(p)) {
      final files =
          Directory(p)
              .listSync(recursive: true)
              .whereType<File>()
              .where((f) => _counted(f.path))
              .toList()
            ..sort((a, b) => a.path.compareTo(b.path));
      for (final f in files) {
        yield f.readAsStringSync();
      }
    } else if (File(p).existsSync()) {
      if (_counted(p)) yield File(p).readAsStringSync();
    } else {
      stderr.writeln('formats_facts: no such file or directory: $p');
      exit(2);
    }
  }
}
