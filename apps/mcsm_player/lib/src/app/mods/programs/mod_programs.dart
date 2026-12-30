// The start of the mods that are programs of their own. Each is compiled alone
// for this computer and runs as an isolate group of Lectern's process.
import 'dart:async';
import 'dart:io';

import 'package:lectern_mod/host.dart' show PlayerHost, modApi, playerPart;
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_programs/compile.dart';
import 'package:prismarine_programs/host.dart';

import '../player_programs.dart' show PlayerPrograms, RunningProgram;
import 'half_float_image.dart';
import 'mod_player.dart';
import 'window_display.dart';

/// The compiled mods of this run.
abstract final class ModPrograms {
  /// The file of a mod that `mcsm mods build` makes.
  static const file = 'program.dill';

  /// The mods that run, by id.
  static final running = <String, ModPlayer>{};

  /// The reason why a mod does not run, by its id.
  static final problems = <String, String>{};

  /// The folder of the compiled mod [id], or null when the game folder has no
  /// pointer to it.
  ///
  /// Only the mods that come with Lectern count. The folder has to be the one
  /// in Lectern's own `mods/`, whatever the pointer says.
  static String? folderOf(String id, {String? game, String? root}) {
    final own = root ?? mcsmRoot();
    if (own == null) return null;
    final folder = SliceOverlays.pointedFolder('${game ?? gameDir()}/$id.yml');
    if (folder == null) return null;
    try {
      final there = Directory(folder).resolveSymbolicLinksSync();
      final mine = Directory('$own/mods/$id').resolveSymbolicLinksSync();
      if (there == mine) return slashed(folder);
    } on FileSystemException {
      // A folder that is gone.
    }
    return null;
  }

  /// Starts the compiled mod [id] in the player's isolate and registers it with
  /// the settings and the renderer. Returns false when it does not run, with a
  /// line in [log]. Call it before the first frame's programs load.
  static Future<bool> start(
    String id, {
    required void Function(String line) log,
  }) async {
    final folder = folderOf(id);
    if (folder == null) return false;
    try {
      final clock = Stopwatch()..start();
      running[id] = await _start(id, folder, log);
      log('mod $id: started in ${clock.elapsedMilliseconds} ms');
      return true;
    } on ProgramException catch (e) {
      problems[id] = e.reason;
    } on CompileException catch (e) {
      problems[id] = e.reason;
    }
    log('mod $id: not started. ${problems[id]}');
    return false;
  }

  static Future<ModPlayer> _start(
    String id,
    String folder,
    void Function(String line) log,
  ) async {
    if (ProgramSupport.current.refusal case final reason?) {
      throw ProgramException(reason);
    }
    final kernel = File('$folder/$file');
    if (!kernel.existsSync()) {
      throw ProgramException(
        '$folder has no $file. Run mcsm mods build $folder.',
      );
    }
    final wants = SliceOverlays.metadataOf(folder)?['program'];
    if (wants is Map && wants['api'] != modApi) {
      throw ProgramException(
        'It is made for interface ${wants['api']} and Lectern has $modApi.',
      );
    }
    final program = await _run(id, await _library(kernel), log);
    if (Directory('$folder/shaders').existsSync()) {
      FramePrograms.modFolders[id] = '$folder/shaders';
    }
    return _join(id, folder, program, log);
  }

  static Future<Program> _run(
    String id,
    File library,
    void Function(String line) log,
  ) => Program.start(
    library,
    api: modApi,
    onLog: (text) => log('mod $id: $text'),
  );

  /// Compiles the program [kernel] of the player's mod [m] and starts it. The
  /// caller has the player's word for this very file ([PlayerPrograms]).
  static Future<RunningProgram> runTrusted(
    PlayerMod m,
    File kernel, {
    required void Function(String line) log,
  }) async {
    if (ProgramSupport.current.refusal case final reason?) {
      throw ProgramException(reason);
    }
    final program = await _run(m.id, await _library(kernel), log);
    try {
      if (Directory('${m.dir}/shaders').existsSync()) {
        await FramePrograms.addMod(m.id, '${m.dir}/shaders');
      }
      return _Trusted(
        m.id,
        program,
        program.handle.parts.contains(playerPart)
            ? await _join(m.id, m.dir, program, log)
            : null,
      );
    } on Object {
      unawaited(program.stop());
      rethrow;
    }
  }

  /// Makes the part [Player] of [program] in this isolate and registers it.
  static Future<ModPlayer> _join(
    String id,
    String folder,
    Program program,
    void Function(String line) log,
  ) async {
    final screens = Directory('$folder/screens').existsSync()
        ? await ModScreens.load([_files(id, folder)])
        : null;
    for (final MapEntry(:key, :value)
        in (screens?.problems ?? const <String, String>{}).entries) {
      log('mod $id: $key: $value');
    }
    final player = ModPlayer(
      id,
      (orders) => PlayerHost.join(
        program.handle,
        orders,
        log: (text) => log('mod $id: $text'),
      ),
      window: (mod) => WindowDisplay(
        offscreen: FrameOutputs.offscreen,
        capturePeak: double.tryParse(
          Platform.environment['MCSM_HDR_CAPTURE'] ?? '',
        ),
        onDisplay: mod.displayChanged,
        onShown: mod.refresh,
      ),
      screens: screens,
    );
    ModBrightMask.makeImage = halfFloatImage;
    if (Platform.environment['MCSM_HDR_PROBE'] != null) {
      ModBrightMask.onShown = player.window.probe;
    }
    FrameOutputs.register(player);
    UiSettingsExtensions.register(player);
    return player;
  }

  /// The library of [kernel], from the release, from the data folder or
  /// compiled into it now.
  static Future<File> _library(File kernel) async {
    if (mcsmRoot() case final root?) {
      final shipped = ShippedPrograms.of(root, kernel);
      if (shipped.existsSync()) return shipped;
    }
    final compiler = EngineTools.find()?.genSnapshot;
    if (compiler == null) {
      throw ProgramException('Lectern has no compiler for it.');
    }
    return ProgramCompiler(
      genSnapshot: compiler,
      cache: Directory(mcsmPath(ShippedPrograms.folder)),
    ).compile(kernel);
  }

  static ModFiles _files(String id, String folder) => ModFiles(
    id,
    file: (path) {
      final f = File('$folder/$path');
      return f.existsSync() ? f : null;
    },
    list: (sub) => [
      for (final e in Directory('$folder/$sub').listSync())
        if (e is File) e.uri.pathSegments.last,
    ],
  );
}

/// A program of a mod of the player.
final class _Trusted implements RunningProgram {
  _Trusted(this._id, this._program, this._player);

  final String _id;
  final Program _program;
  final ModPlayer? _player;

  @override
  set onEnd(void Function(String reason) told) => _player?.onEnd = told;

  @override
  String? get endReason =>
      _player?.endReason ??
      (_program.handle.isEnded ? 'Lectern ended it.' : null);

  @override
  Future<void> stop() async {
    _player?.leave();
    FramePrograms.modFolders.remove(_id);
    await _program.stop();
  }
}
