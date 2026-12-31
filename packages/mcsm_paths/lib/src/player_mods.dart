import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:yaml/yaml.dart';

import 'list_slashed.dart';
import 'mod_borrows.dart';
import 'mod_option.dart';
import 'mod_program.dart';
import 'replace_file.dart';
import 'slashed.dart';
import 'slice_files.dart';

/// A mod that the player added, the folder `<PlayerMods.root>/<id>/`, or one
/// that comes with Lectern ([shipped]).
final class PlayerMod {
  const PlayerMod({
    required this.id,
    required this.dir,
    this.title = '',
    this.author = '',
    this.version = '',
    this.description = '',
    this.url = '',
    this.api = PlayerMods.api,
    this.dependencies = const [],
    this.player = const [],
    this.program,
    this.programHash = '',
    this.isConfirmed = true,
    this.on = false,
    this.shipped = false,
    this.options = const {},
    this.declared = const [],
    this.problem,
  });

  final String id;

  /// The mod's folder with forward slashes.
  final String dir;

  /// The texts of `metadata.yml`, empty when absent.
  final String title, author, version, description, url;

  /// The number of the mod API that the mod was made for, 0 when absent.
  final int api;

  /// The seasons and episodes that the mod applies to.
  final List<String> dependencies;

  /// The parts of the player that the mod's player script uses, of
  /// [PlayerMods.playerParts].
  final List<String> player;

  /// The program of a compiled mod, or null for one of scripts and data alone.
  final ModProgram? program;

  /// The hash of the file of [program], empty without one.
  final String programHash;

  /// Whether the player trusts the file of [program] as it is now ([ModTrust]).
  /// True for a mod without a program and for one that comes with Lectern.
  final bool isConfirmed;

  /// Whether the mod takes part. It is on, it has no problem, and its program
  /// was made for this Lectern and has the player's trust.
  bool get runs =>
      on && problem == null && isConfirmed && (program?.fits ?? true);

  /// The mod's switch in `mods.json`.
  final bool on;

  /// True for a mod that comes with Lectern. It is on from the start unless its
  /// `metadata.yml` has `on: false` and applies below the mods that the player
  /// added.
  final bool shipped;

  /// The value of every option by its id, a bool, a String or a double.
  final Map<String, Object> options;
  final List<ModOption> declared;

  /// The reason that the mod does not run, in plain words, or null.
  final String? problem;

  /// The folder of the mod's prepared textures, which the overlays read.
  String get prepared => '$_home/${PlayerMods.preparedFolder}/$id';

  /// The folder of the files that the mod restores from the shipped game.
  String get restored => '$_home/${PlayerMods.restoredFolder}/$id';

  /// The file with the values that the mod's player script keeps.
  String get data => '$_home/${PlayerMods.dataFolder}/$id.json';

  /// The folder for what Lectern writes about the mod.
  String get _home =>
      shipped ? PlayerMods.root ?? folderOf(dir) : folderOf(dir);

  // alloc-cold: once per file that a player script reads.
  /// Returns the file [rel] of the mod's own folder, or null. The case of
  /// [rel] and links count as in [file].
  File? ownFile(String rel) => switch (PlayerMods._find(dir, rel)) {
    (final path, false) => File(path),
    _ => null,
  };

  // alloc-cold: once per file that a session reads.
  /// Returns the mod's file [rel] for [slice], or null. The folder of one of
  /// the slice's overlays, such as `ep201/` or `s2/` of the mod, comes
  /// before the mod's own folder. The case of [rel] does not count. A path
  /// that leaves the folder or goes through a link gives null.
  File? file(String slice, String rel) {
    for (final from in _folders(slice)) {
      final p = PlayerMods._find(from, rel);
      if (p != null && !p.$2) return File(p.$1);
    }
    return null;
  }

  // alloc-cold: when the mods change.
  /// Returns the names of the files in the folder [folder] of the mod's own
  /// folder, sorted.
  List<String> ownList(String folder) => _listOf([dir], folder);

  // alloc-cold: once per folder that a session reads.
  /// Returns the names of the files in the mod's folder [folder] for
  /// [slice], looked up as [file] does and sorted.
  List<String> list(String slice, String folder) =>
      _listOf(_folders(slice), folder);

  // alloc-cold: once per folder that is read.
  static List<String> _listOf(List<String> folders, String folder) {
    final out = <String, String>{};
    for (final from in folders) {
      final p = folder.isEmpty ? (from, true) : PlayerMods._find(from, folder);
      if (p == null || !p.$2) continue;
      for (final MapEntry(:key, :value) in PlayerMods._entries(p.$1).entries) {
        if (!value.$2) out[key] ??= value.$1;
      }
    }
    return [for (final k in out.keys.toList()..sort()) out[k]!];
  }

  // alloc-cold: once per session.
  /// Whether the mod has Lua that runs in the game of [slice].
  bool hasLua(String slice) =>
      file(slice, 'init.lua') != null || list(slice, 'scripts').isNotEmpty;

  List<String> _folders(String slice) => [
    for (final n in SliceOverlays.of(slice).stackNames)
      if (PlayerMods._find(dir, n) case (final p, true)) p,
    dir,
  ];

  bool get needsNewer => api > PlayerMods.api;

  /// The title, or the id of a mod without one.
  String get name => title.isEmpty ? id : title;
}

/// The errors of a mod in the last session with it.
typedef ModErrors = ({int count, String text, bool stopped, String version});

/// The mods that the player added, in the folders `<root>/<id>/`.
///
/// `<root>/mods.json` holds each mod's switch, its place and the values of
/// its options. `<root>/errors.json` holds the errors of the last session.
/// The folders are read once per isolate until a change or [forget].
abstract final class PlayerMods {
  /// The number of the mod API of this build.
  static const api = 1;

  /// The folder of the player's mods. Null, the default, means that no
  /// player's mod applies. Only the player sets it. An isolate that
  /// resolves overlays takes it from its start message or from a
  /// [SliceSeed].
  static String? get root => _root;
  static String? _root;
  static set root(String? dir) {
    final to = dir == null ? null : slashed(dir);
    if (to == _root) return;
    _root = to;
    forget();
  }

  /// Whether the mods that come with Lectern count beside those of [root]. A
  /// test of the player's own mods turns them off.
  static bool shipped = true;

  /// The folder under [root] with each mod's prepared textures,
  /// `<id>/textures/` and `<id>/<season or episode>/textures/`.
  static const preparedFolder = '.prepared';

  /// The folder under [root] with the files that each mod restores from the
  /// shipped game, `<id>/<episode>/`.
  static const restoredFolder = '.restored';

  /// The folder under [root] with the values that player scripts keep,
  /// `<id>.json`.
  static const dataFolder = '.data';

  /// The script of a mod that runs beside the game and not in it.
  static const playerFile = 'player.lua';

  /// The parts of the player that `player` of a `metadata.yml` can list.
  static const playerParts = ['camera', 'input', 'menus', 'saves'];

  /// The form of a mod's id.
  static final idForm = RegExp(r'^[a-z0-9_]+$');

  static const stateFile = 'mods.json';
  static const errorsFile = 'errors.json';
  static const optionsFile = 'options.yml';

  /// The file with a mod's changes to the game's chores.
  static const choresFile = 'chores.yml';

  /// The file with what an episode uses of another one.
  static const borrowFile = 'borrow.yml';

  /// The file with what an episode uses of the shipped game that the
  /// converted game leaves out.
  static const restoreFile = 'restore.yml';

  /// The file with the mouth's shapes for voice lines that have none.
  static const mouthsFile = 'mouths.yml';

  static List<PlayerMod>? _all;
  static final _hashes = <String, String>{};

  /// Drops what this isolate read of the mods and of the overlays with them.
  static void forget() {
    _all = null;
    _hashes.clear();
    _listings.clear();
    SliceOverlays.forgetMods();
  }

  // alloc-cold: once per change of the mods.
  /// Every mod in the player's order. The first applies last and wins. A
  /// folder that `mods.json` does not list is off and comes last. The mods
  /// that come with Lectern follow after all others.
  static List<PlayerMod> all() => _all ??= _readAll();

  // alloc-cold: once per slice.
  /// The mods that apply to [slice], the lowest first: those that are on,
  /// have no problem and depend on an overlay of the slice's stack.
  static List<PlayerMod> active(String slice) {
    if (_root == null) return const [];
    return activeOver(SliceOverlays.of(slice).stackNames);
  }

  /// The mod Original Game Fixes, which corrects mistakes of the games
  /// themselves and comes with Lectern.
  static const fixesMod = 'fixes';

  // alloc-cold: once per slice.
  /// Whether Original Game Fixes applies to [slice]. Code that corrects a
  /// mistake of the game asks for it. The player can turn the mod off, and it
  /// is always off in a run without the player's mods.
  static bool fixesOn(String slice) =>
      active(slice).any((m) => m.shipped && m.id == fixesMod);

  /// The option of Original Game Fixes by which a new shot shows at once.
  static const quickCutsOption = 'quick_cuts';

  // alloc-cold: once per slice.
  /// Whether Original Game Fixes applies to [slice] with [quickCutsOption].
  static bool quickCutsOn(String slice) => active(slice).any(
    (m) => m.shipped && m.id == fixesMod && m.options[quickCutsOption] == true,
  );

  // alloc-cold: once per slice.
  /// The mods that apply to a stack of the overlays [names], the lowest
  /// first.
  static List<PlayerMod> activeOver(Set<String> names) => _root == null
      ? const []
      : [
          for (final m in all().reversed)
            if (m.runs && m.dependencies.any(names.contains)) m,
        ];

  // alloc-cold: once per slice.
  /// What the mods that apply to a stack of the overlays [names] borrow for
  /// it, that of the highest mod first. The files in the folders of the
  /// overlays and in the mod's own folder all count, and one with a mistake
  /// counts as absent.
  static List<Borrow> borrowsOver(Set<String> names) => [
    for (final (_, borrows) in borrowsByMod(names)) ...borrows,
  ];

  // alloc-cold: once per slice.
  /// The mods of [borrowsOver] with what each one borrows.
  static List<(PlayerMod, List<Borrow>)> borrowsByMod(Set<String> names) => [
    for (final m in activeOver(names).reversed)
      (
        m,
        [
          for (final rel in [
            for (final n in names) '$n/$borrowFile',
            borrowFile,
          ])
            if (_find(m.dir, rel) case (final path, false)) ..._borrowsIn(path),
        ],
      ),
  ];

  static List<Borrow> _borrowsIn(String path) {
    try {
      return readModBorrows(File(path).readAsStringSync());
    } on Exception {
      return const [];
    }
  }

  static final _listings = <String, Map<String, (String, bool)>>{};

  /// The files and folders in [dir] by lower-cased name, each with its name
  /// and whether it is a folder. A link is left out.
  static Map<String, (String, bool)> _entries(String dir) =>
      _listings[dir] ??= () {
        final d = Directory(dir);
        return {
          if (d.existsSync())
            for (final e in d.listSync(followLinks: false))
              if (e is! Link)
                if (baseNameOf(e.path) case final n)
                  n.toLowerCase(): (n, e is Directory),
        };
      }();

  /// The path [rel] under [dir] without regard to case and whether it is a
  /// folder, or null.
  static (String, bool)? _find(String dir, String rel) {
    var at = (dir, true);
    for (final part in rel.toLowerCase().split('/')) {
      final e = at.$2 ? _entries(at.$1)[part] : null;
      if (e == null) return null;
      at = ('${at.$1}/${e.$1}', e.$2);
    }
    return at;
  }

  // alloc-cold: once per session.
  /// Returns a hash of [m]'s files, for the headers of snapshots and
  /// recordings. It covers the names and bytes of all files. An image, as
  /// in a texture pack of several GB, counts with its name and size alone. The
  /// folder of the code that is compiled into Lectern and that of the source
  /// of a program are left out.
  static String hashOf(PlayerMod m) => _hashes[m.dir] ??= _hash(m.dir);

  static String _hash(String dir) {
    final files = <String, File>{
      for (final e in listSlashed(Directory(dir), recursive: true))
        if (e is File)
          if (e.path.substring(dir.length + 1) case final rel
              when !rel.startsWith('${SliceOverlays.modPackages}/') &&
                  !rel.startsWith('${ModProgram.source}/'))
            rel: e,
    };
    final parts = BytesBuilder(copy: false);
    for (final name in files.keys.toList()..sort()) {
      final f = files[name]!;
      final lower = name.toLowerCase();
      parts.add(utf8.encode('$name\n${f.lengthSync()}\n'));
      if (lower.endsWith('.png') || lower.endsWith('.ktx2')) continue;
      parts.add(sha256.convert(f.readAsBytesSync()).bytes);
    }
    return '${sha256.convert(parts.takeBytes())}'.substring(0, 16);
  }

  static List<PlayerMod> _readAll() {
    final r = _root;
    if (r == null) return const [];
    final ours = shipped ? _shippedDirs() : const <String, String>{};
    final dirs = <String, String>{};
    try {
      for (final e in listSlashed(Directory(r))) {
        final name = baseNameOf(e.path);
        if (e is Directory && !name.startsWith('.') && ours[name] == null) {
          dirs[name] = e.path;
        }
      }
    } on FileSystemException {
      // The player added no mod yet.
    }
    final states = _states();
    return [
      for (final MapEntry(:key, :value) in states.entries)
        if (dirs.remove(key) case final dir?) _readSafe(dir, value),
      for (final name in dirs.keys.toList()..sort())
        _readSafe(dirs[name]!, const {}),
      for (final MapEntry(:key, :value) in ours.entries)
        _readSafe(value, {
          'on': SliceOverlays.metadataOf(value)?['on'] != false,
          ...?states[key],
        }, shipped: true),
    ];
  }

  /// The mods that come with Lectern by id, the folders in `mods/` of the
  /// release or of the repository whose metadata gives the number of the mod
  /// API. The other folders there are parts of Lectern itself.
  static Map<String, String> _shippedDirs() {
    final repo = SliceOverlays.repo;
    final d = Directory('$repo/mods');
    if (repo == null || !d.existsSync()) return const {};
    return {
      for (final e in listSlashed(d)..sort((a, b) => a.path.compareTo(b.path)))
        if (e is Directory && isShipped(e.path)) baseNameOf(e.path): e.path,
    };
  }

  // alloc-cold: once per folder in `mods/`.
  /// Whether the folder [dir] in the repository's `mods/` is a mod for the
  /// Mods page and no part of Lectern itself.
  static bool isShipped(String dir) =>
      SliceOverlays.metadataOf(dir)?['api'] != null;

  /// Reads a mod as [read] does. A failure that [read] does not expect gives
  /// a mod with a problem.
  static PlayerMod _readSafe(
    String dir,
    Map<String, Object?> state, {
    bool shipped = false,
  }) {
    try {
      return read(dir, state: state, shipped: shipped);
    } on Object catch (e) {
      return PlayerMod(
        id: baseNameOf(dir),
        dir: dir,
        on: state['on'] == true,
        shipped: shipped,
        problem: 'Lectern could not read its files. $e',
      );
    }
  }

  /// Reads the mod in the folder [dir] with its record [state] of
  /// `mods.json`. A mistake in its files gives [PlayerMod.problem].
  static PlayerMod read(
    String dir, {
    Map<String, Object?> state = const {},
    bool shipped = false,
  }) {
    dir = slashed(dir);
    final id = baseNameOf(dir);
    final on = state['on'] == true;
    final hash = ModProgram.hashIn(dir) ?? '', hasProgram = hash.isNotEmpty;
    final confirmed = !hasProgram || shipped || ModTrust.has(hash);
    PlayerMod broken(String problem) => PlayerMod(
      id: id,
      dir: dir,
      program: hasProgram ? const ModProgram() : null,
      programHash: hash,
      isConfirmed: confirmed,
      on: on,
      shipped: shipped,
      problem: problem,
    );
    if (!idForm.hasMatch(id)) {
      return broken(
        'The name of its folder may hold only lower-case letters, digits '
        'and "_".',
      );
    }
    const meta = SliceOverlays.metadataFile;
    final Map<Object?, Object?> y;
    try {
      final f = File('$dir/$meta');
      if (!f.existsSync()) return broken('It has no $meta.');
      final read = loadYaml(f.readAsStringSync());
      if (read is! Map) return broken('Its $meta holds no keys.');
      y = read;
    } on YamlException catch (e) {
      return broken(_yamlProblem(meta, e));
    } on Exception {
      return broken('Its $meta does not read as text.');
    }
    String text(String key) => '${y[key] ?? ''}'.trim();
    final title = text('title');
    final api = y['api'];
    final dependencies = SliceOverlays.dependenciesOf(y);
    var problem = switch (api) {
      null => 'Its $meta has no "api" number.',
      final int n when n > PlayerMods.api =>
        'It needs a newer version of Lectern.',
      final int n when n > 0 => null,
      _ => 'The "api" of its $meta is not a number from 1.',
    };
    if (title.isEmpty) problem ??= 'Its $meta has no "title".';
    if (dependencies.isEmpty) {
      problem ??=
          'Its $meta does not list the seasons of the mod in '
          '"dependencies".';
    }
    final player = [
      if (y['player'] case final List l)
        for (final part in l) '$part'
      else if (y['player'] case final Object part)
        '$part',
    ];
    for (final part in player) {
      if (playerParts.contains(part)) continue;
      problem ??=
          'Its $meta lists "$part" in "player". The parts are '
          '${playerParts.join(', ')}.';
    }
    final program = hasProgram || y['program'] != null
        ? ModProgram.of(y['program'])
        : null;
    // A checkout builds the file of a mod of Lectern. Without it the program does
    // not start, which its row and the log say.
    if (program != null && !hasProgram && !shipped) {
      problem ??=
          'It has no ${ModProgram.file}. Its author makes the file with mcsm '
          'mods build.';
    }
    var declared = const <ModOption>[];
    try {
      final f = File('$dir/$optionsFile');
      if (problem == null && f.existsSync()) {
        declared = readModOptions(f.readAsStringSync());
      }
    } on ModOptionError catch (e) {
      problem = e.message;
    } on YamlException catch (e) {
      problem = _yamlProblem(optionsFile, e);
    } on Exception {
      problem = 'Its $optionsFile does not read as text.';
    }
    final values = state['options'];
    return PlayerMod(
      id: id,
      dir: dir,
      title: title,
      author: text('author'),
      version: text('version'),
      description: text('description'),
      url: text('url'),
      api: api is int ? api : 0,
      dependencies: List.unmodifiable(dependencies),
      player: List.unmodifiable(player),
      program: program,
      programHash: hash,
      isConfirmed: confirmed,
      on: on,
      shipped: shipped,
      options: Map.unmodifiable({
        for (final o in declared)
          o.id:
              (values is Map ? o.accept(values[o.id]) : null) ?? o.defaultValue,
      }),
      declared: declared,
      problem: problem,
    );
  }

  static String _yamlProblem(String file, YamlException e) {
    final line = e.span?.start.line;
    return 'Its $file has a mistake${line == null ? '' : ' in line '
              '${line + 1}'}: ${e.message}';
  }

  /// Turns the mod [id] on or off. An id without a folder changes nothing.
  static void setOn(String id, bool on) => _change((s) => s[id]?['on'] = on);

  /// Sets the option [option] of the mod [id] to [value], a bool, a String
  /// or a number.
  static void setOption(String id, String option, Object value) => _change((s) {
    final m = s[id];
    if (m == null) return;
    final old = m['options'];
    m['options'] = {if (old is Map) ...old, option: value};
  });

  /// Moves the mod [id] by [by] places in the order of [all]. A negative
  /// number moves it to the front.
  static void move(String id, int by) => _change((s) {
    final ids = s.keys.toList();
    final at = ids.indexOf(id);
    if (at < 0) return;
    ids
      ..removeAt(at)
      ..insert((at + by).clamp(0, ids.length), id);
    final old = {...s};
    s
      ..clear()
      ..addAll({for (final i in ids) i: old[i]!});
  });

  /// Puts the new mod [id] first in the order with its switch at [on]. A
  /// listed mod keeps its place and its options.
  static void add(String id, {required bool on}) {
    if (_root == null) return;
    if (_states().containsKey(id)) return setOn(id, on);
    _change((s) {
      final others = {...s}..remove(id);
      s
        ..clear()
        ..addAll({
          id: {'on': on},
          ...others,
        });
    });
  }

  /// Drops the record of the mod [id] and its errors.
  static void drop(String id) {
    clearErrors(id);
    _change((s) => s.remove(id));
  }

  /// Turns every mod off that the player added.
  static void turnAllOff() => _change((s) {
    for (final m in all()) {
      if (!m.shipped) s[m.id]?['on'] = false;
    }
  });

  // alloc-cold: a change that the player makes.
  static void _change(void Function(Map<String, Map<String, Object?>> s) f) {
    final r = _root;
    if (r == null) return;
    // Another program or the installer may have changed the folders.
    _all = null;
    final states = _states();
    final listed = {
      for (final m in all())
        m.id: states[m.id] ?? <String, Object?>{'on': m.on},
    };
    f(listed);
    _write('$r/$stateFile', {
      'mods': [
        for (final MapEntry(:key, :value) in listed.entries)
          {'id': key, ...value},
      ],
    });
    forget();
  }

  /// The records of `mods.json` by id in their order.
  static Map<String, Map<String, Object?>> _states() => {
    if (_json('$_root/$stateFile')['mods'] case final List l)
      for (final m in l)
        if (m case {'id': final String id})
          id: {
            for (final MapEntry(:key, :value) in m.entries)
              if (key != 'id') '$key': value,
          },
  };

  // alloc-cold: once per open of the Mods page.
  /// The errors of the last session of each mod by its id.
  static Map<String, ModErrors> errors() => {
    if (_root != null)
      for (final MapEntry(:key, :value) in _json('$_root/$errorsFile').entries)
        if (value is Map)
          key: (
            count: switch (value['count']) {
              final num n => n.toInt(),
              _ => 0,
            },
            text: '${value['text'] ?? ''}',
            stopped: value['stopped'] == true,
            version: '${value['version'] ?? ''}',
          ),
  };

  // alloc-cold: a mod's error.
  /// Keeps the errors of the mod [id]: their [count], the first one's
  /// [text], whether the mod was [stopped] and its [version].
  static void setErrors(
    String id, {
    required int count,
    required String text,
    required bool stopped,
    String version = '',
  }) {
    final r = _root;
    if (r == null) return;
    _write('$r/$errorsFile', {
      ..._json('$r/$errorsFile'),
      id: {
        'count': count,
        'text': text,
        'stopped': stopped,
        'version': version,
      },
    });
  }

  /// Drops the errors of the mod [id].
  static void clearErrors(String id) {
    final r = _root;
    if (r == null) return;
    final all = _json('$r/$errorsFile');
    if (!all.containsKey(id)) return;
    _write('$r/$errorsFile', all..remove(id));
  }

  static Map<String, Object?> _json(String path) {
    try {
      final j = jsonDecode(File(path).readAsStringSync());
      return j is Map<String, Object?> ? j : {};
    } on Exception {
      return {};
    }
  }

  static void _write(String path, Object value) {
    final tmp = File('$path.tmp')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(const JsonEncoder.withIndent(' ').convert(value));
    replaceFile(tmp.path, path);
  }
}
