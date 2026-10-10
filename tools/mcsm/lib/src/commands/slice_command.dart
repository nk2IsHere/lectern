import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';

import '../episode_profile.dart';
import '../slice_job.dart';
import '../util.dart';
import 'info_command.dart';

class SliceCommand extends Command<int> {
  SliceCommand(this.out) {
    argParser
      ..addOption(
        'out',
        help:
            'Output root (default: \$MCSM_DATA/converted/<season>); writes <out>/slices/<scene>/.',
      )
      ..addOption('language', defaultsTo: 'english')
      ..addOption(
        'episode',
        help:
            'Episode resource set to mount (e.g. Minecraft101). Default: the episode holding the scene; none for menu scenes.',
      )
      ..addOption(
        'jesse',
        allowed: ['male', 'female'],
        defaultsTo: 'male',
        help: "Jesse's voice (PlayerChoice): male enables the JesseMale sets.",
      );
  }
  final StringSink out;
  @override
  final name = 'slice';
  @override
  final description =
      'Convert everything a scene references (rigs, meshes, textures, clips, records) into a self-contained slice with a manifest.';
  @override
  String get invocation => 'mcsm slice <install-dir> <scene>';

  @override
  Future<int> run() async {
    final dir = installArg(this);
    final rest = argResults!.rest;
    if (rest.length < 2) throw UsageException('missing <scene>', usage);
    final inst = GameInstall.open(dir);
    final root =
        argResults!['out'] as String? ??
        (defaultOutDir() == null
            ? null
            : '${defaultOutDir()}/converted/${inst.profile.season}');
    if (root == null) {
      throw UsageException(
        '--out is required when \$MCSM_DATA is not set',
        usage,
      );
    }
    final r = runSlice(
      installDir: dir,
      scene: rest[1],
      outRoot: root,
      language: argResults!['language'] as String,
      episodeSet: argResults!['episode'] as String?,
      jesse: JesseVoice.values.byName(argResults!['jesse'] as String),
    );
    out.writeln(
      '${r.converted} converted, ${r.failed} failed, ${r.unresolved} unresolved -> ${r.dir}',
    );
    return r.failed == 0 ? 0 : 1;
  }
}
