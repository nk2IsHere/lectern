import 'dart:typed_data';

import 'package:lectern_mod/look_host.dart' show LookOrder;
import 'package:prismarine_frame/prismarine_frame.dart';

import '../frame_look.dart';
import 'look_orders.dart';

/// One pass of a mod's look, kept while its order stays the same. The order
/// ends with the maps of the blocks and the textures, twice for instances, and
/// with the storages and the samplers for a dispatch.
final class LookPass {
  // alloc-cold: a pass whose order changed
  LookPass(this._of, Int64List words, int from, int count, int maps)
    : _words = Int64List.fromList(words.sublist(from - 2, from + count)),
      name = _of.text(words[from]) {
    final end = from + count;
    var at = _map(words, maps, _blocks);
    at = _map(words, at, _textures);
    if (_words[0] == LookOrder.instances.index) {
      at = _map(words, at, _pixelBlocks);
      _map(words, at, _pixelTextures);
    } else if (_words[0] == LookOrder.dispatch.index) {
      groups = [words[from + 2], words[from + 3], words[from + 4]];
      at = _map(words, at, _storages);
      if (words[at] >= 0) {
        samplers = {
          for (var i = at + 1; i < end; i++) words[i]: LookInputs.linear,
        };
      }
    }
  }

  final LookOrders _of;
  final Int64List _words;
  final String name;

  final _blocks = <(String, int)>[], _textures = <(String, int)>[];
  final _pixelBlocks = <(String, int)>[], _pixelTextures = <(String, int)>[];
  final _storages = <(String, int)>[];

  final blocks = <String, Uint8List>{}, pixelBlocks = <String, Uint8List>{};
  final textures = <String, TextureRef>{};
  final pixelTextures = <String, TextureRef>{};
  final storage = <String, StorageRef>{};
  List<int> groups = const [];
  Map<int, SamplerState>? samplers;

  int _map(Int64List words, int at, List<(String, int)> to) {
    final count = words[at];
    for (var i = 0; i < count; i++) {
      to.add((_of.text(words[at + 1 + 2 * i]), words[at + 2 + 2 * i]));
    }
    return at + 1 + 2 * count;
  }

  /// Whether the order at [from] is that of the pass.
  bool same(Int64List words, int from, int count) {
    if (_words.length != count + 2) return false;
    for (var i = 0; i < _words.length; i++) {
      if (_words[i] != words[from - 2 + i]) return false;
    }
    return true;
  }

  /// Takes the blocks, textures and storages of this frame.
  void take(LookInputs f) {
    _takeBlocks(_blocks, blocks, f);
    _takeTextures(_textures, textures);
    _takeBlocks(_pixelBlocks, pixelBlocks, f);
    _takeTextures(_pixelTextures, pixelTextures);
    for (var i = 0; i < _storages.length; i++) {
      storage[_storages[i].$1] = _of.storageOf(_storages[i].$2);
    }
  }

  void _takeBlocks(
    List<(String, int)> from,
    Map<String, Uint8List> to,
    LookInputs f,
  ) {
    for (var i = 0; i < from.length; i++) {
      to[from[i].$1] = _of.blockOf(from[i].$2, f);
    }
  }

  void _takeTextures(List<(String, int)> from, Map<String, TextureRef> to) {
    for (var i = 0; i < from.length; i++) {
      to[from[i].$1] = _of.texture(from[i].$2);
    }
  }
}
