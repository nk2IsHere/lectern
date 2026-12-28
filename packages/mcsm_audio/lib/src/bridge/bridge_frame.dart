part of 'bridge.dart';

/// Minecraft2.exe's sound frame (formats/s2/sound-frame.md): it runs right
/// after the controllers' update, before the scripts, the chores' values and
/// the Periodics, so it starts this frame's chore sounds but sees what those
/// later steps ask for (module properties the chores write, Lua's plays,
/// footsteps) only in the next frame. The bridge, called after the whole
/// frame, holds those commands and sends them at the next [AudioBridge.update].
class _SoundFrame implements AudioSink {
  /// The commands held for the next frame, in order.
  final held = <AudioCommand>[];

  /// The event emitters waiting for their play list's turn, in request order
  /// (formats/s2/sound-frame.md, "The module play lists").
  final emitters = <_Emitter>[];

  /// The event emitters whose agents exist (their scenes are open).
  final live = <_Emitter>{};

  /// Music channels in the first of their two fresh frames.
  final freshMusic = <_Music>{};

  /// The waiting emitters whose request is a play (level 2 or 3).
  final plays = <_Emitter>{};

  /// A request keeps an emitter's place in the list (the exe raises the
  /// level of one already waiting).
  void request(_Emitter e, {bool play = false}) {
    if (!emitters.contains(e)) emitters.add(e);
    if (play) plays.add(e);
  }

  /// [e]'s agent exists ([isLive]): a new one asks for its setup.
  void setUp(_Emitter e, bool isLive) {
    if (!isLive) {
      live.remove(e);
    } else if (live.add(e)) {
      request(e, play: true);
    }
  }

  /// [e]'s module went with its agent: out of the list and the live set.
  void forget(_Emitter e) {
    emitters.remove(e);
    plays.remove(e);
    live.remove(e);
  }

  /// The play list's pass: the first waiting emitter's turn, one per frame.
  /// The exe's pass also waits while banks load, which the port's banks
  /// never do.
  void emitterTurn(AudioBridge b, double now) {
    if (emitters.isEmpty) return;
    final e = emitters.removeAt(0);
    b._emitterTurn(e, plays.remove(e), now);
  }

  @override
  void command(AudioCommand c, {double? at}) => held.add(c);

  /// Sends the held commands to [sink] at [now].
  void flush(AudioSink sink, double now) {
    if (held.isEmpty) return;
    final cs = [...held];
    held.clear();
    for (final c in cs) {
      sink.command(c, at: now);
    }
  }

  void snapWrite(SnapWriter w, List<_Emitter> all, List<_Music> music) {
    w
      ..iter(freshMusic, (m) => w.uint(music.indexOf(m)))
      ..list(held, (c) => writeAudioCommand(w, c))
      ..list(emitters, (e) => w.uint(all.indexOf(e)))
      ..iter(live, (e) => w.uint(all.indexOf(e)))
      ..iter(plays, (e) => w.uint(all.indexOf(e)));
  }

  void snapRead(SnapReader r, List<_Emitter> all, List<_Music> music) {
    r.setInto(freshMusic, () => music[r.uint()]);
    r.listInto(held, () => readAudioCommand(r));
    r.listInto(emitters, () => all[r.uint()]);
    r.setInto(live, () => all[r.uint()]);
    r.setInto(plays, () => all[r.uint()]);
  }
}

/// Writes a held command for the bridge's snapshot, as the id, a tag and the
/// command's values.
void writeAudioCommand(SnapWriter w, AudioCommand c) {
  w.int_(c.id);
  switch (c) {
    case StartEvent(:final path, :final seek, :final sound, :final late):
      w
        ..uint(0)
        ..str(path)
        ..f64(seek)
        ..strOrNull(sound)
        ..f64OrNull(late);
    case SetParameter(:final name, :final value):
      w
        ..uint(1)
        ..str(name)
        ..f64(value);
    case SetVolume(:final volume):
      w
        ..uint(2)
        ..f64(volume);
    case StopEvent(:final fade, :final viaParameter, :final keepTail)
        when isChannelStop(c) && keepTail != channelTail:
      w
        ..uint(12)
        ..boolean(fade)
        ..boolean(viaParameter != null)
        ..f64(keepTail!);
    case StopEvent(:final fade, :final viaParameter) when isChannelStop(c):
      w.uint(!fade ? 10 : (viaParameter == null ? 11 : 3));
    case SetPaused(:final paused):
      w
        ..uint(4)
        ..boolean(paused);
    case StopEvent(:final fade):
      w
        ..uint(5)
        ..boolean(fade);
    case SetSpatial(:final azimuth, :final distance, :final cone):
      w
        ..uint(6)
        ..f64(azimuth)
        ..f64(distance)
        ..f64(cone);
    case StartMixState(:final path):
      w
        ..uint(7)
        ..str(path);
    case SetMixStateParameter(:final name, :final value):
      w
        ..uint(8)
        ..str(name)
        ..f64(value);
    case StopMixState():
      w.uint(9);
  }
}

/// The command [writeAudioCommand] wrote.
AudioCommand readAudioCommand(SnapReader r) {
  final id = r.int_();
  return switch (r.uint()) {
    0 => startChannel(
      id,
      r.str(),
      seek: r.f64(),
      voice: r.strOrNull(),
      resync: r.f64OrNull(),
    ),
    1 => SetParameter(id, r.str(), r.f64()),
    2 => channelVolume(id, r.f64()),
    3 => stopChannel(id),
    4 => SetPaused(id, r.boolean()),
    5 => StopEvent(id, fade: r.boolean()),
    6 => SetSpatial(id, r.f64(), r.f64(), r.f64()),
    7 => StartMixState(id, r.str()),
    8 => SetMixStateParameter(id, r.str(), r.f64()),
    9 => StopMixState(id),
    10 => stopChannel(id, immediate: true),
    11 => stopChannel(id, trigger: false),
    12 => stopChannel(
      id,
      immediate: !r.boolean(),
      trigger: r.boolean(),
      tail: r.f64(),
    ),
    final k => throw SnapError('audio command kind $k'),
  };
}
