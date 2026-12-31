// The start of the mods that are programs of their own. Each is compiled alone
// for this computer and runs as an isolate group of Lectern's process.
import 'dart:async';
import 'dart:io';

import 'package:lectern_mod/host.dart'
    show ModFolders, ModLog, Player, PlayerHost, modApi;
import 'package:mcsm_game/mcsm_game.dart' show GameExtensions;
import 'package:mcsm_look/mcsm_look.dart' show FrameLooks;
import 'package:mcsm_look_scene/mcsm_look_scene.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:prismarine_programs/compile.dart';
import 'package:prismarine_programs/host.dart';

import '../player_programs.dart' show PlayerPrograms, RunningProgram;
import 'half_float_image.dart';
import 'mod_player.dart';
import 'running_mods.dart';
import 'window_display.dart';

/// The compiled mods of this run.
abstract final class ModPrograms {
  /// The file of a mod that `mcsm mods build` makes.
  static const file = 'program.dill';

  /// The compiled mods that come with Lectern, in the order of their start.
  static const shipped = ['hdr', 'vibrant'];

  /// The mods that run in this isolate, by id. The other isolates of a session
  /// get them at their start.
  static final running = <String, RunningMod>{};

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

  /// The folders of the mod [id], whose files are in [folder].
  static ModFolders foldersOf(String id, String folder) =>
      ModFolders(own: folder, data: mcsmPath(id), cache: mcsmPath('cache'));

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

  /// Makes the part beside the game of a mod whose code is in Lectern still, in
  /// this isolate and without a program. Its files are in [folder]. While the
  /// program of the mod runs this form is away, and [game] registers its part of
  /// the game after that.
  static void registerInside(
    String id,
    Player Function() player, {
    required String folder,
    required void Function(String line) log,
    void Function()? game,
  }) {
    ModPlayer make() => ModPlayer(
      id,
      (orders) => PlayerHost.direct(
        player,
        orders,
        folders: foldersOf(id, folder),
        log: ModLog(id, log).add,
      ),
      folder: folder,
      window: WindowDisplay.shared,
      log: log,
    );
    _inside[id] = _Inside(make, game)..register();
  }

  /// The mods whose code is in Lectern, by id.
  static final _inside = <String, _Inside>{};

  static Future<RunningMod> _start(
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
    final mod = _mod(id, program, foldersOf(id, folder));
    if (mod.hasPlayer) await _join(mod, program.handle, log);
    return mod;
  }

  // Nobody waits for a frame of a run that draws into files, whose looks may do
  // slow work at once.
  static RunningMod _mod(String id, Program program, ModFolders folders) =>
      RunningMod(
        id,
        program.handle,
        folders,
        lookLimit: FrameOutputs.offscreen ? 0 : 250,
      );

  static Future<Program> _run(
    String id,
    File library,
    void Function(String line) log,
  ) => Program.start(library, api: modApi, onLog: ModLog(id, log).add);

  /// Compiles the program [kernel] of the mod [m] and starts it. The caller has
  /// the player's word for this very file ([PlayerPrograms]), or it is a mod of
  /// Lectern.
  static Future<RunningProgram> runTrusted(
    PlayerMod m,
    File kernel, {
    required void Function(String line) log,
  }) async {
    if (ProgramSupport.current.refusal case final reason?) {
      throw ProgramException(reason);
    }
    // The id is the name of its shaders, its look and its pages.
    if (running.containsKey(m.id)) {
      throw ProgramException('Another mod with the id ${m.id} runs.');
    }
    final program = await _run(m.id, await _library(kernel), log);
    try {
      if (Directory('${m.dir}/shaders').existsSync()) {
        await FramePrograms.addMod(m.id, '${m.dir}/shaders');
      }
      final mod = _mod(
        m.id,
        program,
        m.shipped
            ? foldersOf(m.id, m.dir)
            : ModFolders(
                own: m.dir,
                data: '${PlayerMods.root}/${PlayerMods.dataFolder}/${m.id}',
                cache: mcsmPath('cache/mods/${m.id}'),
              ),
      );
      _inside[m.id]?.leave();
      final player = mod.hasPlayer
          ? await _join(mod, program.handle, log)
          : null;
      running[m.id] = mod
        ..registerLook()
        ..registerGame();
      return _Trusted(m.id, program, player);
    } on Object {
      unawaited(program.stop());
      _inside[m.id]?.register();
      rethrow;
    }
  }

  /// The player's render options [prefs] for the renderers. A mod that has a look
  /// and no settings to choose it draws while it runs, the one started last
  /// before the others.
  static Map<String, String> renderPrefs(Map<String, String> prefs) {
    for (final mod in running.values.toList().reversed) {
      if (mod.hasLookAlone) return {...prefs, FrameLooks.key: mod.id};
    }
    return prefs;
  }

  /// Makes the part [Player] of [mod] in this isolate and registers it.
  static Future<ModPlayer> _join(
    RunningMod mod,
    ProgramHandle program,
    void Function(String line) log,
  ) async {
    final id = mod.id, folder = mod.folders.own;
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
        program,
        orders,
        folders: mod.folders,
        log: ModLog(id, log).add,
      ),
      folder: folder,
      window: WindowDisplay.shared,
      screens: screens,
      log: log,
    );
    ModBrightMask.makeImage = halfFloatImage;
    if (Platform.environment['MCSM_HDR_PROBE'] != null) {
      ModBrightMask.onShown = player.window.probe;
    }
    if (player.drawsLast) FrameOutputs.register(player);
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

/// A mod whose code is in Lectern, in the isolate of the player.
final class _Inside {
  _Inside(this._make, this._game);
  final ModPlayer Function() _make;
  final void Function()? _game;
  ModPlayer? _player;

  void register() {
    if (_player != null) return;
    UiSettingsExtensions.register(_player = _make());
    _game?.call();
  }

  void leave() {
    _player?.leave();
    _player = null;
  }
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
    ModPrograms.running.remove(_id);
    FrameLooks.unregister(_id);
    FramePrograms.modFolders.remove(_id);
    GameExtensions.unregister(_id);
    ModPrograms._inside[_id]?.register();
    await _program.stop();
  }
}
