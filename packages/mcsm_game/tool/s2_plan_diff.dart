/// Compares two S2 frame plans pass by pass and draw by draw: ours (built
/// from a session) against one replay_plan.py made from an oracle capture
/// (the s2r research tools' replay_plan.py). Targets match by first use;
/// constant blocks by bytes, member by member when they differ.
library;

import 'dart:typed_data';

import 'package:mcsm_look/mcsm_look.dart';

/// Members the exe never writes, so their bytes are stale stack or last
/// frame's (formats/s2/frame.md "Frame constant buffers", lighting.md
/// "BufferShadow", shaders.md "Per-draw constant buffers").
///
/// A `.w` suffix names only the fourth lane of each element: the RGB
/// tonemap coefficients fill x, y, z per channel and leave w.
const s2Uninitialised = {
  // CS_ApplySkinning's BufferMesh: only the counts and strides are written.
  'BufferMesh.sMeshSrcVertexUVStride',
  'BufferMesh.sMeshNormal0SrcOffset',
  'BufferMesh.sMeshNormal1SrcOffset',
  'BufferMesh.sMeshNormal2SrcOffset',
  'BufferMesh.sMeshTexCoord0SrcOffset',
  'BufferMesh.sMeshTexCoord1SrcOffset',
  'BufferMesh.sMeshColor0SrcOffset',
  'BufferMesh.sMeshColor1SrcOffset',
  'BufferMesh.sMeshNormal0DstOffset',
  'BufferMesh.sMeshNormal1DstOffset',
  'BufferMesh.sMeshNormal2DstOffset',
  'BufferMesh.sMeshTexCoord0DstOffset',
  'BufferMesh.sMeshTexCoord1DstOffset',
  'BufferMesh.sMeshColor0DstOffset ',
  'BufferMesh.sMeshColor1DstOffset ',
  'BufferPost.sDofStrength',
  'BufferPost.sTonemapRGBToeCoeffs.w',
  'BufferPost.sTonemapRGBShoulderCoeffs.w',
  'BufferPost.sTonemapRGBCutoffs.w',
  'BufferPost.sTonemapRGBFarToeCoeffs.w',
  'BufferPost.sTonemapRGBFarShoulderCoeffs.w',
  'BufferPost.sTonemapRGBFarCutoffs.w',
  'BufferShadow.sShadowMinDepth',
  'BufferShadow.sShadowMaxDepth',
  'BufferObject.sReflectionIntensityShadow',
};

/// What a plan check found.
class S2PlanDiff {
  S2PlanDiff(
    this.index, {
    this.verbose = false,
    this.hideMissing = false,
    this.ignore = s2Uninitialised,
  });
  final S2ShaderIndex index;
  final bool verbose;

  /// Leave out passes only one side has (another pass group not built yet).
  final bool hideMissing;

  /// `Block.member` names whose bytes the exe never writes, left out.
  final Set<String> ignore;
  final lines = <String>[];
  int same = 0, differ = 0;

  /// Per aligned pass: exe pass name, same and differ counts.
  final passes = <(String, int, int)>[];

  /// Ours-to-exe target names, fixed at first use.
  final _targets = <String, String>{};

  /// Ours-to-exe target names as the comparison paired them.
  Map<String, String> get targetPairs => Map.unmodifiable(_targets);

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
    // Mesh passes align by their attachments' formats: their first draw
    // depends on the draw order, which is checked apart.
    S2RenderPassPlan(:final draws)
        when draws.isNotEmpty && draws[0].geometry is S2MeshGeometry =>
      'm${[
        for (final a in [...p.colors, ?p.depth]) _formats[a.target],
      ].join(',')}',
    S2RenderPassPlan(:final draws) =>
      draws.isEmpty
          ? 'r'
          : 'r${_same(draws[0].vertex)}/${_same(draws[0].pixel)}',
    S2DispatchPlan(:final shader) => 'c${_same(shader)}',
  };

  /// A shader by its DXBC checksum: byte-identical shaders at other pack
  /// indices are one module to DXVK, so a capture names one for all.
  String? _same(String? id) => id == null
      ? null
      : (index.shaders[id]?.json['checksum'] as String? ?? id);

  /// Target formats of both plans by name, for [_key].
  final _formats = <String, String>{};

  /// Aligns [ours] with [exe] in order (a pass the other lacks is reported
  /// and skipped) and compares the aligned pairs.
  void compare(S2FramePlan ours0, S2FramePlan exe0) {
    final ours = _merged(ours0), exe = _merged(exe0);
    for (final p in [ours, exe]) {
      p.targets.forEach((k, v) => _formats[k] = v.format);
    }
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
      for (var k = j; k < exe.passes.length; k++) {
        if (_key(exe.passes[k]) == ki) {
          ahead = k;
          break;
        }
      }
      if (ahead < 0 && i < ours.passes.length) {
        final n = _name(ours.passes[i++]);
        if (!hideMissing) {
          differ++;
          _say('ours only: $n');
        }
      } else {
        final n = _name(exe.passes[j++]);
        if (!hideMissing) {
          differ++;
          _say('exe only:  $n');
        }
      }
    }
  }

  /// [p] with each render pass that continues the one before it (the same
  /// attachments, nothing cleared) folded into it: DXVK splits a pass where
  /// the exe made one, so passes compare as the exe recorded them.
  S2FramePlan _merged(S2FramePlan p) {
    final out = <S2PassPlan>[];
    String atts(S2RenderPassPlan r) => [
      for (final a in [...r.colors, ?r.depth])
        '${a.target}@${a.mip}/${a.layer}',
    ].join(',');
    bool clears(S2RenderPassPlan r) =>
        r.colors.any((a) => a.clear != null) ||
        r.depth?.clearDepth != null ||
        r.depth?.clearStencil != null;
    for (final x in p.passes) {
      final last = out.isEmpty ? null : out.last;
      if (x is S2RenderPassPlan &&
          last is S2RenderPassPlan &&
          !clears(x) &&
          atts(x) == atts(last) &&
          x.draws.isNotEmpty &&
          last.draws.isNotEmpty &&
          x.draws[0].vertex == last.draws[0].vertex &&
          x.draws[0].pixel == last.draws[0].pixel) {
        out[out.length - 1] = S2RenderPassPlan(
          last.name,
          last.colors,
          last.depth,
          [...last.draws, ...x.draws],
        );
        continue;
      }
      out.add(x);
    }
    return S2FramePlan(
      p.targets,
      out,
      buffers: p.buffers,
      frameBlocks: p.frameBlocks,
    );
  }

  void _pass(S2FramePlan ours, S2FramePlan exe, S2PassPlan a, S2PassPlan b) {
    _say('${_name(a)} ~ ${b.name}');
    final (s0, d0) = (same, differ);
    _passBody(ours, exe, a, b);
    passes.add((b.name, same - s0, differ - d0));
  }

  void _passBody(
    S2FramePlan ours,
    S2FramePlan exe,
    S2PassPlan a,
    S2PassPlan b,
  ) {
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
        if (x.draws.isNotEmpty && x.draws[0].geometry is S2MeshGeometry) {
          _meshDraws(ours, exe, x.draws, y.draws);
          return;
        }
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

  /// Mesh draws matched by their batch (mesh, index buffer, first index):
  /// each side's unmatched draws, how many matched draws stand in the exe's
  /// order, then each matched pair.
  void _meshDraws(
    S2FramePlan ours,
    S2FramePlan exe,
    List<S2DrawPlan> a,
    List<S2DrawPlan> b,
  ) {
    String key(S2DrawPlan d) => switch (d.geometry) {
      S2MeshGeometry(:final mesh, :final ibuffer, :final firstIndex) =>
        '$mesh ib$ibuffer @$firstIndex',
      _ => d.label,
    };
    // A draw matches the exe's draw of its batch; one whose mesh shares its
    // vertex data with the one the capture names matches by its index range
    // and shaders when that is unique.
    String loose(S2DrawPlan d) => switch (d.geometry) {
      S2MeshGeometry(:final firstIndex, :final indexCount) =>
        '$firstIndex+$indexCount ${d.vertex}/${d.pixel}',
      _ => d.label,
    };
    final exeAt = <String, int>{};
    for (final (k, d) in b.indexed) {
      exeAt.putIfAbsent(key(d), () => k);
    }
    final match = <S2DrawPlan, int>{};
    for (final d in a) {
      if (exeAt[key(d)] case final k?) match[d] = k;
    }
    final taken = {...match.values};
    final looseAt = <String, List<int>>{};
    for (final (k, d) in b.indexed) {
      if (!taken.contains(k)) (looseAt[loose(d)] ??= []).add(k);
    }
    for (final d in a) {
      if (match.containsKey(d)) continue;
      final c = looseAt[loose(d)];
      if (c != null && c.length == 1) match[d] = c.first;
    }
    final matchedExe = {...match.values};
    for (final d in a) {
      if (!match.containsKey(d)) {
        _check('draw ${d.label} (${key(d)})', 'drawn', 'not drawn');
      }
    }
    for (final (k, d) in b.indexed) {
      if (!matchedExe.contains(k)) {
        _check('draw ${d.label} (${key(d)})', 'not drawn', 'drawn');
      }
    }
    final pairs = [
      for (final d in a)
        if (match[d] case final k?) (d, b[k]),
    ];
    final order = [for (final d in a) ?match[d]];
    final sorted = [...order]..sort();
    var inPlace = 0;
    for (var k = 0; k < order.length; k++) {
      if (order[k] == sorted[k]) inPlace++;
    }
    _check(
      'order (matched draws in the exe\'s place)',
      '$inPlace/${order.length}',
      '${order.length}/${order.length}',
    );
    for (final (x, y) in pairs) {
      _draw(ours, exe, x, y);
    }
  }

  void _draw(S2FramePlan ours, S2FramePlan exe, S2DrawPlan a, S2DrawPlan b) {
    final at = '${a.label}~${b.label}';
    _check(
      '$at shaders',
      '${_same(a.vertex)}/${_same(a.pixel)}',
      '${_same(b.vertex)}/${_same(b.pixel)}',
    );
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
      '${switch (s.stencil) {
        final st? => 'stencil ${st.func}/${st.passOp}/${st.readMask}/${st.writeMask} ',
        null => '',
      }}'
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
      // A frame role's bytes for this frame (S2FrameRole).
      final x = switch (a.blocks[name]) {
        final v? => ours.block(v),
        null => null,
      };
      final y = switch (b.blocks[name]) {
        final v? => exe.block(v),
        null => null,
      };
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
    // The capture records a sampler only where the draw changed it, so a
    // sampler it lacks is not compared.
    for (final s in {
      ...a.samplers.keys,
      ...b.samplers.keys,
    }.where(b.samplers.containsKey)) {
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
        _check('$at storage $name', _storage(x), _storage(y));
      }
    }
  }

  String? _tex(S2TextureRef? t) => switch (t) {
    null => null,
    S2FileTexture(:final stem, :final srgb) =>
      'file $stem${srgb ? ' srgb' : ''}',
    S2TargetTexture(:final target) => 'target $target',
    // A replay plan holds GPU-written buffers inline; ours names them.
    S2BufferTexture(:final format) => 'buffer $format',
    S2ConstantTexture(:final format, :final texel) => 'constant $format $texel',
    S2BufferTextureRef(:final ref) => 'buffer ${ref.format}',
  };

  String? _storage(S2StorageRef? s) => switch (s) {
    null => null,
    S2InlineBuffer(:final format) => 'buffer $format',
    S2BufferRef(:final format) => 'buffer $format',
    S2ImageRef() => 'image',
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
    // sublistView's bounds count the source's bytes.
    final xu = Uint32List.sublistView(x, 0, x.length & ~3);
    final yu = Uint32List.sublistView(y, 0, y.length & ~3);
    final n = xu.length < yu.length ? xu.length : yu.length;
    // Scalars no member covers (vec3 padding, the tail past the
    // parameter's size) keep stale bytes in the exe and are not compared.
    final owners = <int, String>{};
    for (final MapEntry(:key, :value)
        in (members ?? const <String, S2Member>{}).entries) {
      final w = s2MemberWidth(value.type);
      final count = value.count > 0 ? value.count : 1;
      final stride = value.type == 7 ? 16 : 4;
      for (var e = 0; e < count; e++) {
        for (var c = 0; c < w; c++) {
          owners[value.offset + e * stride + c] =
              c == 3 && ignore.contains('$name.$key.w') ? '$key.w' : key;
        }
      }
    }
    final bad = <String>{};
    for (var k = 0; k < n; k++) {
      if (xu[k] == yu[k]) continue;
      final owner = members == null ? '#$k' : owners[k];
      if (owner == null || ignore.contains('$name.$owner')) continue;
      bad.add(owner);
    }
    final size = members == null ? n : s2BlockSize(members);
    final short = xu.length < size || yu.length < size;
    if (bad.isEmpty && !short) {
      same++;
      return;
    }
    differ++;
    _say('  $at: ${x.length}/${y.length} bytes, differ in ${bad.join(', ')}');
    if (verbose) {
      final xf = Float32List.sublistView(x, 0, n * 4),
          yf = Float32List.sublistView(y, 0, n * 4);
      for (var k = 0; k < n; k++) {
        final owner = members == null ? '#$k' : owners[k];
        if (xu[k] != yu[k] &&
            owner != null &&
            !ignore.contains('$name.$owner')) {
          _say('    [$k] ours ${xf[k]} exe ${yf[k]}');
        }
      }
    }
  }
}
