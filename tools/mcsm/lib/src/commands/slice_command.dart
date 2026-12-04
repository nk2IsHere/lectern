import 'dart:io';

import 'package:args/command_runner.dart';

import '../slice/episode_profile.dart';
import '../slice/shader_bundle.dart';
import '../slice/slice_job.dart';
import '../util.dart';
import 'impellerc.dart';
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
            'textures = each texture\'s PNGs, sidecar and KTX2 file; '
            'logic = what a headless session reads (texture sidecars without texels; no probes, Enlighten or shaders); '
            'shaders = S2\'s shaders/ and its bundles, with the meshes and materials that choose its programs (for a slice of its own, whose shaders/ then replaces a game folder\'s); '
            'materials = S2\'s meshes and materials-only glTFs with their glTF materials, and the custom surfaces in surfaces/; '
            'preload = the records of the preload packages of its scenes and dialogs (json/preloadpackagerts, json/preloadpackagertd), the source of cook --schedule.',
      )
      ..addOption(
        'jesse',
        allowed: ['male', 'female'],
        defaultsTo: 'male',
        help: "Jesse's voice (PlayerChoice): male enables the JesseMale sets.",
      )
      ..addFlag(
        'shader-bundle',
        defaultsTo: true,
        help:
            "S2: build the shaders/ bundles with the patched engine's impellerc (\$PRISMARINE_IMPELLERC).",
      )
      ..addOption(
        'jobs',
        help:
            'impellerc processes run at once for the shader bundle '
            '(default: MCSM_SHADER_JOBS, else one per logical processor).',
      )
      ..addOption(
        'into',
        allowed: ['archive', 'folder'],
        help:
            "The slice's form: archive writes its files into "
            '<out>/slices/<name>/<name>.zip, folder writes them as files. The '
            'default is archive, and folder with --only.',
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
    final r = runSlice(
      installDir: dir,
      season: inst.profile,
      scene: rest.length < 2 ? null : rest[1],
      outRoot: root,
      language: argResults!['language'] as String,
      episodeSet: episode,
      jesse: JesseVoice.values.byName(argResults!['jesse'] as String),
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
    );
    out.writeln(
      '${r.converted} converted, ${r.failed} failed, ${r.unresolved} unresolved, '
      '${r.clipGaps} clip gaps (audit.json) -> ${r.dir}',
    );
    var failed = r.failed;
    try {
      failed += await _bundle(r);
    } on Object {
      r.archive?.abort();
      rethrow;
    }
    r.archive?.finish();
    return failed == 0 ? 0 : 1;
  }

  /// Builds the bundles of the slice's shaders. Returns the count of
  /// failures.
  Future<int> _bundle(SliceResult r) async {
    var failed = 0;
    if (Directory('${r.dir}/shaders').existsSync() &&
        argResults!['shader-bundle'] as bool) {
      final imp = mcsmImpellerc();
      if (imp == null) {
        out.writeln(
          "shaders: no patched engine's impellerc (PRISMARINE_IMPELLERC)",
        );
        failed++;
      } else {
        final b = await buildEffectShaderBundle(
          r.dir,
          impellerc: imp,
          cacheDir: defaultShaderCache(),
          jobs: int.tryParse(argResults!['jobs'] as String? ?? ''),
        );
        out.writeln(
          'shaders: ${b.bundled} bundled (bytes per backend ${b.bytes}), '
          '${b.failed.length} failed',
        );
        failed += b.failed.length;
        final left = File('${r.dir}/shaders/not_native.txt');
        if (left.existsSync()) {
          final n = left.readAsLinesSync().length;
          if (n > 0) out.writeln('shaders: $n not native yet (${left.path})');
        }
      }
    }
    return failed;
  }
}
