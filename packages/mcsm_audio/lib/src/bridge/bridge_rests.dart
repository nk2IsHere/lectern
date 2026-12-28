part of 'bridge.dart';

/// The seconds left under which a sound plays out after its chore, with the
/// mod Original Game Fixes. The game cuts it off with more than [channelTail]
/// left (docs/quirks/Q-ep201-temple-door-sounds-cut.md).
const soundRest = 2.0;

/// The seconds in which a longer sound fades out after its chore, one of
/// `bus:/Music` and any other
/// (docs/quirks/Q-ep107-timelock-music-cut.md).
const musicFade = 1.5, soundFade = 0.4;

/// The shortest release of an event, in seconds, that ends it softly on its
/// own.
const _softRelease = 0.2;

extension _BridgeRests on AudioBridge {
  /// Ends the sounds of [w], whose chore went. The mod Original Game Fixes
  /// lets them play out or fade.
  void _leave(_Watch w, double now) {
    for (final ch in w.triggered.values) {
      if (ch == null || ch.silent) continue;
      if (!rt.slice.fixes || ch.snapshot || w.paused || ch.volume == 0) {
        _stop(ch, now);
      } else if (ch.voice != null) {
        final rests = w.binding.resource.playsOut;
        if (rests) _rests[w.binding.agentInst.sceneAgent] = ch;
        _stop(ch, now, tail: rests ? lineOverlap : channelTail);
      } else {
        _leaveSound(ch, now);
      }
    }
    w.triggered.clear();
  }

  void _leaveSound(_Channel ch, double now) {
    final d = ch.def, bus = d.inputBus?.outputPath ?? '';
    final immediate = rt.engine.rules.immediateStops;
    // An event on no bus of its own is a mix event and makes no sound.
    final top = bus.split('/').elementAtOrNull(1) ?? '';
    final ends =
        !immediate &&
        d.parameters.any((p) => p.name.toLowerCase() == 'stop trigger');
    if (top.isEmpty || ends) return _stop(ch, now);
    final rest = top == 'Voice' ? lineOverlap : soundRest;
    final length = d.timeline.length / timelineRate;
    final began = ch.began;
    // The position is not known after a snapshot, and the output decides.
    if (began == null || d.oneShot && length - (now - began) < rest) {
      return _stop(ch, now, tail: rest);
    }
    if (_release(d) >= _softRelease) {
      return sink.command(stopChannel(ch.id, trigger: false), at: now);
    }
    _fades.add(
      _Fade(ch, ch.volume ?? 1, top == 'Music' ? musicFade : soundFade),
    );
  }

  /// A line of [agent] starts and ends the rest of the one before it.
  void _endRest(String agent, double now) {
    if (_rests.isEmpty) return;
    if (_rests.remove(agent) case final ch?) {
      sink.command(StopEvent(ch.id), at: now);
    }
  }

  /// The seconds of the release on the volume of [d], 0 for none.
  static double _release(EventDef d) {
    for (final p in d.masterTrack.properties) {
      if (p.index != Prop.volume) continue;
      for (final m in p.modulators) {
        if (m.type == 'ahdsr') return m.release;
      }
    }
    return 0;
  }
}
