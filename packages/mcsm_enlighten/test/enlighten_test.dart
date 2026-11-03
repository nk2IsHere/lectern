import 'dart:io';

import 'package:mcsm_enlighten/mcsm_enlighten.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// Needs the extracted .enl files under the data dir and Minecraft2.exe
/// ($MCSM_S2_EXE, else s2/ beside the data dir; never in git); skips
/// without them.
void main() {
  final enl = File(mcsmPath('s2enl/adv_rivalTown.enl'));
  final exe = File(
    Platform.environment['MCSM_S2_EXE'] ??
        '${Directory(mcsmData()).parent.path}/s2/Minecraft2.exe',
  );
  test(
    'rivalTown lights up',
    () {
      final dirs = EnlightenScene.dirTableFromExe(exe.readAsBytesSync())!;
      final s = EnlightenScene.load(enl.readAsBytesSync(), dirs)!;
      expect(s.systemCount, 3);
      expect(s.system(2).width, 392);
      for (var i = 0; i < 3; i++) {
        s.setLights(i, [
          const EnlightenLight.directional(
            [-0.5143, -0.569, -0.6417],
            [1.2, 0.9747, 0.6878, 1.0],
            shadowed: true,
          ),
        ]);
      }
      for (var f = 0; f < 6; f++) {
        s.frame();
      }
      final out = s.output(2);
      final lit = [
        for (var i = 0; i < out.length ~/ 2; i += 4)
          out[i] | out[i + 1] | out[i + 2],
      ].where((v) => v != 0).length;
      expect(lit, greaterThan(50000));
      s.dispose();
    },
    skip: enl.existsSync() && exe.existsSync()
        ? false
        : 'needs the .enl files and Minecraft2.exe',
  );
}
