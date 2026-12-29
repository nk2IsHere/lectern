// The game's volume prefs on the audio output of a running episode.
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_game/mcsm_game.dart';

/// Sends a session's volume prefs to its audio sink when they change, as the
/// game's Options menu or the main menu set them.
final class PrefVolumes {
  final _volumes = PlayerVolumes(1 << 29);
  int _version = -1;
  double _loudness = 1;
  AudioSink? _sink;
  static final _keys = [
    for (final v in PlayerVolume.values) symbolOfLua(v.pref),
  ];

  /// Sends [game]'s volumes to [sink] when they or the sink changed. An extension
  /// can turn all of them down for a moment.
  void apply(GameSession game, AudioSink sink) {
    final prefs = game.runtime.props.byStoreKey('prefs.prop');
    if (prefs == null) return;
    final version = prefs.deepVersion;
    final loudness = game.extensions.loudness;
    if (version == _version &&
        loudness == _loudness &&
        identical(sink, _sink)) {
      return;
    }
    _version = version;
    _loudness = loudness;
    _sink = sink;
    for (final v in PlayerVolume.values) {
      final value = prefs.get(_keys[v.index])?.value;
      _volumes.set(
        sink,
        v,
        (value is num ? value.toDouble() : 1) *
            (v == PlayerVolume.master ? loudness : 1),
        at: game.runtime.time,
      );
    }
  }
}
