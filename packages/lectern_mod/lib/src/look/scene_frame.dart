import 'dart:convert';
import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart'
    show
        BufferTexture,
        ConstantTexture,
        FrameRole,
        ImageRef,
        InlineBuffer,
        StorageRef,
        TargetTexture,
        TextureRef;
import 'package:prismarine_programs/program.dart' show ProgramArea;

import 'frame_input.dart';
import 'look_layout.dart';
import 'look_light.dart';
import 'look_mesh.dart';
import 'look_wire.dart';
import 'native_bytes.dart';
import 'native_mail.dart';

/// The frame that a look adds its passes to. It has the facts of the shown
/// scene. Its methods describe passes, which Lectern runs in their order at
/// the place of the call. Every texture, block and pass has a name, which is
/// the look's own and used once in a frame.
final class SceneFrame {
  SceneFrame(this._ask, this._input, this._output, this._requests);

  final int Function(LookRequest request) _ask;
  final ProgramArea Function() _input, _output, _requests;

  // The facts.

  /// The size of the scene in pixels.
  int width = 0, height = 0;

  /// The file of the scene without its extension.
  String scene = '';

  /// The game's time since the last frame in seconds.
  double step = 0;

  /// The camera's exposure and the stops that the scene's own grading adds to
  /// a middle grey.
  double exposureStops = 0, gradingStops = 0;

  /// Whether the scene's colour holds display values, and whether the frame
  /// after the look does.
  bool displayValues = false, displayOutput = false;

  /// Whether the display can show more than white.
  bool extendedRange = false;

  /// Whether the frame does not go on from the last one, as after a cut.
  bool reset = true;

  /// Whether the frame only lists the passes of a scene that opens soon.
  bool listing = false;

  /// Whether the agents of the scene stand where the game put them.
  bool placed = true;

  final view = LookCamera();
  final light = LookLight();
  int _roles = 0;

  /// The texture of the frame with the role [input], or null in a frame
  /// without it.
  TextureRef? operator [](FrameInput input) {
    if (input == FrameInput.exposure) _useExposure();
    if (input == FrameInput.sceneColour && _linear != null) return _linear;
    return _roles >> input.index & 1 == 0 ? null : _inputs[input.index];
  }

  /// Handles whose numbers are those of the roles.
  static final _inputs = [
    for (final i in FrameInput.values) TargetTexture('frame ${i.name}'),
  ];
  TargetTexture? _linear;

  /// The image of [FrameInput.exposure].
  ImageRef get exposureImage {
    _useExposure();
    return _exposureImage;
  }

  static const _exposureImage = ImageRef('frame exposure image');
  bool _usesExposure = false;

  void _useExposure() {
    if (_usesExposure) return;
    _usesExposure = true;
    _begin(LookOrder.exposure, 0);
  }

  // The requests, which come once per scene or cut.

  // alloc-cold: once per scene
  /// The meshes that the shown scene draws. It is empty while [placed] is
  /// false.
  List<LookMesh> meshes() {
    final count = _ask(LookRequest.meshes), area = _requests();
    var at = 0;
    return [
      for (var i = 0; i < count; i++)
        () {
          final length = area.ints[at++], from = at << 3;
          at += (length + 7) >> 3;
          final stem = utf8.decode(area.bytes.sublist(from, from + length));
          final world = Float32List(16);
          for (var k = 0; k < 16; k++) {
            world[k] = area.floats[at++];
          }
          return (stem: stem, world: world);
        }(),
    ];
  }

  // alloc-cold: once per scene
  /// The bytes of the scene's own file and then of the file of each mesh in
  /// [meshes]. They change when the game's data does.
  List<int> fileSizes() {
    final count = _ask(LookRequest.fileSizes), area = _requests();
    return [for (var i = 0; i < count; i++) area.ints[i]];
  }

  // alloc-cold: once per scene
  /// Lets Lectern read [meshes] of [scene], whose files are in [folder], and
  /// returns the mail that gets a [SceneGeometry] as bytes. Any isolate of the
  /// mod can take it. With [now] it is there when this returns.
  NativeMail readGeometry(
    String scene,
    String folder,
    List<LookMesh> meshes, {
    bool now = false,
  }) {
    final to = LookWriter(_requests(), numberOf)
      ..flag(now)
      ..text(scene)
      ..text(folder)
      ..integer(meshes.length);
    for (final (:stem, :world) in meshes) {
      to
        ..text(stem)
        ..numbers(world);
    }
    _requests().used = to.at << 3;
    return NativeMail.at(_ask(LookRequest.geometry));
  }

  // alloc-cold: once per cut
  /// The names of the agents that the shown scene has in view or out of it.
  List<String> shownAgents() {
    final bytes = _ask(LookRequest.shownAgents);
    final text = utf8.decode(_requests().bytes.sublist(0, bytes));
    return text.isEmpty ? const [] : text.split('\n');
  }

  // alloc-cold: once per scene
  /// The folder of the shown scene's files.
  String get folder {
    final bytes = _ask(LookRequest.folder);
    return utf8.decode(_requests().bytes.sublist(0, bytes));
  }

  // The textures and blocks.

  /// Takes [colour] as the scene's colour in linear light from here on. The
  /// look has to draw it.
  TargetTexture takeLinear(TargetTexture colour) {
    displayValues = false;
    exposureStops *= 2.2;
    _begin(LookOrder.takeLinear, 1);
    _word(_texture(colour));
    return _linear = colour;
  }

  /// A target of the look in this frame. It keeps its texels from frame to
  /// frame while its size stays.
  TargetTexture target(String name, int width, int height, String format) =>
      _sized(LookOrder.target, name, width, height, 1, format);

  /// A target that passes write as an image.
  TargetTexture storage(String name, int width, int height, String format) =>
      _sized(LookOrder.storageTarget, name, width, height, 1, format);

  /// A texture of three sides that passes write as an image.
  TargetTexture volume(
    String name,
    int width,
    int height,
    int depth,
    String format,
  ) => _sized(LookOrder.volume, name, width, height, depth, format);

  /// The name of the volume that the scene's own materials read the light of
  /// the air from.
  static const air = 'air';

  TargetTexture _sized(
    LookOrder order,
    String name,
    int width,
    int height,
    int depth,
    String format,
  ) {
    final own = _targets[name] ??= TargetTexture(_own(name));
    final n = _text(name), texture = _texture(own), f = _text(format);
    _begin(order, 6);
    _word(n);
    _word(texture);
    _word(width);
    _word(height);
    _word(depth);
    _word(f);
    return own;
  }

  final _targets = <String, TargetTexture>{};
  final _hostTexts = <int, String>{};

  /// The image of a [storage] or a [volume] with its name.
  ImageRef image(String name) =>
      // alloc: once per name
      _images[name] ??= ImageRef(_own(name));
  final _images = <String, ImageRef>{};

  // The names of the look's targets, as a look inside Lectern has them too.
  String _own(String name) => 'look.$name';

  /// A buffer that keeps its bytes from frame to frame. [initial] are those at
  /// its start.
  StorageRef buffer(String name, Uint8List initial) {
    final had = _buffers[name];
    final n = _text(name);
    if (had != null && identical(had.bytes, initial)) {
      _begin(LookOrder.buffer, 2);
      _word(n);
      _word(-1);
      return had;
    }
    _begin(LookOrder.buffer, 1 + _wordsOf(initial.length));
    _word(n);
    _bytes(initial);
    // alloc: once per buffer
    return _buffers[name] = InlineBuffer(initial);
  }

  final _buffers = <String, InlineBuffer>{};

  /// Gives the block [name] of this frame the bytes of [values] and returns the
  /// block for the maps of a pass. A map also takes a list of bytes itself, which
  /// may never change from then on.
  Uint8List block(String name, Uint8List values) =>
      // alloc: once per block
      blockOf(_blocks[name] ??= FrameRole('look $name'), values);
  final _blocks = <String, FrameRole>{};

  /// The same for a block that Lectern's own programs read too, such as
  /// [BounceLight.role].
  Uint8List blockOf(FrameRole role, Uint8List values) {
    final n = _text(role.name);
    _begin(LookOrder.block, 1 + _wordsOf(values.length));
    _word(n);
    _bytes(values);
    return role.block;
  }

  /// Lets Lectern drop [ref], a texture, a buffer or a block with bytes of its
  /// own that the look no longer uses.
  void forget(Object ref) {
    final texture = _textures.remove(ref), storage = _storages.remove(ref);
    final block = _keptBlocks.remove(ref);
    if (texture == null && storage == null && block == null) return;
    _begin(LookOrder.forget, 3);
    _word(texture ?? -1);
    _word(storage ?? -1);
    _word(block ?? 0);
  }

  // The passes.

  /// Draws the pixel stage [pixel] over the whole of [target], or into the last
  /// pass of the scene without one, which only the call for it may do. A
  /// texture is read with linear filtering up to its edge. The draw replaces
  /// the texels, is added with [add], or goes over them by its alpha, the share
  /// that stays, with [over].
  void draw(
    String name,
    String pixel, {
    TargetTexture? target,
    bool intoScene = false,
    Map<String, Uint8List> blocks = const {},
    required Map<String, TextureRef> textures,
    bool add = false,
    bool over = false,
  }) {
    final n = _text(name), p = _text(pixel);
    final to = target == null
        ? (intoScene ? intoCompose : intoNothing)
        : _texture(target);
    _number(blocks, textures);
    _begin(LookOrder.draw, 6 + 2 * (blocks.length + textures.length));
    _word(n);
    _word(p);
    _word(to);
    _word(over ? drawCovers : (add ? drawAdds : drawReplaces));
    _maps(blocks, textures);
  }

  /// Draws [count] cards of four corners with the stages [vertex] and [pixel]
  /// over [target], by the alpha that covers it or added with [add].
  void drawInstances(
    String name,
    String vertex,
    String pixel,
    int count, {
    required TargetTexture target,
    Map<String, Uint8List> vertexBlocks = const {},
    Map<String, TextureRef> vertexTextures = const {},
    Map<String, Uint8List> blocks = const {},
    Map<String, TextureRef> textures = const {},
    bool add = false,
  }) {
    final n = _text(name), v = _text(vertex), p = _text(pixel);
    final to = _texture(target);
    _number(vertexBlocks, vertexTextures);
    _number(blocks, textures);
    _begin(
      LookOrder.instances,
      10 +
          2 * (vertexBlocks.length + vertexTextures.length) +
          2 * (blocks.length + textures.length),
    );
    _word(n);
    _word(v);
    _word(p);
    _word(count);
    _word(to);
    _word(add ? drawAdds : drawCovers);
    _maps(vertexBlocks, vertexTextures);
    _maps(blocks, textures);
  }

  /// Runs the compute stage [compute] over [groups]. A sampler has the number
  /// that the stage gives it, and those of [samplers] are linear up to the edge.
  /// Without them the textures have the samplers 0 and up.
  void dispatch(
    String name,
    String compute,
    List<int> groups, {
    Map<String, Uint8List> blocks = const {},
    Map<String, TextureRef> textures = const {},
    List<int>? samplers,
    Map<String, StorageRef> storage = const {},
  }) {
    final n = _text(name), c = _text(compute);
    _number(blocks, textures);
    // A map gives an iterator for each loop, which these few maps are worth.
    for (final MapEntry(:key, :value) in storage.entries) {
      _text(key);
      _storage(value);
    }
    _begin(
      LookOrder.dispatch,
      9 +
          2 * (blocks.length + textures.length + storage.length) +
          (samplers?.length ?? 0),
    );
    _word(n);
    _word(c);
    _word(groups[0]);
    _word(groups[1]);
    _word(groups[2]);
    _maps(blocks, textures);
    _word(storage.length);
    for (final MapEntry(:key, :value) in storage.entries) {
      _word(_text(key));
      _word(_storage(value));
    }
    _word(samplers?.length ?? -1);
    if (samplers != null) {
      for (var i = 0; i < samplers.length; i++) {
        _word(samplers[i]);
      }
    }
  }

  // alloc-cold: a problem of the look
  /// Adds [line] to the log, once.
  void warn(String line) {
    final n = _text(line);
    _begin(LookOrder.warn, 1);
    _word(n);
  }

  // The words of an order.

  late ProgramArea _area;
  int _at = 0;

  /// Where the last order begins and where it ends once it is whole.
  int _last = 0, _next = 0;

  /// Begins the order [which] of [words] words.
  void _begin(LookOrder which, int words) {
    if ((_at + words + 2) << 3 > _area.capacity) {
      _area.reserve((_at + words + 2) << 4);
    }
    _area.ints
      ..[_at] = which.index
      ..[_at + 1] = words;
    _last = _at;
    _at += 2;
    _next = _at + words;
  }

  @pragma('vm:prefer-inline')
  void _word(int value) => _area.ints[_at++] = value;

  static int _wordsOf(int bytes) => 1 + ((bytes + 7) >> 3);

  /// The words of [values] in an order for something that stays.
  static int _wordsOfKept(Uint8List values) =>
      NativeBytes.addressOf(values) == null ? _wordsOf(values.length) : 2;

  // alloc-cold: once per texture or buffer
  /// The bytes of something that stays. Lectern copies those outside of the
  /// heap itself.
  void _keptBytes(Uint8List values) {
    final address = NativeBytes.addressOf(values);
    if (address == null) return _bytes(values);
    _word(values.length | atAddress);
    _word(address);
  }

  void _bytes(Uint8List values) {
    _word(values.length);
    _area.bytes.setAll(_at << 3, values);
    _at += (values.length + 7) >> 3;
  }

  final _texts = <String, int>{}; // alloc: once per part

  /// The number of the text [value], which its first use gives it.
  int _text(String value) => _texts[value] ?? _newText(value);

  // alloc-cold: the first use of a text
  int _newText(String value) {
    final id = _texts[value] = _texts.length, bytes = utf8.encode(value);
    _begin(LookOrder.text, 1 + _wordsOf(bytes.length));
    _word(id);
    _bytes(bytes);
    return id;
  }

  // The first numbers are those of the frame's own textures.
  final _textures = Map<Object, int>.identity()
    ..addAll({for (final (i, t) in _inputs.indexed) t: i});
  int _nextTexture = firstTexture;

  int _texture(TextureRef ref) => _textures[ref] ?? _newTexture(ref);

  // alloc-cold: the first use of a texture
  int _newTexture(TextureRef ref) {
    final id = _nextTexture++;
    switch (ref) {
      case TargetTexture():
        final n = _text(ref.target);
        _begin(LookOrder.texture, 8);
        _word(id);
        _word(targetKind);
        _word(n);
        _word(ref.mip);
        _word(ref.mips);
        _word(ref.layer);
        _word(ref.layers);
        _word(ref.srgb ? 1 : 0);
      case ConstantTexture():
        final f = _text(ref.format), t = _text(ref.type);
        _begin(LookOrder.texture, 6 + _wordsOf(ref.texel.length));
        _word(id);
        _word(constantKind);
        _word(f);
        _word(t);
        _word(ref.width ?? -1);
        _word(ref.height ?? -1);
        _bytes(ref.texel);
      case BufferTexture():
        final f = _text(ref.format);
        _begin(LookOrder.texture, 3 + _wordsOfKept(ref.bytes));
        _word(id);
        _word(bytesKind);
        _word(f);
        _keptBytes(ref.bytes);
      default:
        throw ArgumentError.value(ref, 'texture', 'No look can have one');
    }
    return _textures[ref] = id;
  }

  final _storages = Map<Object, int>.identity(); // alloc: once per part
  int _nextStorage = 0;

  int _storage(StorageRef ref) => _storages[ref] ?? _newStorage(ref);

  // alloc-cold: the first use of an image or a buffer
  int _newStorage(StorageRef ref) {
    final id = _nextStorage++;
    switch (ref) {
      case ImageRef() when identical(ref, _exposureImage):
        _begin(LookOrder.storage, 2);
        _word(id);
        _word(exposureImageKind);
      case ImageRef():
        final n = _text(ref.target);
        _begin(LookOrder.storage, 5);
        _word(id);
        _word(imageKind);
        _word(n);
        _word(ref.mip);
        _word(ref.layer);
      case InlineBuffer():
        final name = _nameOf(ref);
        if (name != null) {
          final n = _text(name);
          _begin(LookOrder.storage, 3);
          _word(id);
          _word(bufferKind);
          _word(n);
        } else {
          final f = ref.format == null ? -1 : _text(ref.format!);
          _begin(LookOrder.storage, 4 + _wordsOfKept(ref.bytes));
          _word(id);
          _word(inlineKind);
          _word(f);
          _word(ref.constant ? 1 : 0);
          _keptBytes(ref.bytes);
        }
      default:
        throw ArgumentError.value(ref, 'storage', 'No look can have one');
    }
    return _storages[ref] = id;
  }

  /// The name of a buffer that [buffer] made.
  String? _nameOf(InlineBuffer ref) {
    for (final MapEntry(:key, :value) in _buffers.entries) {
      if (identical(value, ref)) return key;
    }
    return null;
  }

  int _block(Uint8List block) =>
      LookLight.numberOf(block) ??
      switch (FrameRole.of(block)) {
        final role? => _text(role.name),
        null => _keptBlocks[block] ?? _newKeptBlock(block),
      };

  /// The blocks of the look with bytes that never change.
  final _keptBlocks = Map<Object, int>.identity(); // alloc: once per part
  int _nextKeptBlock = firstKeptBlock;

  // alloc-cold: the first use of a block
  int _newKeptBlock(Uint8List block) {
    final id = _nextKeptBlock--;
    _begin(LookOrder.keptBlock, 1 + _wordsOf(block.length));
    _word(id);
    _bytes(block);
    return _keptBlocks[block] = id;
  }

  /// Gives the names, blocks and textures of a pass their numbers, which are
  /// orders of their own.
  void _number(
    Map<String, Uint8List> blocks,
    Map<String, TextureRef> textures,
  ) {
    for (final MapEntry(:key, :value) in blocks.entries) {
      _text(key);
      _block(value);
    }
    for (final MapEntry(:key, :value) in textures.entries) {
      _text(key);
      _texture(value);
    }
  }

  void _maps(Map<String, Uint8List> blocks, Map<String, TextureRef> textures) {
    _word(blocks.length);
    for (final MapEntry(:key, :value) in blocks.entries) {
      _word(_text(key));
      _word(_block(value));
    }
    _word(textures.length);
    for (final MapEntry(:key, :value) in textures.entries) {
      _word(_text(key));
      _word(_texture(value));
    }
  }
}

// The part's own way into its frame.
extension SceneFrameCalls on SceneFrame {
  /// Begins the orders of a call.
  void start() {
    _area = _output();
    _at = _last = _next = answerWords;
    _usesExposure = false;
  }

  /// Ends the orders of a call. The values of the call begin after them.
  int end() {
    _area
      ..ints[answerValues] = _at
      ..used = _at << 3;
    return _at;
  }

  /// Ends the orders of a call that threw, without one that it left unfinished.
  /// The numbers that they give stay.
  void endBroken() {
    if (_at != _next) _at = _last;
    end();
  }

  /// Ends the answer after its values.
  void endAt(int word) => _area.used = word << 3;

  void answer(int word, int value) => _area.ints[word] = value;

  /// Begins another frame.
  void begin() => _linear = null;

  int numberOf(TextureRef texture) => _texture(texture);
  int textNumber(String text) => _text(text);

  /// The text with the number [id] of Lectern's.
  String hostText(int id) => _hostTexts[id] ?? _newHostText(id);

  // alloc-cold: the first use of a text of Lectern
  String _newHostText(int id) {
    final area = _requests()
      ..ints[0] = id
      ..used = 8;
    final bytes = _ask(LookRequest.text);
    return _hostTexts[id] = utf8.decode(area.bytes.sublist(0, bytes));
  }

  /// Takes the facts of the frame.
  void take() {
    final area = _input(), words = area.ints, numbers = area.floats;
    scene = hostText(words[LookFacts.scene]);
    width = words[LookFacts.width];
    height = words[LookFacts.height];
    step = numbers[LookFacts.step];
    exposureStops = numbers[LookFacts.exposureStops];
    gradingStops = numbers[LookFacts.gradingStops];
    final flags = words[LookFacts.flags];
    displayValues = flags & LookFacts.displayValues != 0;
    displayOutput = flags & LookFacts.displayOutput != 0;
    extendedRange = flags & LookFacts.extendedRange != 0;
    reset = flags & LookFacts.reset != 0;
    listing = flags & LookFacts.listing != 0;
    placed = flags & LookFacts.placed != 0;
    _roles = words[LookFacts.roles];
    takeLookFacts(view, light, numbers, words);
  }
}
