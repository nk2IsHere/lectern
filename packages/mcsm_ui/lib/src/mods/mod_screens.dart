// The screens of the player's mods, read from their files when a session
// opens. A screen is a description of widgets as data (rfw) and runs no code.
import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' as ui;

import 'package:mcsm_mod_screens/mcsm_mod_screens.dart';
import 'package:mcsm_paths/mcsm_paths.dart' show GameFile;
import 'package:rfw/formats.dart'
    show ParserException, RemoteWidgetLibrary, parseLibraryFile;
import 'package:rfw/rfw.dart'
    show FullyQualifiedWidgetName, LibraryName, Runtime;

import '../theme/texture_image.dart';
import '../theme/ui_assets.dart' show ReadCount;
import 'mod_library.dart';

/// A mod's files as its screens read them. [file] gives the mod's file of a
/// path such as `pictures/map.png`, null when it is missing, and [list] the
/// file names of a folder of the mod.
final class ModFiles {
  const ModFiles(this.id, {required this.file, required this.list});

  final String id;
  final File? Function(String path) file;
  final List<String> Function(String folder) list;
}

/// One screen of a mod. Its name in the UI model is `<mod>.<file name>`.
final class ModScreen {
  ModScreen(this.name, this.files, RemoteWidgetLibrary library)
    : runtime = Runtime()
        ..update(const LibraryName([coreLibrary]), coreWidgetLibrary)
        ..update(const LibraryName([lecternLibrary]), lecternWidgetLibrary)
        ..update(_library, library);

  final String name;
  final ModFiles files;
  final Runtime runtime;

  static const _library = LibraryName(['screen']);

  /// The widget of [runtime] that the player draws.
  static const root = FullyQualifiedWidgetName(_library, rootWidget);

  /// The reason that the screen draws nothing, null while it draws.
  String? problem;

  /// The screen stands in for one where the game waits for an answer of the
  /// player. It stops when it draws nothing there.
  bool answered = false;
}

/// The screens of a session's mods.
final class ModScreens {
  /// A set without screens.
  ModScreens();

  /// The screens by their names in the UI model, in the order of the mods.
  /// A later one draws over an earlier one.
  final screens = <String, ModScreen>{};

  /// The values of [screens].
  final all = <ModScreen>[];

  /// The first problem of each screen that draws nothing, by its name in the
  /// UI model.
  final problems = <String, String>{};

  /// Called with the mod, the screen's file name without its ending and the
  /// reason when a screen stops.
  void Function(String mod, String screen, String reason)? onProblem;

  /// Called as well when a screen stops, by the one who shows another in its
  /// place.
  void Function()? onStopped;

  final _pictures = <String, ui.Image?>{};
  final _loading = <String, Future<ui.Image?>>{};

  /// The reads of the mods' pictures, which a captured frame waits for.
  final reads = ReadCount();

  static const _folder = 'screens', _ending = '.rfwtxt';

  /// Gives the file of the preview of a save by a name such as
  /// `save/saveslot1/12`, which the player's library made, or null.
  static File? Function(String name)? savePreview;

  /// Reads the screens of [mods], the lowest first. The text is checked and
  /// parsed on another isolate. A screen with a mistake is in [problems].
  static Future<ModScreens> load(List<ModFiles> mods) async {
    final out = ModScreens();
    final paths = <(String, String)>[];
    final owners = <String, ModFiles>{};
    for (final m in mods) {
      final names = [
        for (final n in m.list(_folder))
          if (n.toLowerCase().endsWith(_ending)) n,
      ]..sort();
      for (final n in names) {
        final file = m.file('$_folder/$n');
        if (file == null) continue;
        final name = '${m.id}.${n.substring(0, n.length - _ending.length)}';
        paths.add((name, file.path));
        owners[name] = m;
      }
    }
    if (paths.isEmpty) return out;
    for (final (name, library, problem) in await _parse(paths)) {
      if (library != null) {
        out.all.add(
          out.screens[name] = ModScreen(name, owners[name]!, library),
        );
      } else {
        out.problems[name] = problem!;
      }
    }
    return out;
  }

  // The closure of the isolate holds the paths alone.
  static Future<List<(String, RemoteWidgetLibrary?, String?)>> _parse(
    List<(String, String)> paths,
  ) => Isolate.run(() => [for (final (n, p) in paths) _read(n, p)]);

  static (String, RemoteWidgetLibrary?, String?) _read(
    String name,
    String path,
  ) {
    try {
      final text = File(path).readAsStringSync();
      if (checkModScreen(text) case final problem?) {
        return (name, null, problem);
      }
      return (name, parseLibraryFile(text), null);
    } on FileSystemException catch (e) {
      return (name, null, 'The file cannot be read: ${e.message}.');
    } on ParserException catch (e) {
      return (name, null, '$e');
    }
  }

  /// Stops the screen [s] with [reason]. It draws nothing from now on.
  void stop(ModScreen s, String reason) {
    if (s.problem != null) return;
    s.problem = reason;
    problems[s.name] = reason;
    final dot = s.name.indexOf('.');
    onProblem?.call(s.files.id, s.name.substring(dot + 1), reason);
    onStopped?.call();
  }

  static final _leaves = RegExp(r'\.\.|\\|:|^/');

  static String _key(ModFiles m, String name) => '${m.id}/$name';

  /// The mod's picture `pictures/<name>`, null when it is missing or not
  /// read yet.
  ui.Image? picture(ModFiles m, String name) => _pictures[_key(m, name)];

  /// Whether [loadPicture] ended for the picture.
  bool pictureRead(ModFiles m, String name) =>
      _pictures.containsKey(_key(m, name));

  /// Reads the mod's picture `pictures/<name>`, a PNG with or without its
  /// ending in [name]. Completes with null when the mod lacks it.
  Future<ui.Image?> loadPicture(ModFiles m, String name) {
    final key = _key(m, name);
    if (_pictures.containsKey(key)) return Future.value(_pictures[key]);
    return _loading[key] ??= _load(m, name, key);
  }

  Future<ui.Image?> _load(ModFiles m, String name, String key) async {
    reads.start();
    try {
      final path = name.toLowerCase().endsWith('.png') ? name : '$name.png';
      // A name stays in the mod's folder.
      final file = path.contains(_leaves)
          ? null
          : savePreview?.call(name) ?? m.file('pictures/$path');
      final image = file == null
          ? null
          : await decodeTextureImage(GameFile.file(file.path));
      return _pictures[key] = image;
    } finally {
      reads.end();
    }
  }

  /// Frees the pictures. Call when the session closes, after the last frame
  /// that draws them.
  void dispose() {
    for (final i in _pictures.values) {
      i?.dispose();
    }
    _pictures.clear();
  }
}
