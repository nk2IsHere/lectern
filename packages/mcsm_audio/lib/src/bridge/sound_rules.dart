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

/// Telltale's `StopChannel` (see formats/telltale/sound-runtime.md, "Chore
/// end or kill"): a one-shot with less than 0.5 s left rings out; else
/// `Stop Trigger` = 1 when the event has it (no stop); else stop with
/// fade-out. [immediate] stops it at once instead, never through `Stop
/// Trigger`, as Minecraft2.exe does (formats/s2/sound-frame.md "Stops and
/// start positions").
StopEvent stopChannel(int id, {bool immediate = false}) => StopEvent(
  id,
  fade: !immediate,
  viaParameter: immediate ? null : stopTrigger,
  keepTail: channelTail,
);

/// [c] is a channel stop of [stopChannel].
bool isChannelStop(StopEvent c) =>
    c.keepTail == channelTail &&
    (c.fade ? c.viaParameter == stopTrigger : c.viaParameter == null);

/// The event's user property `IgnorePlayerOrigin` is set: Telltale plays it
/// at its own position, not moved by the listener's player origin (see
/// formats/telltale/sound-runtime.md, "Player origin").
bool ignoresPlayerOrigin(EventDef d) =>
    (d.userProperties['IgnorePlayerOrigin'] ?? 0) != 0;
