// Synthetic installs of the base seasons for the setup's tests.
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_setup/mcsm_setup.dart';
import 'package:telltale/testing.dart';

/// The smallest exe with a PE header, an MZ header that points to `PE\0\0`.
final peStub = Uint8List(0x48)
  ..setAll(0, [0x4D, 0x5A])
  ..buffer.asByteData().setUint32(0x3c, 0x40, Endian.little)
  ..setAll(0x40, [0x50, 0x45, 0, 0]);

/// The archive of [season] that each boot descriptor registers.
String archiveOf(GameProfile season, String descriptor) =>
    '${season.archivePrefix}pc_'
    '${descriptor.substring('_resdesc_50_'.length, descriptor.length - 4)}'
    '_data.ttarch2';

/// Writes an install of [season] into [dir], its exe with a PE header and
/// `Archives/` with each boot descriptor and its archive of one file.
String fakeInstall(String dir, {GameProfile? season}) {
  season ??= baseProfile('s1');
  buildFakeInstall(
    dir,
    profile: season,
    archives: {
      for (final d in bootDescriptors)
        archiveOf(season, d): {'a.txt': Uint8List.fromList('a'.codeUnits)},
    },
    resdescs: {
      for (final (i, d) in bootDescriptors.indexed)
        d: resdescSource(
          name: d.substring(12, d.length - 4),
          priority: i,
          mode: 'constant',
          archives: [archiveOf(season, d)],
        ),
    },
  );
  File('$dir/${season.exeName}').writeAsBytesSync(peStub);
  return dir;
}

/// Writes the Mac version of [season] into [dir], an app bundle whose
/// resources hold the archives and no exe.
String fakeMacInstall(String dir, {GameProfile? season}) {
  season ??= baseProfile('s2');
  final archives = Directory(
    '$dir/Minecraft Story Mode.app/Contents/Resources/Archives',
  )..createSync(recursive: true);
  File(
    '${archives.path}/${season.archivePrefix}mac_Boot_data.ttarch2',
  ).writeAsBytesSync(
    wrapNctt(buildTta4({'a.txt': Uint8List.fromList('a'.codeUnits)})),
  );
  return dir;
}

/// A registry of fixed values, `<key>|<name>` to a value, and fixed
/// subkeys.
final class FakeRegistry implements RegistryReader {
  FakeRegistry(this.values, [this.keys = const {}]);

  final Map<String, String> values;
  final Map<String, List<String>> keys;

  @override
  String? value(String key, String name) => values['$key|$name'];

  @override
  List<String> subkeys(String key) => keys[key] ?? const [];
}
