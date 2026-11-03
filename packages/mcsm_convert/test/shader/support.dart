import 'dart:io';

import 'package:mcsm_convert/mcsm_convert.dart';
import 'package:telltale/telltale.dart';
import 'package:test/test.dart';

import 'dxbc_asm.dart';

export 'dxbc_asm.dart';

/// impellerc from `IMPELLERC` or `$MCSM_FLUTTER`'s engine cache, or null.
String? impellerc() {
  final env = Platform.environment;
  if (env['IMPELLERC'] case final p? when File(p).existsSync()) return p;
  final flutter = env['MCSM_FLUTTER'];
  if (flutter == null) return null;
  final host = Platform.isMacOS
      ? 'darwin-x64'
      : Platform.isLinux
      ? 'linux-x64'
      : 'windows-x64';
  final p = '$flutter/bin/cache/artifacts/engine/$host/impellerc';
  return File(p).existsSync() ? p : null;
}

/// Bindings the test shaders use: BufferCamera at cb0, BufferPost at cb1,
/// sPostInput0 (111) at t0 with s0, sLightMap0 (87) at t1 with s1, the
/// light grid (78) at t2, sEVSMShadow0 (81) at t3 with s2.
const testBindings = [
  FxBinding(0, 168, 0, null),
  FxBinding(13, 184, 1, null),
  FxBinding(111, 0, 0, 0),
  FxBinding(87, 0, 1, 1),
  FxBinding(78, 0, 2, null),
  FxBinding(81, 0, 3, 2),
];

/// A pixel shader with four temps, cb0/cb1, a float input v0 and output o0,
/// around the instructions [body] writes.
Asm pixelShader(void Function(Asm a) body, {void Function(Asm a)? decl}) {
  final a = Asm(DxStage.pixel)
    ..input('TEXCOORD', 0)
    ..output('SV_Target', 0, sv: 0)
    ..dclCb(0, 4)
    ..dclCb(1, 4);
  decl?.call(a);
  a
    ..dclInputPs(0, 'xyzw')
    ..dclOutput(0)
    ..dclTemps(4);
  body(a);
  a.ins(DxOp.mov, [Asm.o(0), Asm.rs(0)]);
  a.ins(DxOp.ret, []);
  return a;
}

/// Translates [a] and, when impellerc is present, compiles the GLSL for
/// Metal and Vulkan; returns the shader.
GlslShader translateAndCompile(
  Asm a, {
  List<FxBinding> bindings = testBindings,
  List<String> targets = const ['--metal-desktop', '--vulkan'],
}) {
  final g = translateDxbc(a.build(), bindings);
  final imp = impellerc();
  if (imp != null) {
    final dir = Directory.systemTemp.createTempSync('dxbc_glsl');
    try {
      final f = File('${dir.path}/s.${g.inputType}')
        ..writeAsStringSync(g.source);
      for (final target in targets) {
        final r = Process.runSync(imp, [
          target,
          '--input=${f.path}',
          '--input-type=${g.inputType}',
          '--sl=${f.path}.out',
          '--spirv=${f.path}.spv',
        ]);
        expect(
          r.exitCode,
          0,
          reason: '$target:\n${r.stdout}${r.stderr}\n${g.source}',
        );
      }
    } finally {
      dir.deleteSync(recursive: true);
    }
  }
  return g;
}

/// The body lines of [g] without indentation.
List<String> bodyLines(GlslShader g) {
  final s = g.source;
  final start = s.indexOf('void shaderMain() {');
  final end = s.indexOf('void main() {');
  return s.substring(start, end).split('\n').map((l) => l.trim()).toList();
}

/// Expects [g]'s body to hold [line] exactly.
void expectLine(GlslShader g, String line) =>
    expect(bodyLines(g), contains(line), reason: g.source);
