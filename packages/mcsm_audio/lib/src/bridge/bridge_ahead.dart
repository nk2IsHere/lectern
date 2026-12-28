part of 'bridge.dart';

// A game that runs ahead of its sound, as when a person skips through it. What
// goes on, such as the music, plays through. What ended on the way stops, and
// what began on the way starts.
extension BridgeAhead on AudioBridge {
  /// Calls [f] for every channel that the bridge holds, with the seconds that a
  /// chore's channel has played by the chore's clock. One can come twice.
  void _eachHeld(void Function(_Channel ch, double? seek, bool paused) f) {
    void give(_Channel? ch, {double? seek, bool paused = false}) {
      if (ch != null && !ch.silent) f(ch, seek, paused);
    }

    for (final MapEntry(key: b, value: w) in _watched.entries) {
      for (final ch in w.triggered.values) {
        give(ch, seek: b.time, paused: w.paused);
      }
    }
    for (final e in _emitters) {
      for (final ch in e.instances) {
        give(ch, paused: e.paused);
      }
    }
    for (final m in _music) {
      give(m.channel, paused: m.paused);
    }
    for (final o in _orphans) {
      give(o.channel, paused: o.paused);
    }
    for (final a in _ambience) {
      for (final s in a.slots) {
        give(s.channel, paused: a.paused);
      }
    }
    for (final f in _fades) {
      final began = f.channel.began;
      give(f.channel, seek: began == null ? null : rt.time - began);
    }
    give(_reverb.channel);
  }

  /// Starts [ch] on the output [seek] seconds in and gives it its state.
  void _begin(_Channel ch, double seek, bool paused, double now) {
    final path = ch.def.path;
    if (path == null) return;
    sink.command(
      ch.snapshot
          ? StartMixState(ch.id, path)
          : startChannel(
              ch.id,
              path,
              seek: seek,
              voice: ch.voice,
              resync: resyncTolerance,
            ),
      at: now,
    );
    _tell(ch, now);
    if (paused && !ch.snapshot) {
      sink.command(SetPaused(ch.id, true), at: now);
    }
  }

  /// Sends the volume, the parameters and the place of [ch].
  void _tell(_Channel ch, double now) {
    if (ch.snapshot) {
      for (final e in ch.params.entries) {
        sink.command(SetMixStateParameter(ch.id, e.key, e.value), at: now);
      }
      return;
    }
    if (ch.volume case final v?) {
      sink.command(channelVolume(ch.id, v), at: now);
    }
    for (final e in ch.params.entries) {
      sink.command(SetParameter(ch.id, e.key, e.value), at: now);
    }
    if (ch.distance case final d?) {
      sink.command(SetSpatial(ch.id, ch.azimuth, d, ch.cone), at: now);
    }
  }

  void _end(_Channel ch, double now) => sink.command(
    ch.snapshot ? StopMixState(ch.id) : StopEvent(ch.id),
    at: now,
  );

  /// The game is about to run ahead of the output. The voices stop. The bridge
  /// follows the game into a sink that drops its commands until [arrive].
  void leave() {
    final now = rt.time, left = _left = <int, _Channel>{};
    // What the last frame has asked for is on the output too.
    _frame.flush(sink, now);
    _waiting.clear();
    _quietTill = double.negativeInfinity;
    _eachHeld((ch, _, _) => left[ch.id] = ch);
    left.removeWhere((_, ch) {
      if (ch.voice == null) return false;
      _end(ch, now);
      return true;
    });
  }

  /// The game is where it ran to and [sink] is the output again. A voice line
  /// that is being said stays silent. One that starts within [quiet] seconds
  /// waits for them to pass, as the person may skip on, and joins in then.
  void arrive({double quiet = 0}) {
    final now = rt.time, left = _left ?? const <int, _Channel>{};
    _left = null;
    _frame.held.clear();
    final seen = <int>{};
    _eachHeld((ch, seek, paused) {
      if (!seen.add(ch.id)) return;
      if (ch.voice != null) {
        ch.silent = true;
        return;
      }
      if (left.containsKey(ch.id)) {
        if (ch.snapshot) return _tell(ch, now);
        if (seek == null) {
          _tell(ch, now);
          return sink.command(SetPaused(ch.id, paused), at: now);
        }
        // A chore's sound goes on at another place.
        _end(ch, now);
      }
      _begin(ch, seek ?? 0, paused, now);
    });
    for (final ch in left.values) {
      if (!seen.contains(ch.id)) _end(ch, now);
    }
    _quietTill = now + quiet;
  }

  /// Starts the voice lines that have waited and are still being said.
  void _startWaiting(double now) {
    for (final (b, ch) in _waiting) {
      if (!(_watched[b]?.triggered.containsValue(ch) ?? false)) continue;
      ch.silent = false;
      _begin(ch, b.time, _watched[b]!.paused, now);
    }
    _waiting.clear();
  }
}
