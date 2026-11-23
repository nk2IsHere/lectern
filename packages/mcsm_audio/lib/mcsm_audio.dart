/// The mcsm audio core (pure Dart): sources, event player, mixer, Telltale
/// bridge.
library;

export 'package:prismarine_audio/prismarine_audio.dart';

export 'src/bridge/bridge.dart';
export 'src/bridge/session.dart';
export 'src/bridge/sound_rules.dart';
export 'src/engine/clock.dart';
export 'src/engine/engine.dart';
export 'src/engine/lockstep.dart';
export 'src/events/instance.dart' show EventInstance, transitionLookahead;
export 'src/events/player.dart';
export 'src/fmod/bank.dart';
export 'src/fmod/fmod_model.dart';
export 'src/fmod/prefetch.dart';
export 'src/fmod/slice_audio.dart';
export 'src/model/curve.dart' show Curve, PiecewiseMap, dbToGain;
export 'src/model/model.dart';
export 'src/native/model_blob.dart';
