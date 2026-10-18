/// The mcsm audio core (pure Dart): sources, event player, mixer, Telltale
/// bridge (docs/superpowers/plans/2026-10-10-sp3d-audio.md).
library;

export 'src/events/curve.dart' show Curve, PiecewiseMap, dbToGain;
export 'src/events/instance.dart' show EventInstance, transitionLookahead;
export 'src/events/model.dart';
export 'src/events/player.dart';
export 'src/pcm_source.dart';
export 'src/slice_audio.dart';
export 'src/clock.dart';
export 'src/engine.dart';
export 'src/wav.dart';
export 'src/lockstep.dart';
export 'src/session.dart';
export 'src/bridge/bridge.dart';
export 'src/prefetch.dart';
export 'src/native/model_blob.dart';
