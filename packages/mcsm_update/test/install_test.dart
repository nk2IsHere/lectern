import 'dart:io';

import 'package:mcsm_update/mcsm_update.dart';
import 'package:test/test.dart';

void main() {
  test('the installed bundle and its asset on each OS', () {
    expect(
      installedBundle(
        executable: '/Applications/Lectern.app/Contents/MacOS/Lectern',
        os: 'macos',
      ),
      '/Applications/Lectern.app',
    );
    expect(
      installedBundle(
        executable: r'C:\Games\Lectern\Lectern.exe',
        os: 'windows',
      ),
      'C:/Games/Lectern',
    );
    expect(
      installedBundle(
        executable: '/opt/Lectern/lectern',
        os: 'linux',
        environment: {},
      ),
      '/opt/Lectern',
    );
    expect(
      installedBundle(
        executable: '/tmp/.mount_LectAb/lectern',
        os: 'linux',
        environment: {'APPIMAGE': '/home/a/Lectern-0.1.0-linux-x64.AppImage'},
      ),
      '/home/a/Lectern-0.1.0-linux-x64.AppImage',
    );
    for (final cpu in ['x64', 'arm64']) {
      expect(
        assetKey('/Applications/Lectern.app', os: 'macos', cpu: cpu),
        'macos-universal',
      );
      expect(
        assetKey('C:/Games/Lectern', os: 'windows', cpu: cpu),
        'windows-$cpu',
      );
      expect(
        assetKey('/home/a/Lectern.AppImage', os: 'linux', cpu: cpu),
        'linux-$cpu',
      );
      expect(
        assetKey('/opt/Lectern', os: 'linux', cpu: cpu),
        'linux-$cpu-tarball',
      );
    }
    expect(
      startPath('/Applications/Lectern.app', name: 'Lectern', os: 'macos'),
      '/Applications/Lectern.app',
    );
    expect(
      startPath('/opt/Lectern', name: 'lectern', os: 'linux'),
      '/opt/Lectern/lectern',
    );
    expect(
      startPath('/a/L.AppImage', name: 'lectern', os: 'linux'),
      '/a/L.AppImage',
    );
  });

  test('the asset of this computer is the one of its CPU', () {
    final cpu = runningCpu();
    expect(cpu, anyOf('x64', 'arm64'));
    expect(assetKey('/opt/Lectern', os: 'linux'), 'linux-$cpu-tarball');
    expect(assetKey('C:/Games/Lectern', os: 'windows'), 'windows-$cpu');
  });

  test('a translocated app cannot be replaced', () {
    expect(
      whyNotReplaceable(
        '/private/var/folders/x/AppTranslocation/y/d/Lectern.app',
      ),
      'translocated',
    );
  });

  group('unpacking', () {
    late Directory dir;
    setUp(() {
      dir = Directory.systemTemp.createTempSync('mcsm-unpack-');
      File('${dir.path}/src/Lectern/data/bundle.json')
        ..createSync(recursive: true)
        ..writeAsStringSync('{}');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    test('a tarball gives its folder', () async {
      final tar = '${dir.path}/L.tar.gz';
      expect(
        Process.runSync('tar', [
          '-czf',
          tar,
          '-C',
          '${dir.path}/src',
          'Lectern',
        ]).exitCode,
        0,
      );
      final b = await unpackAsset(tar, '${dir.path}/out');
      expect(b, endsWith('/out/Lectern'));
      expect(File('$b/data/bundle.json').existsSync(), isTrue);
    });

    test('an AppImage is its own bundle', () async {
      final image = File('${dir.path}/L.AppImage')..writeAsStringSync('x');
      final b = await unpackAsset(image.path, '${dir.path}/out');
      expect(File(b).readAsStringSync(), 'x');
      expect(File(b).statSync().mode & 0x40, isNot(0));
    }, testOn: '!windows');

    test('a disk image gives its app without quarantine', () async {
      Directory(
        '${dir.path}/dmg/Lectern.app/Contents',
      ).createSync(recursive: true);
      final dmg = '${dir.path}/L.dmg';
      final made = Process.runSync('hdiutil', [
        'create',
        '-quiet',
        '-volname',
        'L',
        '-srcfolder',
        '${dir.path}/dmg',
        '-format',
        'UDZO',
        dmg,
      ]);
      expect(made.exitCode, 0, reason: '${made.stderr}');
      Process.runSync('xattr', [
        '-w',
        'com.apple.quarantine',
        '0081;0;Test;',
        dmg,
      ]);
      final b = await unpackAsset(dmg, '${dir.path}/out');
      expect(b, endsWith('/out/Lectern.app'));
      final attrs = Process.runSync('xattr', ['-r', b]).stdout as String;
      expect(attrs, isNot(contains('quarantine')));
    }, testOn: 'mac-os');
  });

  test('the helper is the tools without impellerc', () {
    final dir = Directory.systemTemp.createTempSync('mcsm-helper-');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (final f in [
      'bin/mcsm',
      'bin/impellerc',
      'bin/shader_lib/a.glsl',
      'lib/libx.so',
    ]) {
      File('${dir.path}/tools/$f')
        ..createSync(recursive: true)
        ..writeAsStringSync(f);
    }
    final exe = copyHelper('${dir.path}/tools', '${dir.path}/helper');
    expect(File(exe).readAsStringSync(), 'bin/mcsm');
    expect(File('${dir.path}/helper/lib/libx.so').existsSync(), isTrue);
    expect(File('${dir.path}/helper/bin/impellerc').existsSync(), isFalse);
    expect(
      Directory('${dir.path}/helper/bin/shader_lib').existsSync(),
      isFalse,
    );
  }, testOn: '!windows');
}
