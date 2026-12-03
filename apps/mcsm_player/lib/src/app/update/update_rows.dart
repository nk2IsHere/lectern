// The rows of Settings, Game for the player's updates and the main page's
// line for a new version.
import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_update/mcsm_update.dart';

import 'updater.dart';

/// The main page's line under its buttons while a newer version is known
/// and the daily check is on.
String? newVersionLine(Updater u, {required bool checkOn}) =>
    checkOn && u.latest != null
    ? 'Version ${u.latest!.version} is available'
    : null;

String _mb(int bytes) => '${(bytes / 1e6).round()} MB';

String _time(DateTime t) {
  const months = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];
  final hh = '${t.hour}'.padLeft(2, '0'), mm = '${t.minute}'.padLeft(2, '0');
  return 'on ${t.day} ${months[t.month - 1]} at $hh:$mm';
}

/// The text of the trouble [t] that ended a download of version [v], or
/// an update from files with [fromFiles].
String troubleText(
  UpdateTrouble t,
  PlayerVersion? v,
  PlayerVersion current, {
  bool fromFiles = false,
}) => switch (t) {
  UpdateTrouble.network =>
    'The download stopped. Check the internet connection and try again.',
  UpdateTrouble.timeout =>
    'The server stopped sending the download. Try again later.',
  UpdateTrouble.server =>
    'The server did not send the download. Try again later.',
  UpdateTrouble.damaged when fromFiles =>
    'The file of version $v differs from the one that its release.json '
        'lists. Lectern did not use it.',
  UpdateTrouble.damaged =>
    'The download of version $v differs from the file that the release '
        'lists. Lectern deleted it. Download it again.',
  UpdateTrouble.disk =>
    'Lectern could not save the download. Free some space on the disk '
        'and try again.',
  UpdateTrouble.unpack =>
    'Lectern could not open the file of version $v. Download it again.',
  UpdateTrouble.notSigned =>
    'This release.json is not signed with the key of Lectern\'s '
        'releases. Lectern did not use it.',
  UpdateTrouble.notNewer =>
    'These files hold a version that is not newer than this Lectern, '
        '$current.',
  UpdateTrouble.otherComputer =>
    'This release has no file for this kind of computer.',
  UpdateTrouble.missingFile =>
    'Choose the file of the release for this computer and its '
        'release.json, or put both in one folder and choose one of them.',
};

String _failureText(CheckFailure f) => switch (f) {
  CheckFailure.network || CheckFailure.timeout =>
    'Lectern could not reach the server of its releases. Check the internet '
        'connection and try again.',
  CheckFailure.server =>
    'The server of Lectern\'s releases offers no release now. Try again '
        'later.',
  CheckFailure.signature =>
    'The release on the server is not signed with the key of Lectern\'s '
        'releases. Lectern did not use it.',
};

String? _blockedText(String? reason) => switch (reason) {
  null || '' => null,
  'checkout' =>
    'This Lectern runs from its source code. Update it with git and build '
        'it again.',
  'translocated' =>
    'macOS runs Lectern from a temporary copy. Move Lectern into the '
        'Applications folder, start it from there and update it then.',
  'disk image' =>
    'Lectern runs from its disk image. Copy it into the Applications '
        'folder, start it from there and update it then.',
  _ =>
    'Lectern cannot change the folder that it is in. Move it to a folder '
        'of yours, start it from there and update it then.',
};

/// The rows of the player's updates in Settings, Game over [u]. [checkOn]
/// and [onCheckOn] are the daily check's pref. [game] is the game folder.
/// [quit] ends the player for a swap.
List<UiSetting> updateRows(
  Updater u, {
  required bool checkOn,
  required void Function(bool on) onCheckOn,
  required String game,
  required void Function() quit,
  Future<List<String>> Function()? pickFiles,
}) {
  final blocked = _blockedText(u.blocked);
  final r = u.latest;
  final rows = <UiSetting>[
    UiSettingCheck(
      'updateCheck',
      'Check for Updates',
      value: checkOn,
      onChanged: onCheckOn,
      description:
          'Looks for a new version of Lectern once a day when the main menu '
          'opens. On by default.',
    ),
  ];
  if (r == null) {
    final f = u.failure;
    rows.add(
      UiSettingButton(
        'update',
        'Updates',
        action: u.checking ? 'Checking' : 'Check Now',
        plain: u.checking,
        onPressed: () => unawaited(u.checkNow()),
        description: u.checking
            ? 'Looking for a new version of Lectern.'
            : f != null
            ? _failureText(f)
            : u.checked != null
            ? 'Lectern ${u.current} is the newest version. The last check was '
                  '${_time(u.checked!)}.'
            : 'Looks for a new version of Lectern now.',
      ),
    );
  } else {
    rows.add(_newVersionRow(u, r, blocked: blocked, game: game, quit: quit));
  }
  final fromFiles = u.troubleFromFiles ? u.trouble : null;
  rows.add(
    UiSettingButton(
      'updateFromFile',
      'Update from File',
      action: 'Choose Files',
      onPressed: () async {
        final paths = await (pickFiles ?? _pick)();
        if (paths.isNotEmpty) await u.fromFiles(paths);
      },
      disabled: blocked,
      description: fromFiles != null
          ? troubleText(fromFiles, r?.version, u.current, fromFiles: true)
          : 'Updates Lectern from files downloaded on another computer: the '
                'release\'s file for this computer and its release.json. '
                'Choose both.',
    ),
  );
  if (u.kept case final k?) {
    rows.add(
      UiSettingButton(
        'goBack',
        'Previous Version',
        action: 'Go Back to ${k.version}',
        onPressed: () => unawaited(u.goBack(quit: quit)),
        disabled: blocked,
        description:
            'Lectern closes, returns to version ${k.version} and starts '
            'again. The converted game stays as it is.',
      ),
    );
  }
  return rows;
}

UiSettingButton _newVersionRow(
  Updater u,
  ReleaseInfo r, {
  required String? blocked,
  required String game,
  required void Function() quit,
}) {
  final b = u.bundle;
  final asset = b == null ? null : r.assets[assetKey(b)];
  final m = u.episodesToMigrate(game);
  final after = [
    if (m.update > 0)
      'After the update, Lectern updates the converted game of '
          '${m.update == 1 ? 'one episode' : '${m.update} episodes'}.',
    if (m.remake > 0)
      'After the update, Lectern converts '
          '${m.remake == 1 ? 'one episode' : '${m.remake} episodes'} again '
          'from the installed games.',
  ].join(' ');
  final notes = r.notes;
  final actions = [
    if (notes != null && notes.startsWith('https://'))
      UiRowAction('Release Notes', () => unawaited(_open(notes))),
  ];
  String withAfter(String s) => after.isEmpty ? s : '$s $after';
  if (u.received case final got?) {
    final total = asset?.size ?? 1;
    return UiSettingButton(
      'update',
      'Version ${r.version}',
      action: 'Downloading ${(got * 100 / total).floor()} %',
      plain: true,
      onPressed: () {},
      actions: actions,
      description:
          'Downloading version ${r.version}: ${_mb(got)} of '
          '${_mb(total)}.',
    );
  }
  if (u.preparing) {
    return UiSettingButton(
      'update',
      'Version ${r.version}',
      action: 'Preparing',
      plain: true,
      onPressed: () {},
      actions: actions,
      description: 'Checking and opening the files of version ${r.version}.',
    );
  }
  if (u.ready != null) {
    return UiSettingButton(
      'update',
      'Version ${r.version}',
      action: 'Restart to Update',
      onPressed: () => unawaited(u.restart(quit: quit)),
      actions: actions,
      disabled: blocked,
      description: withAfter(
        'Lectern closes, replaces itself with version ${r.version} and '
        'starts again. Version ${u.current} stays on this computer and '
        'Previous Version goes back to it.',
      ),
    );
  }
  final trouble = u.troubleFromFiles ? null : u.trouble;
  return UiSettingButton(
    'update',
    'Version ${r.version}',
    action: 'Download',
    onPressed: () => unawaited(u.download()),
    actions: actions,
    disabled:
        blocked ??
        (asset == null
            ? troubleText(UpdateTrouble.otherComputer, r.version, u.current)
            : null),
    description: trouble != null
        ? troubleText(trouble, r.version, u.current)
        : withAfter(
            'Downloads version ${r.version} of Lectern'
            '${asset == null ? '' : ', ${_mb(asset.size)}'}.',
          ),
  );
}

Future<List<String>> _pick() async {
  final files = await openFiles(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Lectern release',
        extensions: ['json', 'dmg', 'zip', 'AppImage', 'gz'],
      ),
    ],
  );
  return [for (final f in files) f.path];
}

/// Opens [url] in the system's browser.
Future<void> _open(String url) async {
  final (exe, args) = Platform.isMacOS
      ? ('open', [url])
      : Platform.isWindows
      ? ('rundll32', ['url.dll,FileProtocolHandler', url])
      : ('xdg-open', [url]);
  try {
    await Process.start(exe, args, mode: ProcessStartMode.detached);
  } on ProcessException {
    // Without a browser the release's page stays unopened.
  }
}
