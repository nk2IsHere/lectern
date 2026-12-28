import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:prismarine_snap/prismarine_snap.dart';
import 'package:test/test.dart';

/// The bridge's snapshot codec keeps its tags and bytes for every command
/// form the bridge sends, so recorded snapshots read as before.
void main() {
  final forms = <(AudioCommand, void Function(SnapWriter))>[
    (
      startChannel(1, 'event:/a', seek: 0.25, voice: 'v.mp3', resync: 0.5),
      (w) => w
        ..int_(1)
        ..uint(0)
        ..str('event:/a')
        ..f64(0.25)
        ..strOrNull('v.mp3')
        ..f64OrNull(0.5),
    ),
    (
      const StartEvent(2, 'event:/b'),
      (w) => w
        ..int_(2)
        ..uint(0)
        ..str('event:/b')
        ..f64(0)
        ..strOrNull(null)
        ..f64OrNull(null),
    ),
    (
      const SetParameter(3, 'P', 0.5),
      (w) => w
        ..int_(3)
        ..uint(1)
        ..str('P')
        ..f64(0.5),
    ),
    (
      channelVolume(4, 0.75),
      (w) => w
        ..int_(4)
        ..uint(2)
        ..f64(0.75),
    ),
    (
      stopChannel(5),
      (w) => w
        ..int_(5)
        ..uint(3),
    ),
    (
      stopChannel(5, immediate: true, tail: 2),
      (w) => w
        ..int_(5)
        ..uint(12)
        ..boolean(false)
        ..boolean(false)
        ..f64(2),
    ),
    (
      const SetPaused(6, true),
      (w) => w
        ..int_(6)
        ..uint(4)
        ..boolean(true),
    ),
    (
      const StopEvent(7, fade: false),
      (w) => w
        ..int_(7)
        ..uint(5)
        ..boolean(false),
    ),
    (
      const SetSpatial(8, 90, 3, 45),
      (w) => w
        ..int_(8)
        ..uint(6)
        ..f64(90)
        ..f64(3)
        ..f64(45),
    ),
    (
      const StartMixState(9, 'snapshot:/s'),
      (w) => w
        ..int_(9)
        ..uint(7)
        ..str('snapshot:/s'),
    ),
    (
      const SetMixStateParameter(10, 'I', 1),
      (w) => w
        ..int_(10)
        ..uint(8)
        ..str('I')
        ..f64(1),
    ),
    (
      const StopMixState(11),
      (w) => w
        ..int_(11)
        ..uint(9),
    ),
    (
      stopChannel(12, immediate: true),
      (w) => w
        ..int_(12)
        ..uint(10),
    ),
    (
      stopChannel(13, trigger: false),
      (w) => w
        ..int_(13)
        ..uint(11),
    ),
  ];

  test('every held command form writes its tag and values', () {
    for (final (c, expected) in forms) {
      final a = SnapWriter(SnapRegistry());
      writeAudioCommand(a, c);
      final b = SnapWriter(SnapRegistry());
      expected(b);
      expect(a.takeBytes(), b.takeBytes(), reason: '$c');
    }
  });

  test('a held command reads back as the form it was', () {
    for (final (c, _) in forms) {
      final w = SnapWriter(SnapRegistry());
      writeAudioCommand(w, c);
      final r = readAudioCommand(SnapReader(SnapRegistry(), w.takeBytes()));
      expect(commandToJson(r), commandToJson(c), reason: '$c');
    }
  });

  test('a session log line keeps an aside start apart from a channel', () {
    final aside = commandFromJson(
      commandToJson(const StartEvent(7, 'event:/ui', aside: true)),
    );
    expect(aside, isA<StartEvent>().having((s) => s.aside, 'aside', isTrue));
    final channel = commandFromJson(
      commandToJson(const StartEvent(8, 'event:/a')),
    );
    expect(channel, isA<StartEvent>().having((s) => s.aside, 'aside', isFalse));
  });

  test('a session log line keeps a stop without Stop Trigger apart', () {
    final c = commandFromJson(commandToJson(stopChannel(9, trigger: false)));
    expect(
      c,
      isA<StopEvent>()
          .having((s) => s.fade, 'fade', isTrue)
          .having((s) => s.viaParameter, 'viaParameter', isNull)
          .having((s) => s.keepTail, 'keepTail', channelTail),
    );
  });
}
