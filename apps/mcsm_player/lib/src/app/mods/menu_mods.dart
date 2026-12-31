// The mods in the main menu, where the player adds, switches, orders and
// removes them. Its questions are popups of the menu.
import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_setup/mcsm_setup.dart'
    show ModInstaller, ModRefused, StagedMod;
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_update/mcsm_update.dart' show releaseRepository;

import '../platform/open_outside.dart';
import 'mod_texture_queue.dart';
import 'mods_mark.dart';
import 'mods_rows.dart';
import 'player_programs.dart';
import 'program_state.dart';
import 'program_warning.dart';
import 'scripts/player_scripts.dart';

/// The guide to mods.
const modGuideUrl =
    'https://github.com/$releaseRepository/blob/main/docs/modding.md';

/// The menu under the mods, which shows their popups and their pages.
abstract interface class ModsMenu {
  bool get mounted;
  void showQuestion(String header, String message, List<UiPopupButton> buttons);

  /// Closes the popup, or goes back a page without one.
  void back();
  void openMod(PlayerMod m);

  /// Opens the page with [MenuMods.question], which is about [m].
  void openProgram(PlayerMod m);

  /// Whether Developer Options is on.
  bool get developer;

  /// Closes the page of [m] and drops its changes.
  void modGone(PlayerMod m);
}

final class MenuMods extends ModsView with ChangeNotifier {
  MenuMods(this._menu, {ModTextureQueue Function(void Function())? queue}) {
    _textures = (queue ?? ModTextureQueue.new)(_texturesChanged)..look();
    _programs?.addListener(changed);
  }

  final _programs = PlayerPrograms.shared;

  /// The question of the open page about a program, or null.
  ProgramQuestion? question;

  final ModsMenu _menu;
  late final ModTextureQueue _textures;

  /// The file and folder pickers, which a test replaces.
  Future<String?> Function() pickZip = _pickZip;
  Future<String?> Function() pickFolder = _pickFolder;

  Map<String, ModErrors>? _errors;
  final _leftOut = <String, Map<String, String>>{};
  Set<String>? _overlays;
  StagedMod? _asked;
  bool _checking = false, _closed = false;

  @override
  String? get fixed => null;

  @override
  String? get busy => _checking ? 'Lectern is checking the mod.' : null;

  /// Reads the mods, their errors and the game folder again. With [files]
  /// the files of a mod changed and the player scripts start again.
  void refresh({bool files = false}) {
    PlayerMods.forget();
    _syncPrograms(again: files);
    PlayerScripts.shared?.sync(force: files);
    _errors = null;
    _overlays = null;
    _leftOut.clear();
    copied = null;
    _textures.look();
    changed();
  }

  void _syncPrograms({bool again = false}) {
    final p = _programs;
    if (p == null) return;
    p.developer = developer;
    unawaited(p.sync(again: again));
  }

  @override
  bool get developer => _menu.developer;

  @override
  ProgramState programOf(PlayerMod m) =>
      _programs?.stateOf(m) ?? super.programOf(m);

  @override
  void setOwn(PlayerMod m, bool on) {
    on
        ? ModTrust.setOwn(m.dir, m.programHash)
        : ModTrust.dropOwn(m.dir, keeps: true);
    refresh();
  }

  void _texturesChanged() {
    _leftOut.clear();
    changed();
  }

  @override
  ({int done, int all})? texturesOf(PlayerMod m) => _textures.progressOf(m);

  @override
  String? textureFailure(PlayerMod m) => _textures.failureOf(m);

  @override
  Map<String, String> leftOut(PlayerMod m) =>
      _leftOut[m.id] ??= ModTextures.leftOut(m);

  @override
  void changed() {
    if (!_closed) notifyListeners();
  }

  @override
  void dispose() {
    _closed = true;
    _programs?.removeListener(changed);
    _textures.close();
    popupClosed();
    super.dispose();
  }

  @override
  bool fits(PlayerMod m) {
    final o = _overlays ??= {
      if (Directory(gameDir()) case final d when d.existsSync())
        for (final e in listSlashed(d))
          if (e is Directory) baseNameOf(e.path),
    };
    return m.dependencies.any(o.contains);
  }

  @override
  ModErrors? errorsOf(PlayerMod m) => (_errors ??= PlayerMods.errors())[m.id];

  @override
  void open(PlayerMod m) => _menu.openMod(m);

  @override
  void setOption(PlayerMod m, ModOption o, Object value) {
    PlayerMods.setOption(m.id, o.id, value);
    changed();
  }

  @override
  void setOn(PlayerMod m, bool on) {
    if (on && !m.isConfirmed) return _askToConfirm(m);
    PlayerMods.setOn(m.id, on);
    PlayerScripts.shared?.sync();
    _syncPrograms();
    _errors = null;
    _textures.look();
    changed();
    if (on && m.program != null && !m.shipped && (_programs?.held ?? false)) {
      askAfterUncleanEnd();
    }
  }

  @override
  void move(PlayerMod m, int by) {
    PlayerMods.move(m.id, by);
    PlayerScripts.shared?.sync();
    changed();
  }

  @override
  void help() => unawaited(openUrl(modGuideUrl));

  @override
  void openModFolder(PlayerMod m) => unawaited(openFolder(m.dir));

  @override
  void addZip() => unawaited(_add(pickZip));

  @override
  void addFolder() => unawaited(_add(pickFolder));

  ModInstaller get _installer => ModInstaller.standard(root: PlayerMods.root);

  Future<void> _add(Future<String?> Function() pick) async {
    if (_checking || PlayerMods.root == null) return;
    _checking = true;
    try {
      final from = await pick();
      if (from == null || !_menu.mounted) return;
      changed();
      final staged = await _installer.stageInBackground(from);
      _asked = staged;
      _menu.mounted ? _ask(staged) : popupClosed();
    } on ModRefused catch (e) {
      _refused('Mod Not Added', e.reason);
    } on Object {
      _refused('Mod Not Added', 'Lectern could not read the mod.');
    } finally {
      _checking = false;
      changed();
    }
  }

  void _refused(String header, String why) {
    if (!_menu.mounted) return;
    _menu.showQuestion(header, plainMarkup(why), [
      UiPopupButton('OK', _menu.back),
    ]);
  }

  /// Asks about the program of the mod [m], which is in the folder already.
  /// The answer is for the file that is there now.
  void _askToConfirm(PlayerMod m) => _open((
    mod: m,
    about: [
      '${_titled(m)}, for ${modSeasons(m)}.',
      if (ModTrust.knows(m.dir)) 'Its file has changed since you confirmed it.',
    ].join(' '),
    yes: 'I Trust It, Turn It On',
    onYes: () {
      ModTrust.add(m.dir, m.programHash);
      PlayerMods.setOn(m.id, true);
      refresh(files: true);
    },
  ));

  static String _titled(PlayerMod m) =>
      [modName(m), if (m.version.isNotEmpty) plainMarkup(m.version)].join(' ');

  void _open(ProgramQuestion q) {
    question = q;
    _menu.openProgram(q.mod);
  }

  /// The player's answer to [question].
  void answer({required bool yes}) {
    final q = question;
    question = null;
    if (yes) _asked = null;
    _menu.back();
    if (yes) q?.onYes();
  }

  /// Puts [s] into place. A program that the player said yes to is trusted from
  /// then on.
  Future<void> _place(StagedMod s) async {
    final m = s.mod;
    await _textures.release(m.id);
    try {
      _installer.place(s);
      if (m.program != null) ModTrust.add(m.dir, m.programHash);
    } on ModRefused catch (e) {
      _refused('Mod Not Added', e.reason);
    }
    refresh(files: true);
  }

  /// Asks before the mod [s] goes into place.
  void _ask(StagedMod s) {
    final m = s.mod, old = s.replaces;
    final name = modName(m);
    if (m.program case final p? when !p.fits) {
      popupClosed();
      return _refused(
        'Mod Not Added',
        '$name was made for another version of Lectern. ${versionsOf(p)} Ask '
            'its author for a version for this Lectern.',
      );
    }
    String version(PlayerMod x) =>
        x.version.isEmpty ? 'a version without a number' : x.version;
    final about = [
      if (m.author.isNotEmpty) 'By ${plainMarkup(m.author)}.',
      'For ${modSeasons(m)}.',
      if (m.player.isNotEmpty) 'It uses ${modParts(m)}.',
    ].join(' ');
    if (m.program != null) {
      return _open((
        mod: m,
        about: [
          '${_titled(m)}, for ${modSeasons(m)}.',
          if (old != null)
            'You have ${plainMarkup(version(old))}. Your options stay.',
          for (final w in s.warnings.take(1)) plainMarkup(w),
        ].join(' '),
        yes: 'I Trust It, Add It',
        onYes: () => unawaited(_place(s)),
      ));
    }
    _menu.showQuestion(
      old == null ? name : 'Replace $name',
      [
        about,
        if (old != null)
          'You have ${plainMarkup(version(old))}. This is '
              '${plainMarkup(version(m))}. Your options stay.',
        for (final w in s.warnings.take(2)) plainMarkup(w),
        "Mods can change the game's story and your saves. Add only mods you "
            'trust.',
      ].join('\n\n'),
      [
        UiPopupButton('Cancel', _menu.back),
        UiPopupButton(old == null ? 'Add Mod' : 'Replace', () async {
          _asked = null;
          _menu.back();
          await _place(s);
        }),
      ],
    );
  }

  /// The menu closed its popup or the page with [question]. A mod that waited
  /// for the answer goes.
  void popupClosed() {
    question = null;
    if (_asked case final s?) {
      _asked = null;
      _installer.discard(s);
    }
  }

  @override
  void remove(PlayerMod m) => _menu.showQuestion(
    'Remove ${modName(m)}',
    'Lectern deletes the mod and its options. Your saves stay as they are.',
    [
      UiPopupButton('Cancel', _menu.back),
      UiPopupButton('Remove', () async {
        _menu.back();
        await _textures.release(m.id);
        try {
          _installer.remove(m.id);
          _menu.modGone(m);
        } on ModRefused catch (e) {
          _refused('Mod Not Removed', e.reason);
        }
        // Its player script ends here and writes its data for the last time.
        refresh();
        if (!Directory(m.dir).existsSync()) _askAboutData(m);
      }),
    ],
  );

  /// Asks about the data that the player script of the removed mod [m] kept.
  void _askAboutData(PlayerMod m) {
    final data = File(m.data);
    if (!_menu.mounted || !data.existsSync()) return;
    _menu.showQuestion(
      'Delete Its Data?',
      '${modName(m)} kept data of its own. Lectern can keep it in case '
          'you add the mod again.',
      [
        UiPopupButton('Keep', _menu.back),
        UiPopupButton('Delete', () {
          _menu.back();
          try {
            data.deleteSync();
          } on FileSystemException catch (e) {
            _refused('Data Not Deleted', e.osError?.message ?? e.message);
          }
        }),
      ],
    );
  }

  /// Asks about the mods after a run that ended during a session with them.
  void askAfterUncleanEnd() {
    if (!ModsMark.left) return;
    _menu.showQuestion(
      'Turn Mods Off?',
      'Lectern closed unexpectedly while mods were on.',
      [
        UiPopupButton('Turn Mods Off', () {
          PlayerMods.turnAllOff();
          ModsMark.answered();
          _menu.back();
          _programs?.held = false;
          refresh();
        }),
        UiPopupButton('Keep Them On', () {
          ModsMark.answered();
          _menu.back();
          _programs?.held = false;
          _syncPrograms();
        }),
      ],
    );
  }
}

Future<String?> _pickZip() async => (await openFile(
  acceptedTypeGroups: const [
    XTypeGroup(
      label: 'Mod',
      extensions: ['zip'],
      uniformTypeIdentifiers: ['public.zip-archive'],
    ),
  ],
  confirmButtonText: 'Add',
))?.path;

Future<String?> _pickFolder() => getDirectoryPath(confirmButtonText: 'Add');
