import 'package:args/command_runner.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show gameDeclarations;

import '../slice/slice_job.dart';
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
            'Episode resource set to mount (e.g. ${gameDeclarations().slices.first.episode ?? ""}). Default: the episode holding the scene; none for menu scenes. '
            'Without <scene>: the whole episode (every 3D scene of its "Script to Scene Map", its UI and logic scenes) into slices/ep<number>/.',
      )
      ..addOption(
        'add-scenes',
        help:
            'Comma-separated scenes the game adds (SceneAdd: logic.scene, ui_*.scene): walked with their scene agents.',
      )
      ..addFlag(
        'views',
        help: 'Also write a decompiled view of each script in scripts/view/.',
      )
      ..addOption(
        'only',
        allowed: [
          'enlighten',
          'textures',
          'logic',
          'shaders',
          'materials',
          'preload',
        ],
        help:
            'Write only this part: enlighten = each 3D scene\'s enlighten/ folder (blobs, manifest, material table) and the bases, for Enlighten checks; '
            'textures = each texture\'s KTX2 file; '
            'logic = what a headless session reads (no probes, Enlighten or shaders); '
            'shaders = S2\'s shaders/, its programs\' keys, with the meshes and materials that choose its programs (for a slice of its own, whose shaders/ then replaces a game folder\'s); '
            'materials = S2\'s meshes and materials-only glTFs with their glTF materials, and the custom surfaces in surfaces/; '
            'preload = the records of the preload packages of its scenes and dialogs (json/preloadpackagerts, json/preloadpackagertd), the source of cook --schedule.',
      )
      ..addOption(
        'oracle-shaders',
        help:
            "Keep S2's translated programs of the slice in <dir>/<slice>/shaders/programs/ for the differential test "
            "against the app's effects; the slice itself keeps only their keys. Default: they are dropped.",
      )
      ..addMultiOption(
        'option',
        help:
            'An option of a declared choice that the slice takes in place of '
            "the choice's default, such as female for the female Jesse. The "
            "slice enables the option's sets (variants.yml).",
      )
      ..addOption(
        'into',
        allowed: ['archive', 'folder'],
        help:
            "The slice's form: archive writes its files into "
            '<out>/slices/<name>/<name>.zip, folder writes them as files. The '
            'default is archive, and folder with --only.',
      );
    argParser
      ..addOption(
        'reuse',
        valueHelp: 'overlay,…',
        help:
            'Take each texture whose source and name are the same from these '
            "overlays of a game folder, as their slices' texture lists beside "
            'this slice give them for the same --commit. Default: every '
            'texture is converted.',
      )
      ..addOption(
        'commit',
        help:
            "The commit of this tool, which the slice's texture list records "
            'for --reuse.',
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
    final inst = openInstall(this);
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
    final only = argResults!['only'] as String?;
    final into =
        argResults!['into'] as String? ?? (only == null ? 'archive' : 'folder');
    if (into == 'archive' && only != null) {
      throw UsageException(
        '--only=$only writes a folder: leave out --into=archive',
        usage,
      );
    }
    final r = await runSlice(
      installDir: dir,
      season: inst.profile,
      scene: rest.length < 2 ? null : rest[1],
      outRoot: root,
      language: argResults!['language'] as String,
      episodeSet: episode,
      options: {...argResults!['option'] as List<String>},
      onlyEnlighten: argResults!['only'] == 'enlighten',
      onlyTextures: argResults!['only'] == 'textures',
      onlyLogic: argResults!['only'] == 'logic',
      onlyShaders: argResults!['only'] == 'shaders',
      onlyMaterials: argResults!['only'] == 'materials',
      onlyPreload: argResults!['only'] == 'preload',
      intoArchive: into == 'archive',
      addedScenes: [
        for (final n in ((argResults!['add-scenes'] as String?) ?? '').split(
          ',',
        ))
          if (n.trim().isNotEmpty) n.trim(),
      ],
      views: argResults!['views'] as bool,
      oracleShaders: argResults!['oracle-shaders'] as String?,
      reuse: (argResults!['reuse'] as String?)?.split(','),
      commit: argResults!['commit'] as String?,
    );
    out.writeln(
      '${r.converted} converted, ${r.failed} failed, ${r.unresolved} unresolved, '
      '${r.clipGaps} clip gaps (audit.json) -> ${r.dir}',
    );
    r.archive?.finish();
    return r.failed == 0 ? 0 : 1;
  }
}
