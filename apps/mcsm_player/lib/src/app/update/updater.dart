// The player's updates with the daily check for a new release, its download
// into the data folder, an update from files and the swap of the installed
// bundle by the `mcsm self-update` helper, also back to the kept version.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:mcsm_game/mcsm_game.dart' show playerBuildVersion;
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_update/mcsm_update.dart';

/// The player's pref that turns the daily check off with `0`.
const updateCheckKey = 'Player - Check for Updates';

/// The daily check is on unless [prefs] turn it off.
bool updateCheckOn(Map<String, String> prefs) => prefs[updateCheckKey] != '0';

/// The trouble that ended a download or an update from files.
enum UpdateTrouble {
  network,
  server,
  timeout,
  damaged,
  disk,
  unpack,
  notSigned,
  notNewer,
  otherComputer,
  missingFile,
}

/// The version kept in `versions/` of the data folder and its bundle.
typedef KeptVersion = ({PlayerVersion version, String bundle});

/// The state of the player's updates, which the main page and Settings,
/// Game draw.
final class Updater extends ChangeNotifier {
  Updater({
    String? data,
    PlayerVersion? current,
    String? bundle,
    this.keys = releaseKeys,
    Uri? url,
    DateTime Function()? now,
  }) : data = data ?? mcsmData(),
       current =
           current ??
           PlayerVersion.tryParse(
             McsmRelease.current?.version ?? playerBuildVersion,
           ) ??
           const PlayerVersion(0, 0, 0),
       bundle =
           bundle ?? (McsmRelease.current == null ? null : installedBundle()),
       url = url ?? latestReleaseUrl(),
       _now = now ?? DateTime.now;

  /// The player's updates, which the main menu shares.
  static Updater shared = Updater();

  /// The data folder that holds `updates/` and `versions/`.
  final String data;
  final PlayerVersion current;

  /// The installed bundle, null when the player runs from a checkout.
  final String? bundle;
  final List<String> keys;
  final Uri url;
  final DateTime Function() _now;

  /// Receives a line for the log at each step.
  void Function(String line) log = _print;

  /// A release newer than the player, from the last check or files.
  ReleaseInfo? latest;

  /// The last check's time and its failure.
  DateTime? checked;
  CheckFailure? failure;
  bool checking = false;

  /// The bytes of the download so far, null when none runs.
  int? received;
  bool preparing = false;

  /// The bundle of [latest], unpacked and ready to move in.
  String? ready;
  UpdateTrouble? trouble;

  /// The trouble came from an update from files.
  bool troubleFromFiles = false;

  KeptVersion? kept;

  bool _loaded = false;

  String get _updates => '$data/updates';

  /// The check was asked for by Check Now and found no newer release.
  bool get upToDate => checked != null && failure == null && latest == null;

  /// The reason the installed bundle cannot be replaced, `checkout` outside
  /// a release, or null.
  String? get blocked {
    final b = bundle;
    if (b == null) return 'checkout';
    return _blocked ??= whyNotReplaceable(b) ?? '';
  }

  String? _blocked;

  /// The episodes of the game folder [game] whose overlays [latest] brings
  /// to its format, and the ones that it makes again.
  ({int update, int remake}) episodesToMigrate(String game) {
    final r = latest;
    final update = <String>{}, remake = <String>{};
    if (r == null || !Directory(game).existsSync()) {
      return (update: 0, remake: 0);
    }
    for (final d in Directory(game).listSync().whereType<Directory>()) {
      final name = slashed(d.path).split('/').last;
      final episode = RegExp(r'^ep\d{3}').firstMatch(name)?[0];
      final meta = SliceOverlays.metadataOf(d.path);
      if (episode == null || meta == null) continue;
      final f = overlayFormat(meta);
      if (f < r.remakeBelow) {
        remake.add(episode);
      } else if (f < r.gameFormat) {
        update.add(episode);
      }
    }
    return (update: update.length, remake: remake.length);
  }

  /// Reads the last check and the kept version, then checks when [enabled]
  /// and the last check is a day old or more. A failed check stays quiet.
  Future<void> menuOpened({required bool enabled}) async {
    _load();
    final last = checked;
    if (!enabled || bundle == null || checking) return;
    if (last != null && _now().difference(last) < const Duration(days: 1)) {
      return;
    }
    await _check();
  }

  /// Checks now, whatever the time of the last check.
  Future<void> checkNow() async {
    _load();
    if (checking) return;
    await _check();
  }

  Future<void> _check() async {
    checking = true;
    notifyListeners();
    final r = await checkForUpdate(
      url: url,
      current: current,
      keys: keys,
      userAgent: 'Lectern/$current',
    );
    checking = false;
    checked = _now();
    failure = r.failure;
    if (r.failure != null) {
      log('update check: ${r.failure!.name} at $url');
    } else {
      log('update check: ${r.release!.version} is the latest release');
      if (r.newer && r.release!.version != latest?.version) {
        latest = r.release;
        ready = _readyBundle(r.release!);
        trouble = null;
      } else if (!r.newer) {
        latest = null;
        ready = null;
      }
    }
    _save();
    notifyListeners();
  }

  /// Downloads [latest]'s bundle for this computer, checks it and unpacks
  /// it.
  Future<void> download() async {
    final r = latest, b = bundle;
    if (r == null || b == null || received != null || preparing) return;
    final asset = r.assets[assetKey(b)];
    if (asset == null || asset.url == null) {
      return _fail(UpdateTrouble.otherComputer, fromFiles: false);
    }
    trouble = null;
    received = 0;
    notifyListeners();
    final dir = '$_updates/${r.version}';
    File? file;
    try {
      file = await downloadAsset(
        asset,
        url: Uri.parse(asset.url!),
        into: dir,
        userAgent: 'Lectern/$current',
        onProgress: (got, _) {
          // Updates come in steps of a tenth of a percent. The row shows no
          // finer steps.
          if (got - (received ?? 0) > asset.size ~/ 1000 || got == asset.size) {
            received = got;
            notifyListeners();
          }
        },
      );
    } on DownloadError catch (e) {
      log('update: ${e.detail}');
      received = null;
      return _fail(switch (e.failure) {
        DownloadFailure.network => UpdateTrouble.network,
        DownloadFailure.server => UpdateTrouble.server,
        DownloadFailure.timeout => UpdateTrouble.timeout,
        DownloadFailure.damaged => UpdateTrouble.damaged,
        DownloadFailure.disk => UpdateTrouble.disk,
      }, fromFiles: false);
    }
    received = null;
    File('$dir/release.json').writeAsStringSync(jsonEncode(r.json));
    await _unpack(file.path, dir, deleteAsset: true, fromFiles: false);
  }

  /// Takes a release from [paths], its `release.json` and its bundle for
  /// this computer. A file that is missing from [paths] is looked for in
  /// the folder of the other.
  Future<void> fromFiles(List<String> paths) async {
    final b = bundle;
    if (b == null || paths.isEmpty || preparing) return;
    trouble = null;
    final json = paths.where((p) => p.endsWith('.json')).firstOrNull;
    final folder = File(json ?? paths.first).parent.path;
    final ReleaseInfo? r;
    try {
      final text = File(json ?? '$folder/release.json').readAsStringSync();
      r = await ReleaseInfo.verified(text, keys);
    } on FileSystemException {
      return _fail(UpdateTrouble.missingFile, fromFiles: true);
    }
    if (r == null) return _fail(UpdateTrouble.notSigned, fromFiles: true);
    if (!(r.version > current)) {
      return _fail(UpdateTrouble.notNewer, fromFiles: true);
    }
    final asset = r.assets[assetKey(b)];
    if (asset == null) {
      return _fail(UpdateTrouble.otherComputer, fromFiles: true);
    }
    final file =
        paths.where((p) => !p.endsWith('.json')).firstOrNull ??
        '$folder/${asset.file}';
    if (!File(file).existsSync()) {
      return _fail(UpdateTrouble.missingFile, fromFiles: true);
    }
    latest = r;
    preparing = true;
    notifyListeners();
    try {
      await checkAssetFile(file, asset);
    } on DownloadError catch (e) {
      log('update from files: ${e.detail}');
      preparing = false;
      return _fail(
        e.failure == DownloadFailure.disk
            ? UpdateTrouble.missingFile
            : UpdateTrouble.damaged,
        fromFiles: true,
      );
    }
    final dir = '$_updates/${r.version}';
    Directory(dir).createSync(recursive: true);
    File('$dir/release.json').writeAsStringSync(jsonEncode(r.json));
    await _unpack(file, dir, deleteAsset: false, fromFiles: true);
    _save();
  }

  Future<void> _unpack(
    String file,
    String dir, {
    required bool deleteAsset,
    required bool fromFiles,
  }) async {
    preparing = true;
    notifyListeners();
    try {
      ready = await unpackAsset(file, '$dir/bundle');
      log('update: ${latest!.version} is ready in $ready');
    } on Object catch (e) {
      log('update: $e');
      preparing = false;
      return _fail(UpdateTrouble.unpack, fromFiles: fromFiles);
    } finally {
      if (deleteAsset && File(file).existsSync()) File(file).deleteSync();
    }
    preparing = false;
    notifyListeners();
  }

  void _fail(UpdateTrouble t, {required bool fromFiles}) {
    trouble = t;
    troubleFromFiles = fromFiles;
    preparing = false;
    notifyListeners();
  }

  /// Starts the swap to the ready bundle and quits with [quit].
  Future<void> restart({required VoidCallback quit}) async {
    final r = ready;
    if (r == null) return;
    final tools = McsmRelease.find(executable: _executableIn(r))?.tools;
    await _swap(r, '$data/versions/$current', quit, tools: tools);
  }

  /// Starts the swap back to the kept version and quits with [quit].
  Future<void> goBack({required VoidCallback quit}) async {
    final k = kept;
    if (k == null) return;
    await _swap(k.bundle, '$data/versions/$current', quit);
  }

  Future<void> _swap(
    String from,
    String keep,
    VoidCallback quit, {
    String? tools,
  }) async {
    final b = bundle;
    final source = tools ?? McsmRelease.current?.tools;
    if (b == null || source == null) return;
    final helper = copyHelper(source, '$_updates/helper');
    final name = slashed(Platform.resolvedExecutable).split('/').last;
    final args = [
      'self-update',
      '--from=$from',
      '--into=$b',
      '--keep=$keep',
      '--wait=$pid',
      '--relaunch=${startPath(b, name: name)}',
      '--log=$_updates/self-update.log',
    ];
    log('update: starting $helper ${args.join(' ')}');
    await Process.start(helper, args, mode: ProcessStartMode.detached);
    quit();
  }

  /// The executable inside the bundle [b] that `McsmRelease.find` reads, or
  /// null for an AppImage.
  static String? _executableIn(String b) => b.endsWith('.app')
      ? '$b/Contents/MacOS/Lectern'
      : b.endsWith('.AppImage')
      ? null
      : '$b/${slashed(Platform.resolvedExecutable).split('/').last}';

  String? _readyBundle(ReleaseInfo r) {
    final d = Directory('$_updates/${r.version}/bundle');
    if (!d.existsSync()) return null;
    final e = d.listSync().firstOrNull;
    return e == null ? null : slashed(e.path);
  }

  void _load() {
    if (_loaded) return;
    _loaded = true;
    _cleanUp();
    _readKept();
    final f = File('$_updates/check.json');
    if (!f.existsSync()) return;
    try {
      final j = jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
      checked = DateTime.tryParse('${j['checked']}');
      final text = j['release'];
      if (text is! String) return;
      // A stored release is verified again. The data folder is open to
      // changes by hand.
      final r = ReleaseInfo.parse(text);
      if (r.version > current) {
        unawaited(
          verifySignature(r.json, keys).then((ok) {
            if (!ok || latest != null) return;
            latest = r;
            ready = _readyBundle(r);
            notifyListeners();
          }),
        );
      }
    } on Object catch (e) {
      log('update: $e in ${f.path}');
    }
  }

  void _save() {
    try {
      File('$_updates/check.json')
        ..parent.createSync(recursive: true)
        ..writeAsStringSync(
          jsonEncode({
            'checked': checked?.toIso8601String(),
            if (latest case final r?) 'release': jsonEncode(r.json),
          }),
        );
    } on FileSystemException catch (e) {
      log('update: $e');
    }
  }

  /// Deletes the downloads of versions up to the player's and the helper of
  /// the last swap.
  void _cleanUp() {
    final d = Directory(_updates);
    if (!d.existsSync()) return;
    for (final e in d.listSync().whereType<Directory>()) {
      final name = slashed(e.path).split('/').last;
      final v = PlayerVersion.tryParse(name);
      if (name != 'helper' && (v == null || v > current)) continue;
      try {
        e.deleteSync(recursive: true);
      } on FileSystemException {
        // The helper of a swap may still be running on Windows.
      }
    }
  }

  void _readKept() {
    final d = Directory('$data/versions');
    if (!d.existsSync()) return;
    for (final e in d.listSync().whereType<Directory>()) {
      final v = PlayerVersion.tryParse(slashed(e.path).split('/').last);
      final inside = e.listSync().firstOrNull;
      if (v == null || v == current || inside == null) continue;
      kept = (version: v, bundle: slashed(inside.path));
    }
  }
}

void _print(String line) {
  // ignore: avoid_print
  print('mcsm_player: $line');
}
