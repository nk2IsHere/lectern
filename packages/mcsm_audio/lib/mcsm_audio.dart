/// The mcsm audio core (pure Dart): sources, event player, mixer, Telltale
/// bridge (docs/superpowers/plans/2026-10-10-sp3d-audio.md).
library;

export 'src/bridge/bridge.dart';
export 'src/engine/clock.dart';
export 'src/engine/engine.dart';
export 'src/engine/lockstep.dart';
export 'src/engine/pcm_source.dart';
export 'src/engine/prefetch.dart';
export 'src/engine/session.dart';
export 'src/engine/slice_audio.dart';
export 'src/engine/wav.dart';
export 'src/events/curve.dart' show Curve, PiecewiseMap, dbToGain;
export 'src/events/instance.dart' show EventInstance, transitionLookahead;
export 'src/events/model.dart';
export 'src/events/player.dart';
export 'src/native/model_blob.dart';
