import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../store/store.dart';
import '../store/store_parts.dart';

/// `mcsm store add|make|check|stats`: the game tree's store, each content
/// once and an episode's map from its paths to contents
/// (the game tree's spec in docs/superpowers/specs).
class StoreCommand extends Command<int> {
  StoreCommand(this.out) {
    argParser.addOption(
      'store',
      help: 'The store (default: \$MCSM_DATA/converted/store).',
    );
    addSubcommand(_Add(this));
    addSubcommand(_Make(this));
    addSubcommand(_Check(this));
    addSubcommand(_Stats(this));
    addSubcommand(_Take(this));
    addSubcommand(_Stale(this));
    addSubcommand(_Prune(this));
  }
  final StringSink out;
  @override
  final name = 'store';
  @override
  final description =
      "The game tree's store: add a slice as an episode, make an episode's "
      'tree, take a refreshed copy in, check, stats.';

  Store get store =>
      Store((argResults!['store'] as String?) ?? mcsmPath('converted/store'));
}

abstract class _Sub extends Command<int> {
  _Sub(this.parentCommand);
  final StoreCommand parentCommand;
  Store get store => parentCommand.store;
  StringSink get out => parentCommand.out;

  String episodeArg(String what) {
    final e = argResults!['as'] as String?;
    if (e == null || !RegExp(r'^s[12]/[\w.-]+$').hasMatch(e)) {
      throw UsageException('$what needs --as=<season>/<episode>', usage);
    }
    return e;
  }
}

class _Add extends _Sub {
  _Add(super.parentCommand) {
    argParser
      ..addOption('as', help: 'The episode, as <season>/<episode>.')
      ..addOption(
        'paths',
        help:
            'A file listing the paths to take (one a line); the rest of '
            'the map is kept.',
      )
      ..addOption(
        'stamp',
        help:
            'The commit whose slicer made the files: stamps the parts '
            'they are in (`unknown` when not known).',
      );
  }
  @override
  final name = 'add';
  @override
  final description = "Take a slice's files in as an episode.";

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length != 1) throw UsageException('add <slice> --as=…', usage);
    final ep = episodeArg('add');
    final list = argResults!['paths'] as String?;
    final only = list == null
        ? null
        : [
            for (final l in File(list).readAsLinesSync())
              if (l.trim().isNotEmpty) l.trim(),
          ];
    final (files, added, bytes) = await store.add(rest.first, ep, only: only);
    if (argResults!['stamp'] case final String c) {
      store.stamp(ep, c, paths: only);
    }
    out.writeln(
      '$ep: $files files, $added objects added '
      '(${(bytes / 1e9).toStringAsFixed(2)} GB)',
    );
    return 0;
  }
}

class _Make extends _Sub {
  _Make(super.parentCommand) {
    argParser.addOption('as', help: 'The episode, as <season>/<episode>.');
  }
  @override
  final name = 'make';
  @override
  final description = "Make an episode's tree from its map (links).";

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    if (rest.length != 1) throw UsageException('make <dir> --as=…', usage);
    final ep = episodeArg('make');
    final counts = store.make(ep, rest.first);
    out.writeln(
      '$ep → ${rest.first}: '
      '${[for (final MapEntry(:key, :value) in counts.entries)
        if (value > 0) '$value ${key.name}'].join(', ')}',
    );
    return 0;
  }
}

class _Check extends _Sub {
  _Check(super.parentCommand) {
    argParser
      ..addOption('as', help: 'The episode whose tree is checked.')
      ..addFlag(
        'contents',
        defaultsTo: true,
        help: "Hash the tree's files (else paths and sizes only).",
      );
  }
  @override
  final name = 'check';
  @override
  final description =
      "Check an episode's tree against its map (`check <dir> --as=…`), or "
      'every object and map (`check`).';

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    final List<String> problems;
    if (rest.isEmpty) {
      problems = await store.checkObjects();
    } else {
      problems = await store.checkTree(
        episodeArg('check'),
        rest.first,
        contents: argResults!['contents'] as bool,
      );
    }
    for (final p in problems.take(50)) {
      out.writeln(p);
    }
    out.writeln(
      problems.isEmpty
          ? 'store check: OK'
          : 'store check: ${problems.length} problems',
    );
    return problems.isEmpty ? 0 : 1;
  }
}

class _Stats extends _Sub {
  _Stats(super.parentCommand);
  @override
  final name = 'stats';
  @override
  final description = "The store's size and each episode's share.";

  @override
  Future<int> run() async {
    String gb(int b) => (b / 1e9).toStringAsFixed(2);
    final s = store.stats();
    var total = 0;
    s.episodes.forEach((ep, v) {
      total += v.$1;
      out.writeln('$ep: ${gb(v.$1)} GB, ${gb(v.$2)} GB its own');
    });
    out.writeln('store: ${gb(s.store)} GB for ${gb(total)} GB of episodes');
    return 0;
  }
}

/// `take <copy> --as=<episode> --replace=<live>`: a refreshed or resliced
/// copy of an episode (an APFS clone the refresh tools wrote into) taken
/// in: its contents added, the episode's tree made from the map and put in
/// [live]'s place, the copy removed.
class _Take extends _Sub {
  _Take(super.parentCommand) {
    argParser
      ..addOption('as', help: 'The episode, as <season>/<episode>.')
      ..addOption('replace', help: "The episode's live tree to replace.")
      ..addOption(
        'stamp',
        help:
            'The commit whose slicer or refresh made the copy: stamps '
            'every part.',
      );
  }
  @override
  final name = 'take';
  @override
  final description =
      "Take a refreshed copy in and put the episode's new tree in place.";

  @override
  Future<int> run() async {
    final rest = argResults!.rest;
    final live = argResults!['replace'] as String?;
    if (rest.length != 1 || live == null) {
      throw UsageException('take <copy> --as=… --replace=<live>', usage);
    }
    final ep = episodeArg('take');
    final (files, added, bytes) = await store.add(rest.first, ep);
    if (argResults!['stamp'] case final String c) store.stamp(ep, c);
    out.writeln(
      '$ep: $files files, $added objects added '
      '(${(bytes / 1e9).toStringAsFixed(2)} GB)',
    );
    final problems = await store.replace(ep, live);
    if (problems.isNotEmpty) {
      problems.take(20).forEach(out.writeln);
      out.writeln('store take: not replaced');
      return 1;
    }
    Directory(rest.first).deleteSync(recursive: true);
    out.writeln('store take: $live replaced');
    return 0;
  }
}

/// `stale --as=<episode> [--repo=<dir>]`: the episode's parts whose slicer
/// code changed since their stamp, with the commits that changed it.
class _Stale extends _Sub {
  _Stale(super.parentCommand) {
    argParser
      ..addOption('as', help: 'The episode, as <season>/<episode>.')
      ..addOption('repo', defaultsTo: '.', help: 'The mcsm checkout.');
  }
  @override
  final name = 'stale';
  @override
  final description =
      "List an episode's parts that changes to the slicer made stale.";

  @override
  Future<int> run() async {
    final ep = episodeArg('stale');
    final stale = await store.stale(ep, argResults!['repo'] as String);
    stale.forEach((part, why) {
      out.writeln(
        '$part: ${why.length == 1 ? why.first : '${why.length} commits, ${why.first}'}',
      );
    });
    out.writeln(
      stale.isEmpty ? '$ep: nothing stale' : '$ep: ${stale.length} parts stale',
    );
    return 0;
  }
}

/// `prune [--apply]`: the objects no map names, listed, and removed with
/// `--apply`.
class _Prune extends _Sub {
  _Prune(super.parentCommand) {
    argParser.addFlag('apply', help: 'Remove them (else only count them).');
  }
  @override
  final name = 'prune';
  @override
  final description = 'Count, or remove, the objects no map names.';

  @override
  Future<int> run() async {
    final apply = argResults!['apply'] as bool;
    final (n, bytes) = store.prune(dryRun: !apply);
    out.writeln(
      '${apply ? 'removed' : 'unnamed'}: $n objects, '
      '${(bytes / 1e9).toStringAsFixed(2)} GB',
    );
    return 0;
  }
}
