import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:prismarine_audio_out/prismarine_audio_out.dart';
import 'package:mcsm_paths/mcsm_paths.dart';

/// A slice's native engine with Telltale's sound rules, its voice lines in
/// `<slice>/audio/voice/`. [realtime] streams streamed waveforms and does
/// not wait for decodes.
NativeAudioEngine sliceNativeEngine(
  SliceAudio audio, {
  required String slice,
  int seed = 0,
  bool realtime = false,
}) => NativeAudioEngine.fromBlob(
  audio.blob(),
  soundDir: sliceFile(slice, 'audio/voice'),
  seed: seed,
  realtime: realtime,
  rules: telltaleRules,
  // The Dart mixer's own construction problems (VCAs, cycles) stay its.
  problems: audio.mixer().problems,
);
