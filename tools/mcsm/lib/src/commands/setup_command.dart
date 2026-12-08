import 'package:args/command_runner.dart';

import '../setup/setup_ui.dart';
import 'info_command.dart';

/// `setup` runs the steps of the player's setup that read an install.
class SetupCommand extends Command<int> {
  SetupCommand(StringSink out) {
    addSubcommand(_SetupUiCommand(out));
  }
  @override
  final name = 'setup';
  @override
  final description = "The steps of the player's setup that read an install.";
}

/// `setup ui` writes the menu's files of an install: the fonts, the
/// textures, the sounds and the records of its texts.
class _SetupUiCommand extends Command<int> {
  _SetupUiCommand(this.out) {
    argParser
      ..addOption('out', help: 'The folder to write, such as <data>/setup/ui.')
      ..addMultiOption(
        'fonts',
        help:
            'The fonts to write, by their names without `.font` (default: '
            'every font).',
      )
      ..addFlag(
        'audio',
        help: "Also convert the sound banks of the install's main menu.",
      )
      ..addFlag(
        'menu',
        help:
            "Also write the records that the main menu's texts, saves and "
            'prefs are read from.',
      )
      ..addMultiOption(
        'textures',
        help: 'The textures to write, by their names without `.d3dtx`.',
      );
  }
  final StringSink out;
  @override
  final name = 'ui';
  @override
  final description =
      "Write the fonts and the textures of the setup's look from an install.";

  @override
  Future<int> run() async {
    final dir =
        argResults!['out'] as String? ??
        (throw UsageException('missing --out', usage));
    final textures = argResults!['textures'] as List<String>;
    final missing = await writeSetupUi(
      openInstall(this),
      dir,
      textures: textures,
      fonts: argResults!['fonts'] as List<String>,
      audio: argResults!['audio'] as bool,
      menu: argResults!['menu'] as bool,
      log: out.writeln,
    );
    out.writeln(
      'setup ui: wrote $dir, ${textures.length - missing.length} of '
      '${textures.length} textures',
    );
    return 0;
  }
}
