import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:lectern_mod/look_host.dart';
import 'package:prismarine_frame/prismarine_frame.dart';
import 'package:prismarine_programs/host.dart' show ProgramArea;

import '../frame_look.dart';
import 'look_pass.dart';

/// Carries out the orders of a mod's look on the frame of Lectern's own
/// builder.
final class LookOrders {
  LookOrders({
    required this.program,
    required this.hasProgram,
    required this.warn,
  });

  /// The name of a stage in Lectern, and whether it has one.
  final String Function(String program) program;
  final bool Function(String program) hasProgram;

  /// Takes a warning of the mod in a frame.
  final void Function(LookInputs f, String line) warn;

  final _texts = <String>[];
  final _textures = <TextureRef?>[
    for (var i = 0; i < firstTexture; i++) null, // alloc: once per builder
  ];
  final _storages = <StorageRef?>[];
  final _passes = <LookPass?>[];

  /// The bytes of a block or a buffer by the number of its name.
  final _bytes = <Uint8List?>[];
  final _buffers = <BufferRef?>[];

  /// The blocks that keep their bytes, from [firstKeptBlock] down.
  final _keptBlocks = <Uint8List?>[];

  /// The stages by the number of their name, empty for one that Lectern
  /// lacks.
  final _stages = <String?>[];

  /// The rows of the sun's maps as a block, once a pass asks for them.
  Uint8List? _sunMaps;

  /// The text with the number [id] of the mod's.
  String text(int id) => _texts[id];

  /// The texture with the number [id] of the mod's.
  TextureRef texture(int id) =>
      _textures[id] ?? (throw StateError('The frame has no texture $id'));

  /// Takes the frame's own textures from [f]. Returns a bit for each that is
  /// there.
  int takeInputs(LookInputs f) {
    var there = 0;
    for (var i = 0; i < FrameInput.values.length; i++) {
      // The use of the exposure declares its target.
      if (i == FrameInput.exposure.index) {
        there |= 1 << i;
        continue;
      }
      final t = _textures[i] = f[FrameInput.values[i]];
      if (t != null) there |= 1 << i;
    }
    _sunMaps = null;
    return there;
  }

  /// Carries out the orders in [area] on the frame [f], whose last pass is
  /// [into]. Outside of a frame there are only texts and textures. With
  /// [namesOnly] it takes no more than the numbers of these.
  void run(
    ProgramArea area,
    LookInputs? f,
    RenderPassPlan? into, {
    bool namesOnly = false,
  }) {
    final words = area.ints, end = words[answerValues];
    var at = answerWords;
    while (at < end) {
      final order = words[at], count = words[at + 1], from = at + 2;
      at = from + count;
      if (namesOnly && order > LookOrder.buffer.index) continue;
      switch (LookOrder.values[order]) {
        case LookOrder.text:
          _newText(area, from);
        case LookOrder.texture:
          _newTexture(area, from);
        case LookOrder.storage:
          _newStorage(area, from, f);
        case LookOrder.forget:
          if (words[from] >= 0) _textures[words[from]] = null;
          if (words[from + 1] >= 0) _storages[words[from + 1]] = null;
          if (words[from + 2] < 0) {
            _keptBlocks[firstKeptBlock - words[from + 2]] = null;
          }
        case LookOrder.keptBlock:
          _keptBlocks.add(_bytesAt(area, from + 1));
        case LookOrder.target:
          _textures[words[from + 1]] = f!.target(
            _texts[words[from]],
            words[from + 2],
            words[from + 3],
            _texts[words[from + 5]],
          );
        case LookOrder.storageTarget:
          _textures[words[from + 1]] = f!.storage(
            _texts[words[from]],
            words[from + 2],
            words[from + 3],
            _texts[words[from + 5]],
          );
        case LookOrder.volume:
          _textures[words[from + 1]] = f!.volume(
            _texts[words[from]],
            words[from + 2],
            words[from + 3],
            words[from + 4],
            _texts[words[from + 5]],
          );
        case LookOrder.takeLinear:
          f!.takeLinear(texture(words[from]) as TargetTexture);
        case LookOrder.exposure:
          _textures[FrameInput.exposure.index] = f![FrameInput.exposure];
        case LookOrder.buffer:
          _buffer(area, from, f!);
        case LookOrder.block:
          _block(area, from, f!);
        case LookOrder.draw:
          _draw(words, from, count, f!, into);
        case LookOrder.instances:
          _instances(words, from, count, f!);
        case LookOrder.dispatch:
          _dispatch(words, from, count, f!);
        case LookOrder.warn:
          if (f != null) warn(f, _texts[words[from]]);
      }
    }
  }

  // alloc-cold: the first use of a text
  void _newText(ProgramArea area, int from) {
    final length = area.ints[from + 1], at = (from + 2) << 3;
    _texts.add(utf8.decode(area.bytes.sublist(at, at + length)));
    _bytes.add(null);
    _buffers.add(null);
    _stages.add(null);
    _passes.add(null);
  }

  // alloc-cold: once per texture
  void _newTexture(ProgramArea area, int from) {
    final words = area.ints, id = words[from], name = _texts[words[from + 2]];
    while (_textures.length <= id) {
      _textures.add(null);
    }
    _textures[id] = switch (words[from + 1]) {
      targetKind => TargetTexture(
        name,
        mip: words[from + 3],
        mips: words[from + 4],
        layer: words[from + 5],
        layers: words[from + 6],
        srgb: words[from + 7] != 0,
      ),
      constantKind => ConstantTexture(
        name,
        _bytesAt(area, from + 6),
        type: _texts[words[from + 3]],
        width: words[from + 4] < 0 ? null : words[from + 4],
        height: words[from + 5] < 0 ? null : words[from + 5],
      ),
      _ => BufferTexture(_bytesAt(area, from + 3), name),
    };
  }

  // alloc-cold: once per image or buffer
  void _newStorage(ProgramArea area, int from, LookInputs? f) {
    final words = area.ints, id = words[from];
    while (_storages.length <= id) {
      _storages.add(null);
    }
    _storages[id] = switch (words[from + 1]) {
      imageKind => ImageRef(
        _texts[words[from + 2]],
        mip: words[from + 3],
        layer: words[from + 4],
      ),
      exposureImageKind => f!.exposureImage,
      bufferKind => _buffers[words[from + 2]],
      _ => InlineBuffer(
        _bytesAt(area, from + 4),
        format: words[from + 2] < 0 ? null : _texts[words[from + 2]],
        constant: words[from + 3] != 0,
      ),
    };
  }

  // alloc-cold: as above
  /// A copy of the bytes at the word [at], or of those at an address of the
  /// mod.
  Uint8List _bytesAt(ProgramArea area, int at) {
    final length = area.ints[at], from = (at + 1) << 3;
    if (length & atAddress == 0) return area.bytes.sublist(from, from + length);
    return Uint8List.fromList(
      Pointer<Uint8>.fromAddress(
        area.ints[at + 1],
      ).asTypedList(length & ~atAddress),
    );
  }

  void _buffer(ProgramArea area, int from, LookInputs f) {
    final id = area.ints[from];
    if (area.ints[from + 1] >= 0) _bytes[id] = _bytesAt(area, from + 1);
    _buffers[id] = f.buffer(_texts[id], _bytes[id]!);
  }

  void _block(ProgramArea area, int from, LookInputs f) {
    final id = area.ints[from], length = area.ints[from + 1];
    var own = _bytes[id];
    if (own == null || own.length != length) {
      // alloc: once per block and size
      own = _bytes[id] = Uint8List(length);
    }
    own.setRange(0, length, area.bytes, (from + 2) << 3);
    // alloc: a lookup in the roles by their name
    f.blockOf(FrameRole(_texts[id]), own);
  }

  // The passes.

  /// The stage with the name [id], or null for one that Lectern lacks.
  String? _stage(int id, LookInputs f) {
    final own = _stages[id] ??= _newStage(id, f);
    return own.isEmpty ? null : own;
  }

  // alloc-cold: the first use of a stage
  String _newStage(int id, LookInputs f) {
    final name = program(_texts[id]);
    if (hasProgram(name)) return name;
    warn(f, 'The look has no program $name. Its passes are left out.');
    return '';
  }

  /// The pass whose name is the first word of the order at [from], with the
  /// textures and blocks of this frame.
  LookPass _pass(Int64List words, int from, int count, int maps, LookInputs f) {
    final id = words[from];
    final had = _passes[id];
    final own = had != null && had.same(words, from, count)
        ? had
        // alloc: once per pass and change of what it binds
        : _passes[id] = LookPass(this, words, from, count, maps);
    own.take(f);
    return own;
  }

  /// The block with the number [id] in this frame.
  Uint8List blockOf(int id, LookInputs f) => switch (id) {
    lightListBlock => f.light.list!,
    lampsBlock => f.light.lamps!,
    <= firstKeptBlock =>
      _keptBlocks[firstKeptBlock - id] ??
          (throw StateError('The look has forgotten the block $id')),
    sunMapsBlock => _sunMaps ??= f.block(
      'sun maps',
      // alloc: a view, once per frame of a scene with such maps
      Uint8List.sublistView(f.light.sunMaps!),
    ),
    // alloc: a lookup in the roles by their name
    _ => FrameRole(_texts[id]).block,
  };

  StorageRef storageOf(int id) =>
      _storages[id] ?? (throw StateError('The frame has no storage $id'));

  void _draw(
    Int64List words,
    int from,
    int count,
    LookInputs f,
    RenderPassPlan? into,
  ) {
    final pixel = _stage(words[from + 1], f), to = words[from + 2];
    if (pixel == null || to == intoCompose && into == null) return;
    final p = _pass(words, from, count, from + 4, f);
    f.draw(
      p.name,
      pixel,
      target: to < 0 ? null : texture(to) as TargetTexture,
      into: to == intoCompose ? into : null,
      blocks: p.blocks,
      textures: p.textures,
      add: words[from + 3] == drawAdds,
      over: words[from + 3] == drawCovers,
    );
  }

  void _instances(Int64List words, int from, int count, LookInputs f) {
    final vertex = _stage(words[from + 1], f);
    final pixel = _stage(words[from + 2], f);
    if (vertex == null || pixel == null) return;
    final p = _pass(words, from, count, from + 6, f);
    f.drawInstances(
      p.name,
      vertex,
      pixel,
      words[from + 3],
      target: texture(words[from + 4]) as TargetTexture,
      vertexBlocks: p.blocks,
      vertexTextures: p.textures,
      blocks: p.pixelBlocks,
      textures: p.pixelTextures,
      add: words[from + 5] == drawAdds,
    );
  }

  void _dispatch(Int64List words, int from, int count, LookInputs f) {
    final compute = _stage(words[from + 1], f);
    if (compute == null) return;
    final p = _pass(words, from, count, from + 5, f);
    f.dispatch(
      p.name,
      compute,
      p.groups,
      blocks: p.blocks,
      textures: p.textures,
      samplers: p.samplers,
      storage: p.storage,
    );
  }
}
