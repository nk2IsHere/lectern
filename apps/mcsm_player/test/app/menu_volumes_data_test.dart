@Tags(['slicedata'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio/mcsm_audio.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/sim/pref_volumes.dart';

final class _Recorder implements AudioSink {
  final log = <AudioCommand>[];
  @override
  void command(AudioCommand c, {double? at}) => log.add(c);
}

/// The volumes that the main menu sends to S1's live backdrop reach the
/// mix states of its session's audio, read from the game folder's S1
/// season without a store.
void main() {
  final first = readCatalog()[1]?.where((e) => e.isEpisode).firstOrNull;

  test("a volume pref from the host sets the session's mix state", () {
    final game = GameSession(first!.path, timeSeed: fixedTimeSeed)
      ..initEngine();
    final sink = _Recorder();
    final volumes = PrefVolumes()..apply(game, sink);
    expect(sink.log, isEmpty);
    applyInput(game, const [
      PrefOp('Volume Music', 0.25),
      PrefOp('Volume Master', 0.5),
    ]);
    volumes.apply(game, sink);
    expect(
      [
        for (final c in sink.log.whereType<SetMixStateParameter>())
          '${c.id} ${c.value}',
      ],
      [
        '${(1 << 29) + PlayerVolume.master.index} 0.5',
        '${(1 << 29) + PlayerVolume.music.index} 0.25',
      ],
    );
    final prefs = game.runtime.props.byStoreKey('prefs.prop')!;
    expect(prefs.get(symbolOfLua('Volume Music'))?.type, 'float');
  }, skip: first == null);
}
