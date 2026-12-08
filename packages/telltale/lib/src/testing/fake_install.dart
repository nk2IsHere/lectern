import 'dart:io';
import 'dart:typed_data';

import '../game/profile.dart';
import '../io/game_install.dart';
import 'archive_writer.dart';
import 'base_seasons.dart';

/// A synthetic install: exe stub, NCTT archives, plain-source resource
/// descriptors. [profile] is the base's first season by default.
GameInstall buildFakeInstall(
  String dir, {
  GameProfile? profile,
  required Map<String, Map<String, Uint8List>> archives,
  required Map<String, String> resdescs,
}) {
  profile ??= baseProfiles().first;
  Directory('$dir/Archives').createSync(recursive: true);
  File('$dir/${profile.exeName}').writeAsBytesSync(const [0x4D, 0x5A]);
  archives.forEach(
    (name, files) => File(
      '$dir/Archives/$name',
    ).writeAsBytesSync(wrapNctt(buildTta4(files))),
  );
  resdescs.forEach(
    (name, src) => File('$dir/Archives/$name').writeAsStringSync(src),
  );
  return GameInstall.open(dir, season: profile);
}

/// Source text of one resource descriptor, in the shipped files' shape.
String resdescSource({
  required String name,
  String? setName,
  required int priority,
  required String mode,
  String destination = '<>',
  int descriptionPriority = 0,
  required List<String> archives,
}) {
  return [
    'local set = {}',
    'set.name = "$name"',
    'set.setName = "${setName ?? name}"',
    'set.logicalName = "<$name>"',
    'set.logicalDestination = "$destination"',
    'set.priority = $priority',
    'set.enableMode = "$mode"',
    'set.version = "trunk"',
    'set.descriptionPriority = $descriptionPriority',
    'set.gameDataPriority = 0',
    'set.gameDataArchives = {',
    for (final a in archives) '    _currentDirectory .. "$a",',
    '}',
    'RegisterSetDescription(set)',
  ].join('\r\n');
}
