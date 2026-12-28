part of 'bridge.dart';

/// A started FMOD instance (event or snapshot) and what was last sent to it.
class _Channel {
  _Channel(this.id, this.def, {required this.snapshot});
  final int id;
  final EventDef def;
  final bool snapshot;

  /// A chore voice channel's voice file (a resync starts it again).
  String? voice;

  /// A voice line that the output does not play, as the person has skipped to
  /// the middle of it or it waits ([AudioBridge._waiting]).
  bool silent = false;
  double? volume;

  /// The time at which the start of its sound was or would have been. Null
  /// for a module's channel and after a snapshot.
  double? began;
  final params = <String, double>{};

  /// The names of the event's parameters that a module's floats set with
  /// the skipped keys [paramsSkip] and the exact skip rule [paramsExact]
  /// ([AudioBridge._agentParams]).
  Set<String>? paramsSkip;
  bool paramsExact = false;
  List<String> paramNames = const [];

  /// The 3D attributes last sent (relative direction and distance).
  double azimuth = 0;
  double cone = 0;
  double? distance;
}

/// The sound listener's state: target, glide start and current
/// position/axes, the player origin's, and the glide timer.
class _Listener {
  String? originAgent;
  bool hasOrigin = false;
  List<double> target = const [0, 0, 0], from = const [0, 0, 0];
  List<double> position = const [0, 0, 0];
  List<double> targetForward = const [0, 0, 1], fromForward = const [0, 0, 1];
  List<double> forward = const [0, 0, 1];
  List<double> targetUp = const [0, 1, 0], fromUp = const [0, 1, 0];
  List<double> up = const [0, 1, 0];
  List<double> originTarget = const [0, 0, 0], originFrom = const [0, 0, 0];
  List<double> origin = const [0, 0, 0];
  double timer = 0;
}

/// A chore sound resource's block watcher state (see
/// formats/telltale/sound-runtime.md, "The block watcher").
class _Watch {
  _Watch(this.binding);
  final ResourceBinding binding;

  /// Block index → its channel (null when the event didn't resolve).
  final triggered = <int, _Channel?>{};

  /// Its channels are paused (the chore's scene time scale ≤ 0.01).
  bool paused = false;
}

class _Emitter {
  _Emitter(this.agent, {required this.snapshot});
  final String agent;

  /// Its agent's name and manifest entry ([AudioBridge._ids]), set once
  /// the bridge has read every entry.
  (String, SliceAgent)? reg;
  final bool snapshot;
  bool first = true, play = false, looping = false;

  /// Its scene's time scale is below 0.01: event channels paused.
  bool paused = false;
  String? name;
  Object? nameValue = const Object();
  final instances = <_Channel>[];

  /// Its agent's creation serial when last updated ([AudioBridge.entrySerial]).
  int? serial;

  /// The event name, play, looping and volume keys as last read, kept
  /// while the agent's property set, its version, its entry and the
  /// slice's agent epoch and snapshot reads are the ones they were read
  /// under. A null [keysSet] reads them again.
  Object? keyName;
  bool keyPlay = false, keyLooping = false;
  double? keyVolume;
  PropSet? keysSet;
  SliceAgent? keysEntry;
  int keysVersion = -1, keysEpoch = -1, keysReads = -1;

  /// Whether its agent is live, the agent's creation serial and its scene
  /// as last asked, kept while the live agents' version and the slice's
  /// snapshot reads are [liveAt] and [liveReads]. A [liveAt] of −1 asks
  /// again.
  bool live = false;
  int? liveSerial;
  String? liveScene;
  int liveAt = -1, liveReads = -1;
}

class _Music {
  _Music(this.agent);
  final String agent;
  String? path;
  _Channel? channel;

  /// The channel is paused (the manager's rule); [adopted]: taken over from
  /// an orphan.
  bool paused = false, adopted = false;

  /// The controller's fade-in contribution (1 when none or done) over
  /// [fadeTime]; [fresh] on the frame the channel started.
  double fadeIn = 1, fadeTime = 0;
  bool fresh = false;

  /// The script of the part of the episode in which the channel started or was
  /// taken over ([AudioScenes.script]).
  String? script;
}

/// A music channel fading out (PlaybackController +0x5c..+0x6c: start
/// contribution, time; the channel's last volume).
class _Fade {
  _Fade(this.channel, this.volume, this.time);
  final _Channel channel;
  final double volume, time;
  final double start = 1;
  double contribution = 1;
}

/// A music channel left behind by its scene (track +0x3d).
class _Orphan {
  _Orphan(
    this.path,
    this.channel,
    this.paused,
    this.fadeTime,
    this.script,
    this.volume,
  );
  final String path;
  final _Channel channel;
  final bool paused;
  final double fadeTime;

  /// [_Music.script] of the track.
  final String? script;

  /// The channel's volume as its scene went.
  final double volume;

  /// The seconds for which a scene of another part has shown.
  double over = 0;

  /// The part of [volume] that plays. It falls with the mod Original Game Fixes
  /// ([leftMusicRest], [leftMusicFade]).
  double get level =>
      (1 - (over - leftMusicRest) / leftMusicFade).clamp(0.0, 1.0);
}

class _Ambience {
  _Ambience(this.agent);
  final String agent;
  bool paused = false;
  String? file;
  List<_Slot> slots = [];
}

/// One ambience EventContext: its timer starts at 0 (rule 11).
class _Slot {
  _Slot(this.path, this.chance, this.silent, this.play, this.volumeDb);
  final String? path;
  final double chance;
  final (double, double) silent, play, volumeDb;
  double timer = 0, db = 0;
  _Channel? channel;
}

class _Reverb {
  String? path;
  _Channel? channel;
}

/// xorshift128 (the exe's ambience RNG; see formats/telltale/sound-runtime.md,
/// "Modules (agent properties)"), seeded for reproducible runs.
class _XorShift128 {
  _XorShift128(int seed)
    : _x = 123456789 ^ (seed & 0xffffffff),
      _y = 362436069,
      _z = 521288629,
      _w = 88675123;
  int _x, _y, _z, _w;

  /// The next value in [0, 1).
  double next() {
    final t = (_x ^ (_x << 11)) & 0xffffffff;
    _x = _y;
    _y = _z;
    _z = _w;
    _w = (_w ^ (_w >>> 19) ^ (t ^ (t >>> 8))) & 0xffffffff;
    return _w / 4294967296.0;
  }

  double range((double, double) r) => r.$1 + (r.$2 - r.$1) * next();
}

/// Adds the audio bridge's codecs to [reg].
void registerBridgeSnap(SnapRegistry reg) {
  reg
    ..codec<AudioBridge>(
      'audio.Bridge',
      write: (w, o) => o.snapWrite(w),
      read: (r, o) => o.snapRead(r),
    )
    ..codec<_Channel>(
      'audio.Channel',
      writeNew: (w, o) {
        w
          ..int_(o.id)
          ..str(o.def.path ?? '')
          ..str(o.def.guid)
          ..boolean(o.snapshot);
      },
      make: (r) {
        final bridge = r.env[AudioBridge]! as AudioBridge;
        final id = r.int_(), path = r.str(), guid = r.str();
        final def = bridge._events[path];
        if (def == null || def.guid != guid) {
          throw SnapError('no audio event $path');
        }
        return _Channel(id, def, snapshot: r.boolean());
      },
      write: (w, o) {
        w
          ..strOrNull(o.voice)
          ..f64OrNull(o.volume)
          ..map(o.params, w.str, w.f64)
          ..f64(o.azimuth)
          ..f64(o.cone)
          ..f64OrNull(o.distance);
      },
      read: (r, o) {
        o
          ..voice = r.strOrNull()
          ..volume = r.f64OrNull();
        r.mapInto(o.params, r.str, r.f64);
        o
          ..azimuth = r.f64()
          ..cone = r.f64()
          ..distance = r.f64OrNull();
      },
    );
}
