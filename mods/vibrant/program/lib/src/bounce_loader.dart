// The cells of a scene from an isolate of their own, which reads them from their
// file or cuts them now.
import 'dart:async';
import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';
import 'package:lectern_mod/look.dart';

import 'bounce_store.dart';
import 'bounce_volume.dart';

/// The cells of one scene on their way. The isolate asks for the geometry of the
/// scene only when no file has its cells. Lectern reads it, and only a call of
/// the look can ask for that, thus the frames look at [ask].
final class BounceLoader {
  // alloc-cold: once per scene.
  BounceLoader(this.set, this.folder, String store) {
    Isolate.spawn(_load, (set, store, _mail.address, _wish.address));
  }
  final BounceSet set;

  /// The folder of the scene's files.
  final String folder;

  final _mail = NativeMail();

  /// The first word is 1 once the isolate wants the geometry. The second one is
  /// then the address of its mail, or -1 when the frames no longer want the
  /// cells. The isolate reads them until its own mail is full, thus [take] frees
  /// them.
  final _wish = calloc<Int64>(2);
  bool _asked = false;

  /// Whether [take] has the cells.
  bool get isDone => _mail.isFull;

  /// Asks Lectern for the geometry of the scene when the isolate wants it.
  void ask(SceneFrame f) {
    if (_asked || _wish.value != 1) return;
    _asked = true;
    _wish[1] = f
        .readGeometry(set.scene, folder, stillMeshes(set.meshes))
        .address;
  }

  /// Lets the isolate end when it still waits for the scene, at the end of the
  /// look.
  void drop() {
    if (!_asked) _wish[1] = -1;
    _asked = true;
  }

  // alloc-cold: once per scene.
  /// Takes the cells once, or null for a scene without any. Throws a [StateError]
  /// with the reason when the isolate failed.
  BounceCopy? take() {
    calloc.free(_wish);
    return switch (_mail.take()) {
      final bytes? => BounceStore.copyOf(bytes),
      null => null,
    };
  }

  static Future<void> _load((BounceSet, String, int, int) from) async {
    final (set, folder, address, wish) = from;
    final mail = NativeMail.at(address), files = BounceStore(folder);
    try {
      if (files.readBytes(BounceStore.nameOf(set)) case final had?) {
        mail.give([had]);
        return;
      }
      final copy = await loadBounceCopy(set, files, () => _geometry(wish));
      copy == null ? mail.giveNothing() : mail.give(BounceStore.partsOf(copy));
    } on Object catch (e) {
      mail.fail(e);
    }
  }

  static Future<SceneGeometry?> _geometry(int wish) async {
    final words = Pointer<Int64>.fromAddress(wish)..[0] = 1;
    while (words[1] == 0) {
      await Future<void>.delayed(const Duration(milliseconds: 4));
    }
    if (words[1] < 0) return null;
    final mail = NativeMail.at(words[1]);
    while (!mail.isFull) {
      await Future<void>.delayed(const Duration(milliseconds: 4));
    }
    return switch (mail.take()) {
      final bytes? => SceneGeometry.fromBytes(bytes),
      null => null,
    };
  }
}
