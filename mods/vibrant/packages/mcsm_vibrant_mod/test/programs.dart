import 'dart:isolate';

import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_shaders/prismarine_shaders.dart';

/// The interfaces of the mod's programs, whose probes include the parts of
/// prismarine_gi.
Map<String, ShaderRecord> modPrograms() {
  final gi = Isolate.resolvePackageUriSync(
    Uri.parse('package:prismarine_gi/prismarine_gi.dart'),
  )!;
  return {
    for (final MapEntry(:key, :value) in programRecords(
      'shaders',
      includes: [gi.resolve('../shaders/programs').toFilePath()],
    ).entries)
      key: ShaderRecord((value! as Map).cast<String, Object?>(), null),
  };
}
