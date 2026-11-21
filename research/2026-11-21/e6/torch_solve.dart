// torch_solve.dart: Fred Town's torch light solved by the port's Enlighten, unshadowed and with the
// exe's own duster words (torch_gdb.sh's read-back copies), each against the exe's maps of the same
// frame (torch_rdc.sh): per system the RGBM-decoded irradiance summed, the least-squares scale from
// ours to the exe's, and the mean absolute difference. Copy into packages/mcsm_enlighten/tool/ and
// dart run tool/torch_solve.dart <enlighten/adv_underneathFredTown> <rdc maps dir> <system 0..3 word
// files, comma-separated> x y z radius r g b (the light as the exe's gather has it).
import 'dart:io';
import 'dart:typed_data';

import 'package:mcsm_enlighten/mcsm_enlighten.dart';

void main(List<String> a) {
  final s = EnlightenScene.open(a[0])!;
  final x = double.parse(a[3]),
      y = double.parse(a[4]),
      z = double.parse(a[5]),
      r = double.parse(a[6]);
  final c = [double.parse(a[7]), double.parse(a[8]), double.parse(a[9])];
  void frames(int n) {
    for (var f = 0; f < n; f++) {
      s
        ..wait()
        ..clearLights()
        ..addPoint(x, y, z, c[0], c[1], c[2], radius: r)
        ..commitLights()
        ..begin();
    }
    s.wait();
  }

  List<double> lum(Uint8List o, int n) => [
    for (var k = 0; k < n; k++)
      (o[4 * k] + o[4 * k + 1] + o[4 * k + 2]) /
          3 /
          255 *
          o[4 * k + 3] /
          255 *
          8,
  ];

  final exe = <List<double>>[];
  for (var i = 0; i < s.systems.length; i++) {
    final w = s.systems[i].width, h = s.systems[i].height;
    final f = File('${a[1]}/map_${w}x${h}_l0.bin');
    exe.add(f.existsSync() ? lum(f.readAsBytesSync(), w * h) : const []);
  }
  void report(String tag) {
    for (var i = 0; i < s.systems.length; i++) {
      final n = s.systems[i].width * s.systems[i].height;
      final o = lum(s.output(i), n);
      if (exe[i].isEmpty) {
        stdout.writeln('\n$tag sys $i no exe map');
        continue;
      }
      var se = 0.0, so = 0.0, sxy = 0.0, sxx = 0.0, d = 0.0;
      for (var k = 0; k < n; k++) {
        se += exe[i][k];
        so += o[k];
        sxy += exe[i][k] * o[k];
        sxx += o[k] * o[k];
      }
      final scale = sxx == 0 ? 0 : sxy / sxx;
      for (var k = 0; k < n; k++) {
        d += (exe[i][k] - o[k]).abs();
      }
      stdout.writeln(
        '\n$tag sys $i exe sum ${se.toStringAsFixed(1)} ours ${so.toStringAsFixed(1)} fit scale ${scale.toStringAsFixed(3)} mean abs diff ${(d / n).toStringAsFixed(4)}',
      );
    }
  }

  frames(20);
  report('unshadowed');
  for (var i = 0; i < s.systems.length; i++) {
    final need = 4 * ((s.dusterPoints(i).length ~/ 8 + 31) >> 5);
    final w = File(a[2].split(',')[i]).readAsBytesSync();
    s.setDust(0, i, Uint8List.sublistView(w, 0, need));
  }
  frames(20);
  report('exe words');
  s.dispose();
}
