import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

import 'src/commands/cat_command.dart';
import 'src/commands/catalog_command.dart';
import 'src/commands/convert_command.dart';
import 'src/commands/cook_command.dart';
import 'src/commands/extract_command.dart';
import 'src/commands/game_command.dart';
import 'src/commands/info_command.dart';
import 'src/commands/json_command.dart';
import 'src/commands/ls_command.dart';
import 'src/commands/mods_command.dart';
import 'src/commands/self_update_command.dart';
import 'src/commands/setup_command.dart';
import 'src/commands/shaders_command.dart';
import 'src/commands/slice_command.dart';
import 'src/commands/verify_command.dart';

CommandRunner<int> buildRunner({
  required StringSink out,
  required void Function(List<int>) writeBytes,
}) =>
    CommandRunner<int>(
        'mcsm',
        'Inspect, verify and catalog Minecraft: Story Mode (Telltale) data.',
      )
      ..argParser.addOption(
        'season',
        allowed: [for (final p in gameProfiles()) p.season],
        help:
            'The install\'s season, one of the declared seasons (default: '
            'the season whose exe the install has). Picks the type registry.',
      )
      ..addCommand(InfoCommand(out))
      ..addCommand(LsCommand(out))
      ..addCommand(CatCommand(out, writeBytes))
      ..addCommand(ExtractCommand(out))
      ..addCommand(VerifyCommand(out))
      ..addCommand(CatalogCommand(out))
      ..addCommand(JsonCommand(out))
      ..addCommand(ConvertCommand(out))
      ..addCommand(SliceCommand(out))
      ..addCommand(CookCommand(out))
      ..addCommand(ShadersCommand(out))
      ..addCommand(SetupCommand(out))
      ..addCommand(ModsCommand(out))
      ..addCommand(SelfUpdateCommand(out))
      // The game tree's maker runs the slice and cook commands of a runner
      // of its own.
      ..addCommand(
        GameCommand(
          out,
          (args) async =>
              await buildRunner(out: out, writeBytes: writeBytes).run(args) ??
              0,
        ),
      );
