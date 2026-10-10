import 'package:args/command_runner.dart';

import 'src/commands/cat_command.dart';
import 'src/commands/catalog_command.dart';
import 'src/commands/convert_command.dart';
import 'src/commands/slice_command.dart';
import 'src/commands/extract_command.dart';
import 'src/commands/info_command.dart';
import 'src/commands/json_command.dart';
import 'src/commands/ls_command.dart';
import 'src/commands/verify_command.dart';

CommandRunner<int> buildRunner({
  required StringSink out,
  required void Function(List<int>) writeBytes,
}) =>
    CommandRunner<int>(
        'mcsm',
        'Inspect, verify and catalog Minecraft: Story Mode (Telltale) data.',
      )
      ..addCommand(InfoCommand(out))
      ..addCommand(LsCommand(out))
      ..addCommand(CatCommand(out, writeBytes))
      ..addCommand(ExtractCommand(out))
      ..addCommand(VerifyCommand(out))
      ..addCommand(CatalogCommand(out))
      ..addCommand(JsonCommand(out))
      ..addCommand(ConvertCommand(out))
      ..addCommand(SliceCommand(out));
