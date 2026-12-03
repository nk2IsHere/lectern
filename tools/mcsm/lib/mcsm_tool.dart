import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

import 'src/commands/cat_command.dart';
import 'src/commands/catalog_command.dart';
import 'src/commands/convert_command.dart';
import 'src/commands/cook_command.dart';
import 'src/commands/extract_command.dart';
import 'src/commands/game_command.dart';
import 'src/commands/info_command.dart';
import 'src/commands/json_command.dart';
import 'src/commands/ls_command.dart';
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
        allowed: [for (final p in GameProfile.all) p.season],
        help:
            'The install\'s season (default: detected from its exe, '
            'GameApp.exe or Minecraft2.exe). Picks the type registry.',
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
