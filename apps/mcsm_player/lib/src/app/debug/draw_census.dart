// The draw census (`MCSM_DRAW_CENSUS=<file>[,<every n frames>]`, a debug
// tool): every draw of one frame in n (default 300) as a JSON line — the
// pass, the item and its agent, the geometry, the material, its textures
// and constant block — so what could share an instanced draw can be counted
// offline (data/work/coordinator/agents/perf3/census.py). It installs a
// flutter_scene DrawRecorder for the whole frame (P35 keeps it across the
// render graph's passes); draws outside an encoder's context (fullscreen
// passes, the glow mask) carry the last context seen and are marked.
// ignore_for_file: invalid_use_of_internal_member, implementation_imports
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/scheduler.dart';
import 'package:flutter_scene/scene.dart';
import 'package:flutter_scene/src/render/draw_recorder.dart';
import 'package:flutter_scene/src/render/render_scene.dart' show RenderItem;

void installDrawCensus(String spec) {
  final parts = spec.split(',');
  final every = parts.length > 1 ? int.tryParse(parts[1]) ?? 300 : 300;
  final out = File(parts[0]).openSync(mode: FileMode.write);
  final census = _DrawCensus(out);
  var frame = 0;
  void arm(Duration _) {
    frame++;
    if (frame % every == 0) {
      census.frame = frame;
      activeDrawRecorder = census;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (identical(activeDrawRecorder, census)) activeDrawRecorder = null;
        out.flushSync();
      });
    }
    SchedulerBinding.instance.scheduleFrameCallback(arm);
  }

  SchedulerBinding.instance.scheduleFrameCallback(arm);
}

class _DrawCensus implements DrawRecorder {
  _DrawCensus(this._out);
  final RandomAccessFile _out;
  int frame = 0;
  DrawContext? _context;
  bool _fresh = false;

  @override
  void setContext(DrawContext context) {
    _context = context;
    _fresh = true;
  }

  @override
  void clearContext() {
    _context = null;
    _fresh = false;
  }

  @override
  void onDraw(int vertexCount, int instanceCount, {required bool indexed}) {
    final c = _context;
    final item = c?.item;
    final m = c?.material;
    final line = <String, Object?>{
      'f': frame,
      'pass': debugGraphPassName ?? 'outside',
      'phase': c?.phase.name,
      'fresh': _fresh,
      'vs': c?.vertexShader == null ? null : identityHashCode(c!.vertexShader),
      'fs': c?.fragmentShader == null
          ? null
          : identityHashCode(c!.fragmentShader),
      'pipe': c?.pipeline == null ? null : identityHashCode(c!.pipeline),
      'item': item == null ? null : identityHashCode(item),
      'agent': item == null ? null : _agentOf(item),
      'geo': c?.geometry == null ? null : identityHashCode(c!.geometry),
      'skinned': c?.geometry is SkinnedGeometry,
      'mat': m == null ? null : identityHashCode(m),
      'matType': m?.runtimeType.toString(),
      'cull': m?.renderCullMode.name,
      'flip': item?.windingFlipped,
      'n': vertexCount,
      'inst': instanceCount,
      'batched': c?.batchedItems,
    };
    if (m is PreprocessedMaterial) {
      final p = m.parameters;
      line['tex'] = {
        for (final s in p.samplerNames)
          s: identityHashCode(p.resolvedSampler(s).$1),
      };
      line['block'] = _hash(p.rawBlock);
      // The members the depth surfaces read (TtShadows.depthParams).
      final raw = p.rawBlock;
      var h = 0x811c9dc5;
      for (final n in _depthParams) {
        final o = p.parameterNames.contains(n) ? p.offsetOf(n) : -1;
        if (o < 0) continue;
        for (var i = 0; i < 16; i++) {
          h = ((h ^ raw.getUint8(o + i)) * 0x01000193) & 0xffffffff;
        }
      }
      line['dblock'] = h;
      if (p.parameterNames.contains('mode')) {
        line['at'] = p.getVec4('mode').z > 0.5;
        line['vc'] = p.getVec4('mode').w > 0.5;
      }
      if (p.parameterNames.contains('shadow')) {
        line['recv'] = p.getVec4('shadow').y;
      }
    }
    _out.writeStringSync('${jsonEncode(line)}\n');
    _fresh = false;
  }

  @override
  void onSkip(RenderItem item, DrawSkipReason reason) {}

  @override
  void onUniformEmplaced(ByteData bytes) {}

  static const _depthParams = [
    'mode',
    'lm',
    'uv_xform',
    'shadow',
    'shadow_light',
    'shadow_screen',
  ];

  /// The node under the scene's own node (`<name>.scene`): the agent.
  static String? _agentOf(RenderItem item) {
    var n = item.sourceNode is Node ? item.sourceNode! as Node : null;
    final chain = <String>[];
    while (n != null) {
      chain.add(n.name);
      n = n.parent;
    }
    for (var i = chain.length - 1; i > 0; i--) {
      if (chain[i].endsWith('.scene')) return chain[i - 1];
    }
    return chain.length > 2 ? chain[chain.length - 3] : chain.lastOrNull;
  }

  static int _hash(ByteData b) {
    var h = 0x811c9dc5;
    final u = b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes);
    for (final x in u) {
      h = ((h ^ x) * 0x01000193) & 0xffffffff;
    }
    return h;
  }
}
