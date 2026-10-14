import 'package:args/command_runner.dart';
import 'package:telltale/telltale.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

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
            'Episode resource set to mount (e.g. Minecraft101). Default: the episode holding the scene; none for menu scenes. '
            'Without <scene>: the whole episode (every 3D scene of its "Script to Scene Map", its UI and logic scenes) into slices/ep<number>/.',
      )
      ..addOption(
        'add-scenes',
        help:
            'Comma-separated scenes the game adds (SceneAdd: logic.scene, ui_*.scene): walked with their scene agents.',
      )
      ..addFlag(
        'views',
        help:
            'Also write unluac views of the scripts (scripts/view/; needs java and <MCSM_DATA>/tools/unluac.jar).',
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
  String get invocation =>
      'mcsm slice <install-dir> <scene> | mcsm slice <install-dir> --episode=<set>';

  @override
  Future<int> run() async {
    final dir = installArg(this);
    final rest = argResults!.rest;
    final episode = argResults!['episode'] as String?;
    if (rest.length < 2 && episode == null) {
      throw UsageException('missing <scene> (or --episode=<set>)', usage);
    }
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
      scene: rest.length < 2 ? null : rest[1],
      outRoot: root,
      language: argResults!['language'] as String,
      episodeSet: episode,
      jesse: JesseVoice.values.byName(argResults!['jesse'] as String),
      addedScenes: [
        for (final n in ((argResults!['add-scenes'] as String?) ?? '').split(
          ',',
        ))
          if (n.trim().isNotEmpty) n.trim(),
      ],
      unluacJar: argResults!['views'] as bool
          ? '${defaultOutDir() ?? mcsmData()}/tools/unluac.jar'
          : null,
    );
    out.writeln(
      '${r.converted} converted, ${r.failed} failed, ${r.unresolved} unresolved, '
      '${r.clipGaps} clip gaps (audit.json) -> ${r.dir}',
    );
    return r.failed == 0 ? 0 : 1;
  }
}
