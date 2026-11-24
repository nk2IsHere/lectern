import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../store/store.dart';

/// `mcsm store add|make|check|stats`: the game tree's store, each content
/// once and an episode's map from its paths to contents
/// (docs/superpowers/specs/2026-11-25-game-tree.md).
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
  }
  final StringSink out;
  @override
  final name = 'store';
  @override
  final description =
      "The game tree's store: add a slice as an episode, make an episode's "
      'tree, check, stats.';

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
