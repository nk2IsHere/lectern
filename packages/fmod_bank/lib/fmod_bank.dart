/// FMOD Studio 1.x banks, FSB5 and lossless MPEG/Vorbis remuxing (docs/formats/audio.md),
/// and the bank event model: every metadata chunk decoded and resolved to samples
/// (docs/formats/fmod-bank.md).
library;

export 'src/fsb5.dart';
export 'src/mpeg.dart';
export 'src/ogg.dart';
export 'src/vorbis_setups.g.dart';
export 'src/strings.dart';
export 'src/fev.dart';
export 'src/model/bank_model.dart';
export 'src/model/chunks.dart';
export 'src/model/events.dart';
export 'src/model/schema.dart';
