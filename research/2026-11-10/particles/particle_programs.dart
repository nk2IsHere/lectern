// Every Particle and ParticleForceLinearDepth program of the _mem pack at
// quality 0, one line each: effect, static and dynamic feature names, then
// per pass the vertex and pixel shader index and the pass's state words, and
// the DXVK checksum of each shader, so an oracle capture's draws can be named.
//   dart --packages=.dart_tool/package_config.json \
//     research/2026-11-10/particles/particle_programs.dart <s2> > programs.txt
import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:telltale/telltale.dart';

String _sum(List<int> dxbc) => [
  for (var i = 4; i < 20; i++) dxbc[i].toRadixString(16).padLeft(2, '0'),
].join();

void main(List<String> args) {
  final vfs = GameVfs.mount(GameInstall.open(args[0]));
  final f = vfs.resolve('MC2_pc_Shaders_mem.t3fxpack')!;
  final pack = FxPack.open(f.open(), s2ComputeEffects);
  for (final p in pack.programs) {
    final k = p.key;
    if (k.effect != 1 && k.effect != 2) continue;
    if (k.quality != 0) continue;
    final feats = [
      for (var b = 0; b < 52; b++)
        if (k.staticFeatures >> b & 1 != 0) s2FeatureDefines[b],
      for (var b = 0; b < 31; b++)
        if (k.dynamicFeatures >> b & 1 != 0) s2FeatureDefines[52 + b],
    ];
    final passes = [
      for (final s in p.passes)
        'v${s.vertex}:${_sum(pack.shaderBlob(s.vertex).dxbc)} '
            'p${s.pixel}:${s.pixel < 0 ? '-' : _sum(pack.shaderBlob(s.pixel).dxbc)} '
            'state=${s.state.map((w) => w.toRadixString(16)).join(',')} '
            'mask=${s.stateMask?.map((w) => w.toRadixString(16)).join(',')}',
    ];
    stdout.writeln(
      '${s2EffectNames[k.effect]} s${k.staticFeatures.toRadixString(16)} '
      'd${k.dynamicFeatures.toRadixString(16)} [${feats.join(' ')}] '
      'samplers=${p.samplers} ${passes.join(' | ')}',
    );
  }
}
