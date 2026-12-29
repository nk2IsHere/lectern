import 'dart:collection';
import 'dart:typed_data';

import 'package:prismarine_ui/prismarine_ui.dart';

import 'extension.dart';

/// The view of an extension whose part of the frame message is the delta of a
/// `UiModel`.
base class UiExtensionView extends ExtensionView {
  /// The UI model of the latest frame.
  final ui = UiReplica();

  /// The UI model of the frame whose picture shows: [ui] held back until
  /// the renderer paints that frame ([show]), so the screens over the 3D
  /// view change with it and not a few frames before it.
  @override
  final UiReplica shownUi = UiReplica();

  /// [ui]'s deltas that [shownUi] has not applied, with their frames.
  final _queue = ListQueue<(int, Uint8List)>();

  /// The deltas [shownUi] holds back at most, and the frames it lags at
  /// most, for a renderer that paints nothing new: while Ep201's pause menu
  /// shows, no new picture is painted, and the screens kept the model of 16
  /// deltas back (the menu's selection did not draw).
  static const _lag = 16, _lagFrames = 8;

  @override
  void apply(Uint8List? part, int frame) {
    if (part != null) {
      ui.apply(part);
      // alloc: a frame whose UI model changed
      _queue.add((frame, part));
      while (_queue.length > _lag) {
        shownUi.apply(_queue.removeFirst().$2);
      }
    }
    while (_queue.isNotEmpty && _queue.first.$1 <= frame - _lagFrames) {
      shownUi.apply(_queue.removeFirst().$2);
    }
  }

  @override
  void show(int frame) {
    while (_queue.isNotEmpty && _queue.first.$1 <= frame) {
      shownUi.apply(_queue.removeFirst().$2);
    }
  }

  @override
  Set<String> get replacedScenes => ui.replaced;
}
