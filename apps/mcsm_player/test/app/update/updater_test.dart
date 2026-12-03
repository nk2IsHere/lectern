import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/update/update_rows.dart';
import 'package:mcsm_player/src/app/update/updater.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_update/mcsm_update.dart';

import 'update_support.dart';

void main() {
  late Directory tmp;
  late List<String> keys;
  var now = DateTime(2026, 12, 3, 14, 2);
  setUpAll(() async => keys = [await publicKeyOf(testSeed)]);
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('mcsm-updater-');
    Directory('${tmp.path}/apps/Lectern').createSync(recursive: true);
    now = DateTime(2026, 12, 3, 14, 2);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Updater updater(TestServer s, {String current = '0.1.0'}) => Updater(
    data: '${tmp.path}/data',
    current: PlayerVersion.tryParse(current),
    bundle: '${tmp.path}/apps/Lectern',
    keys: keys,
    url: s.url('/release.json'),
    now: () => now,
  )..log = (_) {};

  T row<T extends UiSetting>(Updater u, String id) =>
      updateRows(
            u,
            checkOn: true,
            onCheckOn: (_) {},
            game: '${tmp.path}/game',
            quit: () {},
          ).firstWhere((r) => r.id == id)
          as T;

  test('the daily check finds a newer release once a day', () async {
    final b = bundleTarball('0.2.0');
    final s = await TestServer.start({});
    addTearDown(s.server.close);
    s.routes['/release.json'] = utf8.encode(
      await releaseText('0.2.0', b, url: '${s.url('/b')}'),
    );
    final u = updater(s);
    await u.menuOpened(enabled: true);
    expect(u.latest!.version.toString(), '0.2.0');
    expect(newVersionLine(u, checkOn: true), 'Version 0.2.0 is available');
    expect(newVersionLine(u, checkOn: false), isNull);
    await u.menuOpened(enabled: true);
    expect(s.requests, 1);
    now = now.add(const Duration(days: 1));
    await u.menuOpened(enabled: true);
    expect(s.requests, 2);
    // A new start reads the stored release without a request.
    final again = updater(s);
    await again.menuOpened(enabled: true);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(again.latest!.version.toString(), '0.2.0');
    expect(s.requests, 2);
  });

  test('the check is off by the pref and quiet when it fails', () async {
    final s = await TestServer.start({});
    addTearDown(s.server.close);
    final u = updater(s);
    await u.menuOpened(enabled: false);
    expect(s.requests, 0);
    await u.menuOpened(enabled: true);
    expect(s.requests, 1);
    expect(u.latest, isNull);
    expect(u.failure, CheckFailure.server);
    expect(updateCheckOn(const {}), isTrue);
    expect(updateCheckOn(const {updateCheckKey: '0'}), isFalse);
  });

  test('an equal or older release is no update', () async {
    for (final v in ['0.1.0', '0.0.9']) {
      final s = await TestServer.start({
        '/release.json': utf8.encode(await releaseText(v, const [1])),
      });
      final u = updater(s);
      await u.checkNow();
      expect(u.latest, isNull);
      expect(u.upToDate, isTrue);
      final r = row<UiSettingButton>(u, 'update');
      expect(r.action, 'Check Now');
      expect(
        r.description,
        'Lectern 0.1.0 is the newest version. The last check was on 3 '
        'December at 14:02.',
      );
      await s.server.close();
    }
  });

  test('a download makes the bundle ready and Restart to Update', () async {
    final b = bundleTarball('0.2.0');
    final s = await TestServer.start({'/b': b});
    addTearDown(s.server.close);
    s.routes['/release.json'] = utf8.encode(
      await releaseText('0.2.0', b, url: '${s.url('/b')}'),
    );
    final u = updater(s);
    await u.checkNow();
    expect(row<UiSettingButton>(u, 'update').action, 'Download');
    expect(
      row<UiSettingButton>(u, 'update').actions.single.label,
      'Release Notes',
    );
    await u.download();
    expect(u.trouble, isNull);
    expect(u.ready, endsWith('/updates/0.2.0/bundle/Lectern'));
    expect(File('${u.ready}/data/bundle.json').existsSync(), isTrue);
    expect(row<UiSettingButton>(u, 'update').action, 'Restart to Update');
    // The downloaded file goes once it is unpacked.
    expect(Directory('${tmp.path}/data/updates/0.2.0').listSync().length, 2);
  });

  test('a bundle whose SHA-256 differs is refused', () async {
    final b = bundleTarball('0.2.0');
    final s = await TestServer.start({
      '/b': [...b]..[10] ^= 1,
    });
    addTearDown(s.server.close);
    s.routes['/release.json'] = utf8.encode(
      await releaseText('0.2.0', b, url: '${s.url('/b')}'),
    );
    final u = updater(s);
    await u.checkNow();
    await u.download();
    expect(u.trouble, UpdateTrouble.damaged);
    expect(u.ready, isNull);
    final r = row<UiSettingButton>(u, 'update');
    expect(r.action, 'Download');
    expect(r.description, contains('Lectern deleted it'));
  });

  test('an update from files checks them as a download', () async {
    final s = await TestServer.start({});
    addTearDown(s.server.close);
    final b = bundleTarball('0.2.0');
    final dir = Directory('${tmp.path}/usb')..createSync();
    File(
      '${dir.path}/release.json',
    ).writeAsStringSync(await releaseText('0.2.0', b));
    File('${dir.path}/Lectern-0.2.0-here.tar.gz').writeAsBytesSync(b);
    final u = updater(s);
    await u.fromFiles(['${dir.path}/release.json']);
    expect(u.ready, endsWith('/updates/0.2.0/bundle/Lectern'));

    final other = updater(s, current: '0.2.0');
    await other.fromFiles(['${dir.path}/Lectern-0.2.0-here.tar.gz']);
    expect(other.trouble, UpdateTrouble.notNewer);
    expect(
      row<UiSettingButton>(other, 'updateFromFile').description,
      contains('not newer'),
    );

    File('${dir.path}/release.json').writeAsStringSync(
      await releaseText('0.2.0', b, seed: base64.encode(List.filled(32, 9))),
    );
    final third = updater(s);
    await third.fromFiles(['${dir.path}/release.json']);
    expect(third.trouble, UpdateTrouble.notSigned);
    expect(third.ready, isNull);
  });

  test('a kept version offers Go Back', () async {
    final s = await TestServer.start({});
    addTearDown(s.server.close);
    Directory(
      '${tmp.path}/data/versions/0.0.9/Lectern',
    ).createSync(recursive: true);
    final u = updater(s);
    await u.menuOpened(enabled: false);
    final r = row<UiSettingButton>(u, 'goBack');
    expect(r.action, 'Go Back to 0.0.9');
  });

  test('a checkout does not update itself', () {
    final u = Updater(data: '${tmp.path}/data', bundle: null)..log = (_) {};
    u.latest = ReleaseInfo.parse(
      jsonEncode({'version': '9.0.0', 'assets': {}}),
    );
    final rows = updateRows(
      u,
      checkOn: true,
      onCheckOn: (_) {},
      game: tmp.path,
      quit: () {},
    );
    final r = rows.firstWhere((r) => r.id == 'update');
    expect(r.disabled, contains('source code'));
  });
}
