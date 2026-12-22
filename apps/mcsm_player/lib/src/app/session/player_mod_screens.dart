// The screens of the player's mods in a session, and the reasons of those
// that draw nothing.
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

/// Reads the screens of the mods that are on for [slice].
// alloc-cold: once per session.
Future<ModScreens> loadPlayerModScreens(
  String slice, {
  required void Function(String) log,
}) async {
  final mods = PlayerMods.active(slice);
  if (mods.isEmpty) return ModScreens();
  final versions = {for (final m in mods) m.id: m.version};
  void failed(String mod, String screen, String reason) {
    log('mod $mod: screen $screen: $reason');
    _keep(mod, 'screens/$screen.rfwtxt: $reason', versions[mod] ?? '');
  }

  final out = await ModScreens.load([
    for (final m in mods)
      ModFiles(
        m.id,
        file: (path) => m.file(slice, path),
        list: (folder) => m.list(slice, folder),
      ),
  ]);
  for (final MapEntry(key: name, value: reason) in out.problems.entries) {
    final dot = name.indexOf('.');
    failed(name.substring(0, dot), name.substring(dot + 1), reason);
  }
  return out..onProblem = failed;
}

/// Adds one error to those of [mod]. The first one's text stays.
void _keep(String mod, String text, String version) {
  final e = PlayerMods.errors()[mod];
  PlayerMods.setErrors(
    mod,
    count: (e?.count ?? 0) + 1,
    text: e == null || e.text.isEmpty ? text : e.text,
    stopped: e?.stopped ?? false,
    version: version,
  );
}
