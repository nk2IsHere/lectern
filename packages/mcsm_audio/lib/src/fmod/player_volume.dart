// The game's volume prefs as mix states over the mixer's buses. The exes keep
// five volumes from the prefs and scale the mixer's top buses by them, linear
// and live, in both seasons. Their Options menus set the master and the music
// alone (formats/telltale/sound-runtime.md, "The volume prefs").
import 'package:prismarine_audio/prismarine_audio.dart';

/// A volume of the game's prefs and the bus it scales.
enum PlayerVolume {
  master('Volume Master', null),
  music('Volume Music', 'bus:/Music'),
  voice('Volume Voice', 'bus:/Voice'),
  sound('Volume Sound', 'bus:/SFX'),
  ambient('Volume Ambient', 'bus:/Ambience');

  const PlayerVolume(this.pref, this.bus);

  /// The key in the game's prefs (`prefs.prop`).
  final String pref;

  /// The path of the bus, null for the mixer's master bus.
  final String? bus;

  /// The path of the mix state that applies it.
  String get mixState => 'player:/$pref';
}

/// The parameter of a volume's mix state: the bus's linear gain, 0 to 1.
const playerVolumeParameter = 'Volume';

/// The mix states of [PlayerVolume] over [mixer]'s buses, by path. Each
/// pulls its bus toward silence by one minus its parameter, after every
/// snapshot of the game, which scales the bus's linear gain by the
/// parameter. At 1 it leaves the mix as it is.
Map<String, EventDef> playerVolumeStates(MixerDef mixer) {
  final out = <String, EventDef>{};
  for (final v in PlayerVolume.values) {
    final bus = v.bus;
    final target = mixer.buses
        .where((b) => bus == null ? b.master : mixer.paths[b.guid] == bus)
        .firstOrNull;
    if (target == null) continue;
    final guid = 'player-${v.name}-volume';
    out[v.mixState] = EventDef(
      guid: guid,
      path: v.mixState,
      kind: EventKind.mixState,
      masterTrack: StripDef(guid: '$guid-track'),
      parameters: [
        ParameterDef(
          guid: '$guid-parameter',
          name: playerVolumeParameter,
          defaultValue: 1,
        ),
      ],
      mixState: MixStateDef(
        priority: 1 << 30,
        entries: [MixEntry(target: target.guid, property: 0, value: -80)],
        intensityProperty: PropertyDef(
          index: Prop.intensity,
          automation: [
            AutomationDef(
              parameterGuid: '$guid-parameter',
              parameterName: playerVolumeParameter,
              curve: Curve([(0, 1, 0), (1, 0, 0)]),
            ),
          ],
        ),
      ),
    );
  }
  return out;
}

/// Sends the volumes of the game's prefs to an audio sink. A volume's mix
/// state starts with its first value under 1. The ids from [firstId] on, one
/// for each volume, are the mix states' instance ids, apart from the game's.
final class PlayerVolumes {
  PlayerVolumes(this.firstId);

  final int firstId;
  AudioSink? _sink;
  final _sent = [for (final _ in PlayerVolume.values) 1.0];
  final _started = [for (final _ in PlayerVolume.values) false];

  /// Sets [volume] to [value] on [sink] at audio time [at]. A new sink
  /// starts with every volume at 1 and gets each volume under 1 again.
  void set(AudioSink sink, PlayerVolume volume, double value, {double? at}) {
    if (!identical(sink, _sink)) {
      _sink = sink;
      final last = [..._sent]; // alloc-cold: a new sink, once per output
      _sent.fillRange(0, _sent.length, 1);
      _started.fillRange(0, _started.length, false);
      for (final v in PlayerVolume.values) {
        if (v != volume) _send(sink, v, last[v.index], at);
      }
    }
    _send(sink, volume, value, at);
  }

  void _send(AudioSink sink, PlayerVolume v, double value, double? at) {
    final x = value.isNaN ? 1.0 : value.clamp(0.0, 1.0).toDouble();
    if (x == _sent[v.index]) return;
    _sent[v.index] = x;
    final id = firstId + v.index;
    if (!_started[v.index]) {
      _started[v.index] = true;
      // alloc: a volume's first change, once per output
      sink.command(StartMixState(id, v.mixState), at: at);
    }
    // alloc: a change of the player's volume
    sink.command(SetMixStateParameter(id, playerVolumeParameter, x), at: at);
  }
}
