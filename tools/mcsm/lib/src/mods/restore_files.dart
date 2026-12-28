// Makes the files that a mod restores from the player's own copy of the
// shipped game, which the converted game leaves out.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:telltale/telltale.dart';

import '../convert/glb_check.dart';
import '../game/game_declared.dart';
import '../slice/episode_profile.dart';
import '../util.dart';

/// The count of the files that [restoreFiles] made and the reason for each
/// one that it could not make, by its name.
typedef RestoredRun = ({int made, Map<String, String> left});

/// Converts the files that [m] restores for the game folder [game] and puts
/// them into [PlayerMod.restored]. A season's shipped game is in the folder
/// that [installOf] gives, null for none. [stamp] is the [ModRestores.stampOf]
/// of the run. The files are in the form of the slicer's. A file that cannot
/// be made is left out with its reason, and the next look does not ask for it
/// again.
RestoredRun restoreFiles(
  PlayerMod m,
  String game, {
  required String stamp,
  required String? Function(String season) installOf,
}) {
  final to = m.restored, part = '$to.part';
  final slices = GameSlices(gameDeclarations());
  final made = <String, List<String>>{}, left = <String, String>{};
  _delete(part);
  Directory(part).createSync(recursive: true);
  for (final MapEntry(key: name, value: files) in ModRestores.of(
    m,
    game,
  ).entries) {
    // The base of two halves is no episode of its own.
    if (SliceOverlays.isBase('$game/$name')) continue;
    void none(String reason) =>
        left.addAll({for (final f in files) '$name/${f.file}': reason});
    final slice = slices.ofOverlay(name);
    final dir = slice == null ? null : installOf(slice.season);
    if (slice == null || dir == null) {
      none('The shipped game is not found.');
      continue;
    }
    _Boot? boot;
    try {
      final b = boot = _Boot(dir, slice.args);
      for (final f in files) {
        try {
          for (final (rel, bytes) in b.convert(f)) {
            File('$part/$name/$rel')
              ..parent.createSync(recursive: true)
              ..writeAsBytesSync(bytes);
            (made[name] ??= []).add(rel);
          }
        } on TelltaleFormatError catch (e) {
          left['$name/${f.file}'] = e.message;
        }
      }
    } on Object catch (e) {
      // A damaged archive may raise an error of any kind.
      none('$e');
    } finally {
      boot?.vfs.close();
    }
  }
  File('$part/${ModRestores.record}').writeAsStringSync(
    const JsonEncoder.withIndent(
      ' ',
    ).convert({'stamp': stamp, 'files': made, 'left': left}),
  );
  _delete(to);
  renameFolder(part, to);
  return (made: made.values.fold(0, (n, l) => n + l.length), left: left);
}

/// The mounted boot of an episode in the shipped game [install] with the
/// arguments [args] of `mcsm slice`.
final class _Boot {
  factory _Boot(String install, List<String> args) {
    String? given(String option) => [
      for (final a in args)
        if (a.startsWith('--$option=')) a.substring(option.length + 3),
    ].firstOrNull;
    final inst = openInstallOf(install, null);
    final registry = MetaTypeRegistry.of(inst.profile);
    final vfs = episodeProfile(
      inst,
      given('episode')!,
      options: {?given('option')},
      registry: registry,
    ).mount(inst);
    return _Boot._(inst, registry, vfs);
  }

  _Boot._(this.inst, this.registry, this.vfs);
  final GameInstall inst;
  final MetaTypeRegistry registry;
  final GameVfs vfs;

  /// The names of every file of the install and of the exe, by which the
  /// slicer writes a record.
  late final MapSymbolNames names = () {
    final all = GameVfs.mount(inst, tolerant: true);
    final files = [for (final c in all.allCopies()) c.first.name];
    all.close();
    return MapSymbolNames([
      ...files,
      ...SymbolTable.fromExecutable(inst.readExecutable()).names,
    ]);
  }();

  late final _bootNames = MapSymbolNames([
    for (final c in vfs.allCopies()) c.first.name,
  ]);

  MetaFile _need(String name) {
    final c =
        vfs.resolve(name) ??
        (throw TelltaleFormatError(
          'the shipped episode has no such file',
          source: name,
        ));
    return MetaFile.parse(c.open(), registry);
  }

  /// The files that the slicer makes of [f], each with its path.
  List<(String, List<int>)> convert(Restore f) {
    final file = _need(f.file);
    final dot = f.file.lastIndexOf('.');
    final stem = safeFileName(f.file.substring(0, dot));
    if (f.skeleton case final skl?) {
      final clip = convertAnimation(
        AnimationData.fromMeta(file),
        skeleton: SkeletonInfo.fromMeta(_need(skl)),
        name: f.file.substring(0, dot),
        skeletonName: skl,
        names: _bootNames,
      );
      checkGlb(clip.glb);
      final to = 'animations/${safeFileName(skl.split('.').first)}/$stem';
      return [('$to.glb', clip.glb), ('$to.json', _json(clip.sidecar))];
    }
    final kind = f.file.substring(dot + 1).toLowerCase();
    return [
      (
        'json/$kind/${safeFileName(f.file)}.json',
        _json(metaFileToJson(file, names: fileSymbolNames(file, names))),
      ),
    ];
  }

  static List<int> _json(Object? value) =>
      utf8.encode(const JsonEncoder.withIndent(' ').convert(value));
}

void _delete(String dir) {
  final d = Directory(dir);
  if (d.existsSync()) d.deleteSync(recursive: true);
}
