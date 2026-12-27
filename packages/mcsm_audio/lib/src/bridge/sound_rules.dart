import 'package:prismarine_audio/prismarine_audio.dart';

/// Telltale's sound rules as the engine's commands and rules, from
/// formats/telltale/sound-runtime.md.
///
/// FMOD's position trails the game's start by about one 1024-frame mix block
/// ("A zero volume near the end is dropped"). A late start resyncs past
/// 0.1 s only, and a voice's length is Sound::getLength in whole ms ("The
/// start position").
const telltaleRules = AudioRules(
  reportLag: 1024,
  lateStartMinimum: 0.1,
  wholeMsLengths: true,
);

/// Telltale's resync tolerance. A channel started this late or later starts
/// at its wanted position.
const resyncTolerance = 0.5;

/// The seconds left under which a one-shot channel rings out. A stop or a
/// zero volume does not touch it.
const channelTail = 0.5;

/// The event parameter that a channel stop sets when the event has it.
const stopTrigger = 'Stop Trigger';

/// A channel's start. [voice] is the file of its voice line. With the
/// tolerance [resync], [seek] is the position the channel should be at.
StartEvent startChannel(
  int id,
  String path, {
  double seek = 0,
  String? voice,
  double? resync,
}) => StartEvent(id, path, seek: seek, sound: voice, late: resync);

/// A channel's volume, dropped when it is zero near the end of a one-shot.
SetVolume channelVolume(int id, double volume) =>
    SetVolume(id, volume, keepTail: channelTail);

/// Telltale's `StopChannel` (formats/telltale/sound-runtime.md "Chore end
/// or kill"). A one-shot with less than 0.5 s left rings out. Else the stop
/// sets `Stop Trigger` to 1 when the event has it and [trigger] is true, else
/// it stops with fade-out. [immediate] stops it at once and never through
/// `Stop Trigger`, as Minecraft2.exe does (formats/s2/sound-frame.md "Stops
/// and start positions"). [tail] is the seconds left under which it rings out,
/// more than the exe's with the mod Original Game Fixes alone.
StopEvent stopChannel(
  int id, {
  bool immediate = false,
  bool trigger = true,
  double tail = channelTail,
}) => StopEvent(
  id,
  fade: !immediate,
  viaParameter: immediate || !trigger ? null : stopTrigger,
  keepTail: tail,
);

/// [c] is a channel stop of [stopChannel].
bool isChannelStop(StopEvent c) =>
    c.keepTail != null &&
    (c.viaParameter == null || (c.fade && c.viaParameter == stopTrigger));

/// The bridge's stop of a channel of [d]. An event that loops and whose
/// `Stop Trigger` drives nothing gets the fade-out stop in place of the
/// parameter. [INF] from S1's `mus_PreviouslyOn` (Ep102 to Ep108), which
/// loops without reading the `Stop Trigger` it declares while the exe ends
/// it. The oracle check is pending (areas/audio.md, open items).
StopEvent stopChannelOf(
  int id,
  EventDef d, {
  bool immediate = false,
  double tail = channelTail,
}) => stopChannel(
  id,
  immediate: immediate,
  trigger: stopsByTrigger(d),
  tail: tail,
);

final _stopsByTrigger = Expando<bool>();

/// A channel stop of [d] sets its `Stop Trigger` when it has one. False
/// for an event that loops and has a `Stop Trigger` that drives nothing.
bool stopsByTrigger(EventDef d) => _stopsByTrigger[d] ??=
    d.oneShot ||
    !d.parameters.any((p) => p.name.toLowerCase() == 'stop trigger') ||
    drivesParameter(d, stopTrigger);

/// A transition's condition, an automation curve or a parameter sheet of
/// [d] reads its parameter [name]. The parameters of nested events are
/// their own and are not searched.
bool drivesParameter(EventDef d, String name) {
  final key = name.toLowerCase();
  final p = d.parameters.where((p) => p.name.toLowerCase() == key).firstOrNull;
  if (p == null) return false;
  if (p.instruments.isNotEmpty) return true;
  if (d.timeline.transitions.any((t) => t.conditionParameter == p.guid)) {
    return true;
  }
  bool reads(PropertyDef? q) =>
      q != null &&
      q.automation.any(
        (a) =>
            !a.onTimeline &&
            (a.parameterGuid == p.guid ||
                a.parameterName?.toLowerCase() == key),
      );
  bool instrument(InstrumentDef i) =>
      i.properties.any(reads) || i.entries.any((e) => instrument(e.$2));
  final strips = [?d.inputBus, d.masterTrack, ...d.tracks, ...d.returns];
  final mix = d.mixState;
  return strips.any(
        (s) =>
            s.properties.any(reads) ||
            s.effects.any((e) => e.properties.any(reads)),
      ) ||
      d.timeline.placements.any((pl) => instrument(pl.instrument)) ||
      d.parameters.any(
        (q) => q.instruments.any((s) => instrument(s.instrument)),
      ) ||
      (mix != null &&
          (reads(mix.intensityProperty) ||
              mix.entries.any((e) => reads(e.automation))));
}

/// The event's user property `IgnorePlayerOrigin` is set: Telltale plays it
/// at its own position, not moved by the listener's player origin (see
/// formats/telltale/sound-runtime.md, "Player origin").
bool ignoresPlayerOrigin(EventDef d) =>
    (d.userProperties['IgnorePlayerOrigin'] ?? 0) != 0;
