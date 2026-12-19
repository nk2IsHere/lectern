// A log of the frames that the build isolate pairs: with
// MCSM_FRAME_PAIRS_LOG=<file> each snapshot that it applies writes the game
// frame, the sim store's frame and the property store's frame that the
// snapshot names and the ones that the build's readers bound, and each
// build writes the frames that it reads.
import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';

/// The log, null without MCSM_FRAME_PAIRS_LOG.
final framePairs = switch (Platform.environment['MCSM_FRAME_PAIRS_LOG']) {
  final String path => FramePairs(path),
  _ => null,
};

/// The lines of the log, written as they come.
final class FramePairs {
  FramePairs(this.path);

  final String path;

  // alloc-cold: a log, on with MCSM_FRAME_PAIRS_LOG
  String _bound(GameView view) {
    final s = view.store, p = view.props;
    return 'store ${s?.reader?.frame} (${s?.missed} missed), props '
        '${p?.store}/${p?.reader?.frame} (${p?.missed} missed)';
  }

  // alloc-cold: a log, on with MCSM_FRAME_PAIRS_LOG
  void _write(String line) =>
      File(path).writeAsStringSync('$line\n', mode: FileMode.append);

  /// After [view] applied [f].
  // alloc-cold: a log, on with MCSM_FRAME_PAIRS_LOG
  void applied(GameView view, FrameSnapshot f) {
    final s = view.store?.reader?.frame, p = view.props?.reader?.frame;
    final off =
        s != f.storeFrame && f.storeFrame != 0 ||
        p != f.propsFrame && f.propsFrame != 0;
    _write(
      'apply ${f.frame} t ${f.clock.toStringAsFixed(3)}: wants store '
      '${f.storeFrame}, props ${f.propsStore}/${f.propsFrame}; bound '
      '${_bound(view)}${off ? ' OFF' : ''}',
    );
  }

  /// When [view] builds a frame of game step [step].
  // alloc-cold: a log, on with MCSM_FRAME_PAIRS_LOG
  void built(GameView view, double step) => _write(
    'build at frame ${view.frame} step ${step.toStringAsFixed(4)}: '
    '${_bound(view)}',
  );
}
