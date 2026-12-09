import 'package:args/args.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import '../game/game_declared.dart';
import 'game_command.dart' show addInstallOptions, seasonIds;

/// Adds the options of `mcsm game update` to [p].
void addUpdateOptions(ArgParser p) {
  p
    ..addFlag('check', help: 'Only say what is stale (exit 1 when any).')
    ..addFlag(
      'migrations-only',
      help:
          'Only migrate the overlays below the format and cook their '
          'stale records: no season or episode is made.',
    )
    ..addOption('season', allowed: seasonIds())
    ..addOption('scope', allowed: scopeOption, help: scopeHelp)
    ..addOption(
      'slice',
      help:
          'Only these episodes, separated by commas '
          '(`${gameDeclarations().slices.take(2).map((s) => s.name).join(',')}`).',
    )
    ..addOption(
      'options',
      help:
          'The options whose overlays to make beside each episode where '
          'missing, by their ids separated by commas, such as $_example. '
          'By default the options that the declarations make by default.',
    )
    ..addOption(
      'into',
      allowed: ['archive', 'folder'],
      help:
          'The form of what it makes: archive packs each overlay into its '
          'archives, folder writes files. By default a remade episode '
          'keeps its form and a new season is packed.',
    )
    ..addFlag(
      'balance',
      defaultsTo: true,
      help:
          'Balance each season that episodes were made into once they are '
          'all made, which moves the files most of its episodes share into '
          'the season. A run limited by --slice leaves it to a later run. '
          'On by default.',
    )
    ..addFlag(
      'ask-to-balance',
      help:
          "Before a season's balance, print `<season>: ready to balance` "
          'and wait for the line `balance <season>` on the standard input. '
          'The setup of the player answers once no episode of the season '
          'plays.',
    )
    ..addFlag(
      'balance-only',
      hide: true,
      help:
          'Only balance the season of --season without asking, as the run '
          'of a balance that an update with several runs starts.',
    )
    ..addFlag(
      'new-season',
      hide: true,
      help:
          'Only make the new season of --season from its first episode, as '
          "a run beside the other season's that the update starts.",
    )
    ..addFlag(
      'stage',
      hide: true,
      help:
          'Only slice and cook the episode of --slice into staging, as a run '
          "beside its new season's first episode that the update starts. A "
          'later run takes the staged slice.',
    )
    ..addOption(
      'remove-options',
      help:
          'The optional options whose layers to delete from each episode, '
          'by their ids separated by commas. The default layer and the '
          "episode's base stay as they are.",
    )
    ..addFlag(
      'keep-folded',
      hide: true,
      help:
          'Leave the episodes with options folded at the end, as a run '
          'that the update starts.',
    )
    ..addFlag(
      'stop-with-stdin',
      help:
          'End at once when the standard input closes, as it does when '
          'the program that started the tool ends.',
    )
    ..addOption('out', help: 'The game folder (default: converted/game).')
    ..addOption('repo', help: 'The mcsm checkout (default: found from here).')
    ..addOption(
      'jobs',
      help:
          'How many episodes to migrate or make at once, each in a '
          'process of its own (default: one per processor but one, as '
          'many as the free memory holds). A season follows its episodes.',
    );
  addInstallOptions(p);
}

/// An option and its overlay of the first slice, for the help.
String get _example {
  final d = gameDeclarations();
  final slice = d.slices.first;
  final o = d.optionOverlays(slice).firstOrNull;
  return o == null ? 'an option' : '${o.option.option} for `${o.overlay}`';
}
