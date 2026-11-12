import 'dart:collection';
import 'dart:typed_data';

import 'frame_plan.dart';
import 'plan_codec.dart';

/// Reads what an [S2PlanWriter] wrote, message by message in the order
/// written: every message is read, since each may name objects the next
/// ones refer to.
class S2PlanReader {
  final _objects = <Object?>[];
  final _table = S2PlanIds();
  late S2PlanMessage _m;
  int _i = 0, _d = 0;

  /// The writer's string table (S2PlanWriter: strings by id).
  final _strings = <String>[];

  /// The plan (null: no camera showed) and the draws of [m].
  (S2FramePlan?, List<S2DrawPlan>) read(S2PlanMessage m) {
    _m = m;
    _i = _d = 0;
    if (_int() != 0) _strings.clear();
    _strings.addAll(m.strings);
    final plan = _int() == 0 ? null : _plan();
    final draws = [for (var n = _int(); n > 0; n--) _draw()];
    for (final id in m.dropped) {
      _objects[id] = null;
      _table.free(id);
    }
    return (plan, draws);
  }

  /// Each pass's rows as the writer sent them, by pass and row id, in the
  /// order they came, and the set last made of them.
  final _rowTables = <String, LinkedHashMap<int, S2DrawPlan>>{};
  final _rowSets = <String, S2RowSet>{};

  /// A pass's rows (S2PlanWriter._rows): its table with this message's
  /// changes, as a set made again only when something changed.
  S2RowSet? _rows(String pass) {
    final mode = _int();
    if (mode == 0) return null;
    final table = _rowTables[pass] ??= LinkedHashMap();
    final bounds = _rowBounds[pass] ??= {};
    if (mode == 2) {
      table.clear();
      bounds.clear();
    }
    var changed = mode == 2;
    final ids = <int>[];
    for (var n = _int(); n > 0; n--) {
      final id = _int();
      table[id] = _draw();
      ids.add(id);
      changed = true;
    }
    for (var n = _int(); n > 0; n--) {
      final id = _int();
      table.remove(id);
      bounds.remove(id);
      changed = true;
    }
    final hasBounds = _int() == 1;
    if (hasBounds) {
      for (final id in ids) {
        bounds[id] = Float32List.fromList([
          for (var k = 0; k < 10; k++) _double(),
        ]);
      }
    }
    final n = _int();
    final params = n < 0
        ? null
        : Float32List.fromList([for (var k = 0; k < n; k++) _double()]);
    var had = _rowSets[pass];
    if (had == null || changed) {
      final keys = table.keys.toList(growable: false);
      Float32List? all;
      if (hasBounds) {
        all = Float32List(keys.length * 10);
        for (var i = 0; i < keys.length; i++) {
          all.setAll(i * 10, bounds[keys[i]]!);
        }
      }
      had = S2RowSet(keys, table.values.toList(growable: false), bounds: all);
    }
    return _rowSets[pass] = params == null
        ? had
        : S2RowSet(had.ids, had.plans, bounds: had.bounds, params: params);
  }

  /// Each pass's rows' bounds as sent, by pass and row id.
  final _rowBounds = <String, Map<int, Float32List>>{};

  /// Objects in the table now (tests).
  int get tableSize => _objects.where((o) => o != null).length;

  int _int() => _m.ints[_i++];
  double _double() => _m.doubles[_d++];
  String _string() => _strings[_int()];
  bool _flag() => _int() != 0;

  String? _stringOrNull() {
    final k = _int();
    return k < 0 ? null : _strings[k];
  }

  int? _intOrNull() => _flag() ? _int() : null;

  List<double>? _doubleList() {
    final n = _int();
    if (n < 0) return null;
    return [for (var k = 0; k < n; k++) _double()];
  }

  List<String> _stringList() => [for (var n = _int(); n > 0; n--) _string()];

  T _keep<T extends Object>(T o) {
    final id = _table.take();
    while (_objects.length <= id) {
      _objects.add(null);
    }
    _objects[id] = o;
    return o;
  }

  /// The next value: null, an object read before, or one defined here
  /// (its tag already read is passed to [define]), kept by id when it is
  /// of a kind the writer keeps.
  T? _value<T extends Object>(T Function(int tag) define) {
    final tag = _int();
    if (tag == s2TagNull) return null;
    if (tag == s2TagRef) return _objects[_int()]! as T;
    final o = define(tag);
    return switch (tag) {
      s2TagBytes ||
      s2TagRole ||
      s2TagSampler ||
      s2TagFile ||
      s2TagConstant ||
      s2TagRegisters => _keep(o),
      _ => o,
    };
  }

  Uint8List? _block() => _value((tag) {
    if (tag == s2TagRole) return S2FrameRole(_string()).block;
    _expect(tag, s2TagBytes);
    return _m.bytes[_int()];
  });

  void _expect(int tag, int want) {
    if (tag != want) {
      throw StateError('s2 plan message: tag $tag where $want belongs');
    }
  }

  S2FramePlan _plan() {
    final targets = <String, S2TargetSpec>{};
    for (var n = _int(); n > 0; n--) {
      final name = _string();
      targets[name] = _targetSpec();
    }
    final buffers = <String, S2BufferSpec>{};
    for (var n = _int(); n > 0; n--) {
      final name = _string();
      final initial = _block();
      buffers[name] = S2BufferSpec(_int(), initial: initial);
    }
    final frameBlocks = HashMap<Uint8List, Uint8List>.identity();
    for (var n = _int(); n > 0; n--) {
      final role = _block()!;
      frameBlocks[role] = _block()!;
    }
    final passes = <S2PassPlan>[];
    for (var n = _int(); n > 0; n--) {
      final tag = _int();
      if (tag == s2TagRef) {
        passes.add(_objects[_int()]! as S2DispatchPlan);
        continue;
      }
      final name = _string();
      if (tag == s2TagRender) {
        final colors = [for (var k = _int(); k > 0; k--) _attachment()!];
        final depth = _attachment();
        final draws = [for (var k = _int(); k > 0; k--) _draw()];
        passes.add(
          S2RenderPassPlan(name, colors, depth, draws)..rows = _rows(name),
        );
      } else {
        if (tag != s2TagDispatchKept) _expect(tag, s2TagDispatch);
        final shader = _string();
        final groups = [for (var k = _int(); k > 0; k--) _int()];
        final resources = _resources();
        final c = S2DispatchPlan(
          name,
          shader,
          groups,
          resources,
          indirect: _bufferRef(),
        );
        passes.add(tag == s2TagDispatchKept ? _keep(c) : c);
      }
    }
    return S2FramePlan(
      targets,
      passes,
      buffers: buffers,
      frameBlocks: frameBlocks,
    );
  }

  S2TargetSpec _targetSpec() => _value((tag) {
    _expect(tag, s2TagTargetSpec);
    final w = _int(), h = _int();
    final format = _string();
    final layers = _int(), mips = _int(), samples = _int(), bits = _int();
    return S2TargetSpec(
      w,
      h,
      format,
      layers: layers,
      mips: mips,
      samples: samples,
      storage: bits & 1 != 0,
      volume: bits & 2 != 0,
    );
  })!;

  S2Attachment? _attachment() => _value((tag) {
    _expect(tag, s2TagAttachment);
    final target = _string();
    final mip = _int(), layer = _int();
    final srgb = _flag();
    final clear = _doubleList();
    final depth = _flag() ? _double() : null;
    return S2Attachment(
      target,
      mip: mip,
      layer: layer,
      srgb: srgb,
      clear: clear,
      clearDepth: depth,
      clearStencil: _intOrNull(),
    );
  });

  S2DrawPlan _draw() {
    final tag = _int();
    if (tag == s2TagRef) return _objects[_int()]! as S2DrawPlan;
    if (tag != s2TagDrawKept) _expect(tag, s2TagDraw);
    final vertex = _string();
    final pixel = _stringOrNull();
    final geometry = _geometry();
    final state = _state();
    final viewport = _doubleList()!;
    final vr = _resources(), pr = _resources();
    final draw = S2DrawPlan(
      vertex: vertex,
      pixel: pixel,
      geometry: geometry,
      state: state,
      viewport: viewport,
      vertexResources: vr,
      pixelResources: pr,
      label: _string(),
      stencilRef: _int(),
    );
    return tag == s2TagDrawKept ? _keep(draw) : draw;
  }

  S2Resources _resources() {
    final r = S2Resources();
    for (var n = _int(); n > 0; n--) {
      final name = _string();
      r.blocks[name] = _block()!;
    }
    for (var n = _int(); n > 0; n--) {
      final name = _string();
      r.textures[name] = _texture();
    }
    for (var n = _int(); n > 0; n--) {
      final slot = _int();
      r.samplers[slot] = _sampler();
    }
    for (var n = _int(); n > 0; n--) {
      final name = _string();
      r.storage[name] = _storage();
    }
    return r;
  }

  S2TextureRef _texture() => _value<S2TextureRef>(
    (tag) => switch (tag) {
      s2TagFile => S2FileTexture(_string(), srgb: _flag()),
      s2TagTarget => S2TargetTexture(
        _string(),
        mip: _int(),
        mips: _int(),
        layer: _int(),
        layers: _int(),
        srgb: _flag(),
      ),
      s2TagBufferTex => S2BufferTexture(_block()!, _string()),
      s2TagConstant => () {
        final texel = _block()!;
        final format = _string();
        final type = _string();
        final w = _int(), h = _int();
        return S2ConstantTexture(
          format,
          texel,
          type: type,
          width: w == 0 ? null : w,
          height: h == 0 ? null : h,
        );
      }(),
      s2TagBufferTexRef => S2BufferTextureRef(_bufferRef()!),
      _ => throw StateError('s2 plan message: tag $tag is no texture'),
    },
  )!;

  S2StorageRef _storage() => _value<S2StorageRef>(
    (tag) => switch (tag) {
      s2TagBufferRef => _bufferRefFields(),
      s2TagInlineBuffer => S2InlineBuffer(_block()!, format: _stringOrNull()),
      s2TagImage => S2ImageRef(_string(), mip: _int(), layer: _int()),
      _ => throw StateError('s2 plan message: tag $tag is no storage'),
    },
  )!;

  S2BufferRef? _bufferRef() => _value((tag) {
    _expect(tag, s2TagBufferRef);
    return _bufferRefFields();
  });

  S2BufferRef _bufferRefFields() {
    final buffer = _string();
    final offset = _int();
    final size = _intOrNull();
    return S2BufferRef(
      buffer,
      offset: offset,
      size: size,
      format: _stringOrNull(),
    );
  }

  S2SamplerState _sampler() => _value((tag) {
    _expect(tag, s2TagSampler);
    final bits = _int();
    final address = _stringList();
    final anisotropy = _int();
    final compare = _stringOrNull();
    final minLod = _double(), maxLod = _double(), lodBias = _double();
    return S2SamplerState(
      minLinear: bits & 1 != 0,
      magLinear: bits & 2 != 0,
      mipLinear: bits & 4 != 0,
      address: address,
      anisotropy: anisotropy,
      compare: compare,
      minLod: minLod,
      maxLod: maxLod,
      lodBias: lodBias,
      border: _string(),
    );
  })!;

  S2DrawState _state() => _value((tag) {
    _expect(tag, s2TagState);
    final blends = [for (var n = _int(); n > 0; n--) _blend()];
    final stencil = _stencil();
    final cull = _string();
    final bits = _int();
    final depthFunc = _string();
    final bias = _double(), slope = _double(), clamp = _double();
    return S2DrawState(
      cull: cull,
      frontCounterClockwise: bits & 1 != 0,
      depthTest: bits & 2 != 0,
      depthWrite: bits & 4 != 0,
      depthFunc: depthFunc,
      blends: blends,
      depthBias: bias,
      slopeScaledDepthBias: slope,
      depthBiasClamp: clamp,
      topology: _string(),
      stencil: stencil,
    );
  })!;

  S2Blend _blend() => _value((tag) {
    _expect(tag, s2TagBlend);
    final enabled = _flag();
    final color = _stringList(), alpha = _stringList();
    return S2Blend(
      enabled: enabled,
      color: color,
      alpha: alpha,
      writeMask: _int(),
    );
  })!;

  S2Stencil? _stencil() => _value((tag) {
    _expect(tag, s2TagStencil);
    final func = _string(), passOp = _string();
    return S2Stencil(
      func: func,
      passOp: passOp,
      readMask: _int(),
      writeMask: _int(),
    );
  });

  S2Geometry _geometry() => _value<S2Geometry>(
    (tag) => switch (tag) {
      s2TagMesh => _mesh(),
      s2TagInline => () {
        final bytes = _block()!;
        final indices = _block();
        final registers = _registers();
        final stride = _int(), count = _int();
        return S2InlineGeometry(
          bytes,
          stride,
          registers,
          count,
          instances: _int(),
          indices: indices,
        );
      }(),
      s2TagScreen => S2ScreenGeometry(_int(), instances: _int()),
      _ => throw StateError('s2 plan message: tag $tag is no geometry'),
    },
  )!;

  S2MeshGeometry _mesh() {
    final mesh = _string();
    final ibuffer = _int(), first = _int(), count = _int();
    final instances = _int();
    final indirect = _bufferRef();
    final streams = <int, (S2BufferRef, int, String)>{};
    for (var n = _int(); n > 0; n--) {
      final register = _int();
      final ref = _bufferRef()!;
      final stride = _int();
      streams[register] = (ref, stride, _string());
    }
    return S2MeshGeometry(
      mesh,
      ibuffer,
      first,
      count,
      instances: instances,
      indirect: indirect,
      streams: streams,
    );
  }

  Map<int, (String, int)> _registers() => _value((tag) {
    _expect(tag, s2TagRegisters);
    final out = <int, (String, int)>{};
    for (var n = _int(); n > 0; n--) {
      final register = _int();
      final format = _string();
      out[register] = (format, _int());
    }
    return out;
  })!;
}
