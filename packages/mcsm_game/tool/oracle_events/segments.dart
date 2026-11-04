// A multi-scene run compared scene by scene: each segment from its own
// anchor to the swap that ends it, as the frames between scenes follow the
// next location's loads (areas/s2.md "Episode 201").
import 'compare.dart';

/// One scene of a run: from [anchor] (compare.dart's [anchorIndex]) to the
/// swap before [endScene]'s close (compare.dart's [untilClose]), with
/// [ignore]d `<kind>:<name>` events left out on both sides.
class Segment {
  const Segment(
    this.name,
    this.anchor, {
    this.endScene,
    this.ignore = const {},
  });
  final String name;
  final String anchor;
  final String? endScene;
  final Set<String> ignore;

  /// [oracleLines] and [portLines] compared over this segment.
  List<KindReport> compare(
    List<Map<String, Object?>> oracleLines,
    List<Map<String, Object?>> portLines,
    Map<String, String> soundNames,
  ) {
    var oracle = oracleEvents(oracleLines, anchor, soundNames);
    var port = portEvents(portLines, anchor);
    if (endScene case final scene?) {
      oracle = untilClose(oracle, scene);
      port = untilClose(port, scene);
    }
    bool keep(LogEvent e) => !ignore.contains('${e.kind}:${e.name}');
    return compareLogs(oracle.where(keep).toList(), port.where(keep).toList());
  }
}

/// A new game of Ep201 to BeaconTown: the recap from its open to its swap,
/// the treasure room from its first chore (the swap's dialog starts a frame
/// earlier or later as its resources load) to its swap.
const ep201NewGameSegments = <Segment>[
  Segment(
    'recap',
    'adv_previouslyOnMC201.scene',
    endScene: 'adv_previouslyOnMC201.scene',
  ),
  Segment(
    'treasure room',
    'env_orderHallTreasureRoom_intro_cs_Enter_1.chore',
    endScene: 'adv_orderHallTreasureRoom201.scene',
    ignore: {'scene_close:adv_previouslyonmc201.scene'},
  ),
];

/// Ep201 to the caves: the new game's segments, then BeaconTown from its
/// first chore to its swap (the comparison drive,
/// areas/s2.md "Episode 201").
const ep201BeaconTownSegments = <Segment>[
  ...ep201NewGameSegments,
  Segment(
    'beacon town',
    'env_beaconTown_cs_Enter_7.chore',
    endScene: 'adv_beaconTown.scene',
    // The swap's LoadScript of the caves' script is the branch script's
    // `scene_end`, a frame before the close.
    ignore: {'scene_close:adv_orderhalltreasureroom201.scene', 'scene_end:'},
  ),
];

/// Ep201 to CaveWonders: then the caves' tunnels from their first chore to
/// the swap to CaveWonders (the fights, the chase and its QTEs driven).
const ep201CavesSegments = <Segment>[
  ...ep201BeaconTownSegments,
  Segment(
    'cave tunnels',
    'env_caveWondersTunnels_cs_wheresPetra_1.chore',
    endScene: 'adv_caveWondersTunnels.scene',
    ignore: {'scene_close:adv_beacontown.scene', 'scene_end:'},
  ),
];

/// The differences of [reports] in the verdict's kinds (every kind but
/// [informationalKinds]), one line each: `<segment>\t<kind>\t<what>`, what
/// being `exe only <t> <name>`, `port only <t> <name>` or
/// `late <name> exe <t> port <t>`.
List<String> segmentDifferences(String segment, List<KindReport> reports) => [
  for (final r in reports)
    if (!informationalKinds.contains(r.kind)) ...[
      for (final e in r.onlyOracle)
        '$segment\t${r.kind}\texe only ${e.t.toStringAsFixed(3)} ${e.name}',
      for (final e in r.onlyPort)
        '$segment\t${r.kind}\tport only ${e.t.toStringAsFixed(3)} ${e.name}',
      for (final (a, b) in r.late(1 / 60))
        '$segment\t${r.kind}\tlate ${a.name} exe ${a.t.toStringAsFixed(3)} '
            'port ${b.t.toStringAsFixed(3)}',
    ],
];

/// The segment lists `oracle_events.dart --segments` knows.
const segmentSets = {
  'ep201-newgame': ep201NewGameSegments,
  'ep201-beacontown': ep201BeaconTownSegments,
  'ep201-caves': ep201CavesSegments,
};
