// The pin of prismarine in this repository: the pubspecs depend on it by git
// at one commit, under a URL that each computer maps to a real repository
// with git's url.<source>.insteadOf.
//
//   dart tools/pin.dart [show]          the URL, the pin, its source, the checkout in use
//   dart tools/pin.dart <commit>        pins it everywhere, then resolves every root
//   dart tools/pin.dart check           fails unless the pin is in main of its source and resolved
//   dart tools/pin.dart link <checkout> resolves prismarine from a local checkout
//   dart tools/pin.dart unlink          removes the override files of link
//   dart tools/pin.dart checkout | url | sha | source
//   dart tools/pin.dart map <source>    maps the URL to <source> in the global git config
//
// It imports no package, so it runs before the packages are resolved.
import 'dart:io';

const _marker = 'Written by dart tools/pin.dart link';

void main(List<String> args) {
  final root = File(Platform.script.toFilePath()).parent.parent.path;
  final t = _Tree(root);
  switch (args) {
    case [] || ['show']:
      stdout.writeln('url      ${t.url}');
      stdout.writeln('pin      ${t.sha}');
      stdout.writeln(
        'source   ${t.source ?? 'none (dart tools/pin.dart map <source>)'}',
      );
      stdout.writeln('checkout ${t.checkout ?? 'not resolved (dart pub get)'}');
      if (t.linked.isNotEmpty) {
        stdout.writeln('linked   ${t.linked.join(', ')}');
      }
    case ['url']:
      stdout.writeln(t.url);
    case ['sha']:
      stdout.writeln(t.sha);
    case ['source']:
      if (t.source case final s?) stdout.writeln(s);
    case ['checkout']:
      stdout.writeln(
        t.checkout ?? _stop('no resolved prismarine; run dart pub get'),
      );
    case ['map', final source]:
      _git(['config', '--global', 'url.$source.insteadOf', t.url]);
      stdout.writeln('${t.url} maps to $source');
    case ['check']:
      t.check();
    case ['link', final checkout]:
      t.link(Directory(checkout).absolute.path);
    case ['unlink']:
      t.unlink();
    case [final commit] when RegExp(r'^[0-9a-f]{7,40}$').hasMatch(commit):
      t.pin(commit);
    default:
      _stop(
        'usage: dart tools/pin.dart [show|<commit>|check|link <checkout>|unlink|checkout|url|sha|source|map <source>]',
      );
  }
}

class _Tree {
  _Tree(this.root) {
    final files = _git(['-C', root, 'ls-files', '*pubspec.yaml']);
    final dep = RegExp(
      r'^  prismarine_\w+:\s*\n\s+git:\s*\n\s+url:\s*(\S+)',
      multiLine: true,
    );
    url =
        files
            .map((f) => dep.firstMatch(File('$root/$f').readAsStringSync())?[1])
            .nonNulls
            .firstOrNull ??
        _stop('no pubspec depends on a prismarine package by git');
    pubspecs = [
      for (final f in files)
        if (File('$root/$f').readAsStringSync().contains('url: $url')) f,
    ];
  }

  final String root;
  late final String url;
  late final List<String> pubspecs;

  RegExp get _pubRef => RegExp(
    '(url: ${RegExp.escape(url)}\\n\\s+path: [^\\n]+\\n\\s+ref: )([0-9a-f]{40})',
  );

  String get sha {
    final pins = {
      for (final f in pubspecs)
        ..._pubRef.allMatches(_read(f)).map((m) => m[2]!),
    };
    if (pins.length != 1) {
      _stop('the files pin ${pins.length} commits: ${pins.join(', ')}');
    }
    return pins.single;
  }

  /// The root and each pinned pubspec's folder that is not a workspace
  /// member: the folders that resolve their packages on their own.
  List<String> get roots => {
    if (File('$root/pubspec.yaml').existsSync()) '.',
    for (final f in pubspecs)
      if (!_read(
        f,
      ).contains(RegExp(r'^resolution: workspace$', multiLine: true)))
        _dir(f),
  }.toList();

  String? get source {
    for (final line in _git([
      'config',
      '--get-regexp',
      r'^url\..*\.insteadof$',
    ], check: false)) {
      final p = line.split(' ');
      if (p.length == 2 && p[1] == url) {
        return p[0].substring(4, p[0].length - '.insteadof'.length);
      }
    }
    return null;
  }

  List<String> get linked => [
    for (final d in roots)
      if (File('$root/${_over(d)}').existsSync() &&
          _read(_over(d)).contains(_marker))
        _over(d),
  ];

  /// The prismarine folder that pub resolved the root to: the pinned one in
  /// the pub cache, or a linked checkout.
  String? get checkout {
    final cfg = File('$root/.dart_tool/package_config.json');
    if (!cfg.existsSync()) return null;
    final m = RegExp(
      r'"rootUri": "(file://[^"]*)/packages/prismarine_\w+/?"',
    ).firstMatch(cfg.readAsStringSync());
    if (m == null) return null;
    final dir = Uri.parse(m[1]!).toFilePath();
    return File('$dir/third_party/flutter_engine/RELEASE').existsSync()
        ? dir
        : null;
  }

  void pin(String commit) {
    final s = source;
    var full = commit;
    if (s != null && Directory(s).existsSync()) {
      full = _git([
        '-C',
        s,
        'rev-parse',
        '--verify',
        '$commit^{commit}',
      ]).single;
    } else if (commit.length != 40) {
      _stop('a short commit needs a local source; give all 40 digits');
    }
    for (final f in pubspecs) {
      File('$root/$f').writeAsStringSync(
        _read(f).replaceAllMapped(_pubRef, (m) => '${m[1]}$full'),
      );
    }
    stdout.writeln('pinned ${full.substring(0, 12)}');
    for (final d in roots) {
      final flutter = File(
        '$root/$d/pubspec.yaml',
      ).readAsStringSync().contains('sdk: flutter');
      _runOrStop(flutter ? 'flutter' : 'dart', ['pub', 'get'], '$root/$d');
      stdout.writeln('resolved $d');
    }
  }

  void check() {
    final pin = sha;
    final s =
        source ??
        _stop('no source for $url here; dart tools/pin.dart map <source>');
    var git = s;
    Directory? tmp;
    if (!Directory(s).existsSync()) {
      // A remote source is read through a bare clone without blobs.
      tmp = Directory.systemTemp.createTempSync('pin');
      _git(['clone', '-q', '--bare', '--filter=blob:none', s, tmp.path]);
      git = tmp.path;
    }
    try {
      if (Process.runSync('git', [
            '-C',
            git,
            'cat-file',
            '-e',
            '$pin^{commit}',
          ]).exitCode !=
          0) {
        _stop('the pin $pin is not a commit of $s');
      }
      if (Process.runSync('git', [
            '-C',
            git,
            'merge-base',
            '--is-ancestor',
            pin,
            'refs/heads/main',
          ]).exitCode !=
          0) {
        _stop(
          'the pin $pin is not in the main branch of $s; land it in prismarine first',
        );
      }
    } finally {
      tmp?.deleteSync(recursive: true);
    }
    if (linked.isNotEmpty) {
      _stop(
        '${linked.first} points to a local checkout; dart tools/pin.dart unlink',
      );
    }
    final cfg = File('$root/.dart_tool/package_config.json');
    // Pub keeps a git dependency in a folder whose name ends in the commit.
    if (!cfg.existsSync() || !cfg.readAsStringSync().contains('-$pin/')) {
      _stop('the packages are not resolved to the pin $pin; run dart pub get');
    }
    stdout.writeln('the pin $pin is in main of $s and resolved');
  }

  void link(String checkout) {
    if (!File('$checkout/third_party/flutter_engine/RELEASE').existsSync()) {
      _stop('$checkout is not a prismarine checkout');
    }
    final packages = [
      for (final d in Directory('$checkout/packages').listSync())
        if (d is Directory && File('${d.path}/pubspec.yaml').existsSync())
          d.path,
    ]..sort();
    for (final d in roots) {
      final own = File('$root/$d/pubspec.yaml').readAsStringSync();
      final b = StringBuffer()
        ..writeln('# $_marker. Remove with dart tools/pin.dart unlink.')
        ..writeln('dependency_overrides:');
      for (final p in packages) {
        // An override of a Flutter package would make a pure-Dart root a
        // Flutter one.
        if (!own.contains('sdk: flutter') &&
            File(
              '$p/pubspec.yaml',
            ).readAsStringSync().contains('sdk: flutter')) {
          continue;
        }
        b.writeln('  ${p.split('/').last}:\n    path: $p');
      }
      for (final t in ['lint', 'profiler']) {
        if (Directory('$checkout/tools/$t').existsSync()) {
          b.writeln('  prismarine_$t:\n    path: $checkout/tools/$t');
        }
      }
      // The file replaces the pubspec's own overrides, which are copied. A
      // flutter_gpu override takes the checkout's flutter_gpu.
      final overrides = RegExp(
        r'^dependency_overrides:\n((?:(?:  .*|\s*)\n)*)',
        multiLine: true,
      ).firstMatch(own)?[1];
      for (final e in RegExp(
        r'^  (\w+):\n((?:    .*\n)*)',
        multiLine: true,
      ).allMatches(overrides ?? '')) {
        b.write(
          e[1] == 'flutter_gpu'
              ? '  flutter_gpu:\n    path: $checkout/third_party/flutter_gpu\n'
              : '  ${e[1]}:\n${e[2]}',
        );
      }
      File('$root/${_over(d)}').writeAsStringSync('$b');
      stdout.writeln('wrote ${_over(d)}');
    }
    stdout.writeln(
      'Run dart tools/pin.dart unlink and resolve again before a commit.',
    );
  }

  void unlink() {
    for (final f in linked) {
      File('$root/$f').deleteSync();
      stdout.writeln('removed $f');
    }
  }

  String _read(String f) => File('$root/$f').readAsStringSync();
  static String _over(String d) =>
      d == '.' ? 'pubspec_overrides.yaml' : '$d/pubspec_overrides.yaml';
  static String _dir(String f) =>
      f.contains('/') ? f.substring(0, f.lastIndexOf('/')) : '.';
}

List<String> _git(List<String> args, {bool check = true}) {
  final r = Process.runSync('git', args);
  if (check && r.exitCode != 0) {
    _stop('git ${args.join(' ')} failed: ${r.stderr}');
  }
  return [
    for (final l in '${r.stdout}'.split('\n'))
      if (l.trim().isNotEmpty) l.trim(),
  ];
}

void _runOrStop(String exe, List<String> args, String dir) {
  final r = Process.runSync(
    exe,
    args,
    workingDirectory: dir,
    runInShell: Platform.isWindows,
  );
  if (r.exitCode != 0) {
    _stop('$exe ${args.join(' ')} failed in $dir:\n${r.stdout}${r.stderr}');
  }
}

Never _stop(String message) {
  stderr.writeln('pin: $message');
  exit(1);
}
