/// Compares two S2 frame plans pass by pass and draw by draw: ours (built
/// from a session) against one replay_plan.py made from an oracle capture
/// (research/2026-11-03/s2r/replay_plan.py). Targets match by first use;
/// constant blocks by bytes, member by member when they differ.
library;

import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';

/// What a plan check found.
class S2PlanDiff {
  S2PlanDiff(this.index, {this.verbose = false});
  final S2ShaderIndex index;
  final bool verbose;
  final lines = <String>[];
  int same = 0, differ = 0;

  /// Ours-to-exe target names, fixed at first use.
  final _targets = <String, String>{};

  void _say(String s) => lines.add(s);

  bool _check(String what, Object? ours, Object? exe) {
    if ('$ours' == '$exe') {
      same++;
      return true;
    }
    differ++;
    _say('  $what: ours $ours, exe $exe');
    return false;
  }

  String _name(S2PassPlan p) => switch (p) {
    S2RenderPassPlan(:final draws) =>
      '${p.name} [${draws.isEmpty ? '-' : '${draws[0].vertex}/${draws[0].pixel}'} ×${draws.length}]',
    S2DispatchPlan(:final shader, :final groups) =>
      '${p.name} [$shader $groups]',
  };

  String _key(S2PassPlan p) => switch (p) {
    S2RenderPassPlan(:final draws) =>
      draws.isEmpty ? 'r' : 'r${draws[0].vertex}/${draws[0].pixel}',
    S2DispatchPlan(:final shader) => 'c$shader',
  };

  /// Aligns [ours] with [exe] in order (a pass the other lacks is reported
  /// and skipped) and compares the aligned pairs.
  void compare(S2FramePlan ours, S2FramePlan exe) {
    var i = 0, j = 0;
    while (i < ours.passes.length || j < exe.passes.length) {
      if (i < ours.passes.length &&
          j < exe.passes.length &&
          _key(ours.passes[i]) == _key(exe.passes[j])) {
        _pass(ours, exe, ours.passes[i++], exe.passes[j++]);
        continue;
      }
      // The nearer next match decides which side has the extra pass.
      final ki = i < ours.passes.length ? _key(ours.passes[i]) : null;
      var ahead = -1;
      for (var k = j; k < exe.passes.length && k < j + 40; k++) {
        if (_key(exe.passes[k]) == ki) {
          ahead = k;
          break;
        }
      }
      if (ahead < 0 && i < ours.passes.length) {
        differ++;
        _say('ours only: ${_name(ours.passes[i++])}');
      } else {
        differ++;
        _say('exe only:  ${_name(exe.passes[j++])}');
      }
    }
  }

  void _pass(S2FramePlan ours, S2FramePlan exe, S2PassPlan a, S2PassPlan b) {
    _say('${_name(a)} ~ ${b.name}');
    switch ((a, b)) {
      case (final S2RenderPassPlan x, final S2RenderPassPlan y):
        _check('colors', x.colors.length, y.colors.length);
        for (var k = 0; k < x.colors.length && k < y.colors.length; k++) {
          _attachment('color$k', ours, exe, x.colors[k], y.colors[k]);
        }
        if (x.depth != null || y.depth != null) {
          _check('depth', x.depth != null, y.depth != null);
          if (x.depth != null && y.depth != null) {
            _attachment('depth', ours, exe, x.depth!, y.depth!);
          }
        }
        _check('draws', x.draws.length, y.draws.length);
        for (var k = 0; k < x.draws.length && k < y.draws.length; k++) {
          _draw(ours, exe, x.draws[k], y.draws[k]);
        }
      case (final S2DispatchPlan x, final S2DispatchPlan y):
        _check('groups', x.groups, y.groups);
        _check('indirect', x.indirect != null, y.indirect != null);
        _resources('cs', x.shader, ours, exe, x.resources, y.resources);
      default:
        _check('kind', a.runtimeType, b.runtimeType);
    }
  }

  void _target(
    String what,
    S2FramePlan ours,
    S2FramePlan exe,
    String a,
    String b,
  ) {
    final had = _targets[a];
    if (had == null) {
      _targets[a] = b;
      final sa = ours.targets[a], sb = exe.targets[b];
      _check(
        '$what $a spec',
        sa == null
            ? null
            : '${sa.width}x${sa.height} ${sa.format} L${sa.layers} M${sa.mips} S${sa.samples}',
        sb == null
            ? null
            : '${sb.width}x${sb.height} ${sb.format} L${sb.layers} M${sb.mips} S${sb.samples}',
      );
    } else {
      _check('$what target', '$a→$had', '$a→$b');
    }
  }

  void _attachment(
    String what,
    S2FramePlan ours,
    S2FramePlan exe,
    S2Attachment a,
    S2Attachment b,
  ) {
    _target(what, ours, exe, a.target, b.target);
    _check('$what mip/layer', [a.mip, a.layer], [b.mip, b.layer]);
  }

  void _draw(S2FramePlan ours, S2FramePlan exe, S2DrawPlan a, S2DrawPlan b) {
    final at = '${a.label}~${b.label}';
    _check('$at shaders', '${a.vertex}/${a.pixel}', '${b.vertex}/${b.pixel}');
    _check('$at viewport', a.viewport, b.viewport);
    _check('$at stencil', a.stencilRef, b.stencilRef);
    _check('$at state', _state(a.state), _state(b.state));
    _check('$at geometry', _geometry(a.geometry), _geometry(b.geometry));
    _resources(
      '$at vs',
      a.vertex,
      ours,
      exe,
      a.vertexResources,
      b.vertexResources,
    );
    if (a.pixel != null) {
      _resources(
        '$at ps',
        a.pixel!,
        ours,
        exe,
        a.pixelResources,
        b.pixelResources,
      );
    }
  }

  String _state(S2DrawState s) =>
      '${s.cull} ccw${s.frontCounterClockwise} z${s.depthTest}/${s.depthWrite}/${s.depthFunc} '
      'bias${[s.depthBias, s.slopeScaledDepthBias, s.depthBiasClamp]} ${s.topology} '
      '${[for (final b in s.blends) b.enabled ? '${b.color}${b.alpha}m${b.writeMask}' : 'off m${b.writeMask}']}';

  String _geometry(S2Geometry g) => switch (g) {
    S2MeshGeometry(
      :final mesh,
      :final ibuffer,
      :final firstIndex,
      :final indexCount,
      :final instances,
    ) =>
      'mesh $mesh ib$ibuffer $firstIndex+$indexCount ×$instances',
    S2InlineGeometry(
      :final stride,
      :final vertexCount,
      :final instances,
      :final bytes,
    ) =>
      'inline $stride×$vertexCount ×$instances ${bytes.length}B',
    S2ScreenGeometry(:final vertexCount, :final instances) =>
      'screen $vertexCount ×$instances',
  };

  void _resources(
    String at,
    String shader,
    S2FramePlan ours,
    S2FramePlan exe,
    S2Resources a,
    S2Resources b,
  ) {
    for (final name in {...a.blocks.keys, ...b.blocks.keys}) {
      final x = a.blocks[name], y = b.blocks[name];
      if (x == null || y == null) {
        _check('$at block $name', x != null, y != null);
        continue;
      }
      _block('$at $name', name, x, y);
    }
    for (final name in {...a.textures.keys, ...b.textures.keys}) {
      final x = a.textures[name], y = b.textures[name];
      if (x is S2TargetTexture && y is S2TargetTexture) {
        _target('$at $name', ours, exe, x.target, y.target);
        _check(
          '$at $name range',
          [x.mip, x.mips, x.layer, x.layers],
          [y.mip, y.mips, y.layer, y.layers],
        );
      } else {
        _check('$at texture $name', _tex(x), _tex(y));
      }
    }
    for (final s in {...a.samplers.keys, ...b.samplers.keys}) {
      _check(
        '$at sampler $s',
        _sampler(a.samplers[s]),
        _sampler(b.samplers[s]),
      );
    }
    for (final name in {...a.storage.keys, ...b.storage.keys}) {
      final x = a.storage[name], y = b.storage[name];
      if (x is S2ImageRef && y is S2ImageRef) {
        _target('$at $name', ours, exe, x.target, y.target);
        _check('$at $name mip/layer', [x.mip, x.layer], [y.mip, y.layer]);
      } else {
        _check('$at storage $name', x?.runtimeType, y?.runtimeType);
      }
    }
  }

  String? _tex(S2TextureRef? t) => switch (t) {
    null => null,
    S2FileTexture(:final stem, :final srgb) =>
      'file $stem${srgb ? ' srgb' : ''}',
    S2TargetTexture(:final target) => 'target $target',
    S2BufferTexture(:final format, :final bytes) =>
      'buffer $format ${bytes.length}B',
    S2ConstantTexture(:final format, :final texel) => 'constant $format $texel',
    S2BufferTextureRef(:final ref) =>
      'bufferRef ${ref.buffer}+${ref.offset} ${ref.format}',
  };

  String? _sampler(S2SamplerState? s) => s == null
      ? null
      : '${s.minLinear}/${s.magLinear}/${s.mipLinear} ${s.address} a${s.anisotropy} ${s.compare} '
            'lod${[s.minLod, s.maxLod, s.lodBias]}';

  void _block(String at, String name, Uint8List x, Uint8List y) {
    final param = index.shaders.values
        .expand((s) => s.blocks)
        .where((b) => b.name == name)
        .firstOrNull
        ?.parameter;
    final members = param == null ? null : index.members[param];
    final xu = Uint32List.sublistView(x, 0, x.length ~/ 4);
    final yu = Uint32List.sublistView(y, 0, y.length ~/ 4);
    final n = xu.length < yu.length ? xu.length : yu.length;
    final bad = <String>{};
    for (var k = 0; k < n; k++) {
      if (xu[k] == yu[k]) continue;
      String? owner;
      var best = -1;
      for (final MapEntry(:key, :value)
          in (members ?? const <String, S2Member>{}).entries) {
        if (value.offset <= k && value.offset > best) {
          (best, owner) = (value.offset, key);
        }
      }
      bad.add(owner ?? '#$k');
    }
    if (bad.isEmpty && x.length == y.length) {
      same++;
      return;
    }
    differ++;
    _say('  $at: ${x.length}/${y.length} bytes, differ in ${bad.join(', ')}');
    if (verbose) {
      final xf = Float32List.sublistView(x, 0, n * 4),
          yf = Float32List.sublistView(y, 0, n * 4);
      for (var k = 0; k < n; k++) {
        if (xu[k] != yu[k]) {
          _say('    [$k] ours ${xf[k]} exe ${yf[k]}');
        }
      }
    }
  }
}
