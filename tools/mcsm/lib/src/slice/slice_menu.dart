part of 'slice_job.dart';

/// The Menu boot's scene that a menu slice names as its main scene.
const menuSliceScene = 'ui_menuMain.scene';

/// The dialog whose nodes the menus' texts are, as `Menu_Text` reads them
/// [SRC Menu.lua of S1, MenuUtils.lua of S2].
const menuTextDialog = 'ui_menu.dlog';

/// Writes the files that a session needs to read the main menu's texts,
/// saves and prefs into [dir]: the Menu boot's scripts and props, the menu
/// dialog as a flow with its language database, the engine's names, the
/// resource sets and a manifest. Returns the slice's counts.
Future<SliceResult> writeMenuSlice(
  String installDir,
  String dir, {
  String language = 'english',
  int? threads,
}) => SliceRun(
  installDir: installDir,
  scene: menuSliceScene,
  outRoot: dir,
  episodeSet: 'Menu',
  language: language,
  onlyMenu: dir,
  threads: threads,
).run();

extension _SliceMenu on SliceRun {
  /// The sets' files and the slice's folder, the parts of [_roots] that
  /// the menu's records need.
  void _menuRoots() {
    final setFiles = <String, Set<String>>{};
    for (final copies in vfs.allCopies()) {
      for (final c in copies) {
        final set = c.mount.set?.setName;
        if (set != null) (setFiles[set] ??= {}).add(c.name);
      }
    }
    this.setFiles = setFiles;
    sliceName = 'menu';
    dir = onlyMenu!;
  }

  /// The menu's records, flow, scripts and resource sets in place of the
  /// walk and the phases after it, then the manifest.
  Future<SliceResult> _menu() async {
    final files = <String, Set<String>>{};
    for (final n in fileNames) {
      final low = n.toLowerCase();
      final ext = low.substring(low.lastIndexOf('.') + 1);
      if (ext == 'prop' || ext == 'lua') (files[ext] ??= {}).add(n);
    }
    for (final want in [
      menuTextDialog,
      '${_stem(menuTextDialog)}_$language.landb',
    ]) {
      final c = vfs.resolve(want);
      if (c == null) {
        throw TelltaleFormatError('the Menu boot has no $want');
      }
      (files[want.substring(want.lastIndexOf('.') + 1)] ??= {}).add(c.name);
    }
    g = SliceGraph(main, const [], files, const [], const [], const []);
    warnings = <String>[...early];
    await _timed('records', _records);
    await _timed('flows', _flows);
    await _timed('scripts', _scripts);
    await _timed('resourceSets', _resourceSets);
    manifest = {
      'slice': sliceName,
      'season': inst.profile.season,
      'scene': main,
      'format': gameFormat,
      'profile': profile?.toJson(),
      'warnings': warnings,
      'files': {
        for (final e in files.entries) e.key: (e.value.toList()..sort()),
      },
      'assets': assets,
    };
    write('manifest.json', utf8.encode(jsonText(manifest)));
    final failed = assets.where((a) => a['status'] != 'converted').length;
    return SliceResult(dir, assets.length - failed, failed, 0);
  }
}
