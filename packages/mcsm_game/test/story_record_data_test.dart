@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:mcsm_flow/mcsm_flow.dart' show parseHex64;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

final _slice =
    Platform.environment['MCSM_EP201_SLICE'] ??
    convertedSlice('ep201', season: 's2');

String _sliceOf(String episode) => episode == 'ep201'
    ? _slice
    : convertedSlice(episode, season: 's${episode[2]}');

EpisodeStory _read(String episode, {List<StoryEpisode> later = const []}) {
  final slice = _sliceOf(episode);
  final table = sliceGameFile(slice, 'cooked/branches.json')!;
  return EpisodeStory.read(
    slice,
    jsonDecode(table.readAsString()) as Map,
    later: later,
  );
}

/// The event log of a save slot with the events [data], each a key and its
/// value.
EventStore _log(List<(String, LoggedValue)> data) {
  final log = EventStore('_saveslot1_id.estore');
  return EventStore.fromJson({
    ...log.toJson(),
    'events': [
      for (final (i, (key, value)) in data.indexed)
        {
          'id': i + 1,
          'data': [
            {
              'key': {'sym': hex64(symbolOfLua(key))},
              'values': [value.toJson()],
            },
          ],
        },
    ],
  });
}

/// The story of Season Two's first episode, read from its dialogs.
void main() {
  late final EpisodeStory story;
  StoryChoice at(String id) => story.choices.firstWhere((c) => c.id == id);

  setUpAll(() {
    story = _read('ep201');
  });

  test('a choice has its question, its options and their notes', () {
    final c = at('env_beaconTown#5c9ebfc38ed24d26');
    expect(c.speaker, 'RADAR');
    expect(c.question, isNotEmpty);
    expect(c.color, '#73a924');
    expect(c.options.map((o) => o.text), [
      'Stop worrying.',
      'Don’t disappoint me.',
      'I have faith in you.',
      '',
    ]);
    expect(c.options.map((o) => o.note), [
      ...List.filled(3, 'Radar will remember that.'),
      null,
    ]);
  });

  test('the question is the last line of play and not a shout', () {
    final c = at('env_beaconTownOutskirts#825070197318bfed');
    expect(c.speaker, 'PETRA');
    expect(c.question.length, greaterThan(20));
  });

  test('a new way in the story makes a key choice', () {
    expect(
      _read('ep203').choices.map((c) => c.id),
      contains('env_prisonZombieMine#1f592c02a570b30a'),
    );
  });

  test('a call with a space before its parenthesis counts', () {
    final noted = _read(
      'ep106',
    ).choices.where((c) => c.options.any((o) => o.note != null));
    expect(noted.length, greaterThan(15));
  });

  test('a note whose text depends on the story has the first one', () {
    final c = _read(
      'ep105',
    ).choices.firstWhere((c) => c.id == 'env_newWorld#a295e08d3a736362');
    expect(c.options.any((o) => o.note?.isNotEmpty ?? false), isTrue);
  });

  test('an option gives the later episodes that ask for it', () {
    StoryEpisode of(String id) =>
        (id: id, season: int.parse(id[2]), slice: _sliceOf(id));
    List<List<String>> asked(String id, String choice, List<String> later) => [
      for (final o in _read(
        id,
        later: [for (final e in later) of(e)],
      ).choices.firstWhere((c) => c.id == choice).options)
        o.episodes,
    ];
    expect(
      asked('ep201', 'env_rivalTown#56c07e98ce753d92', ['ep202', 'ep203']),
      [
        <String>[],
        <String>[],
        ['ep202'],
        <String>[],
      ],
    );
    // The second season asks for choices of the first.
    expect(
      asked('ep103', 'env_sorenValley#6b7689f7af0b4780', [
        'ep104',
        'ep107',
        'ep202',
        'ep201',
      ])[1],
      contains('ep104'),
    );
    // A choice without a note becomes a key choice when an episode asks for it.
    const diary = 'env_prisonZombieMine#ebc210a8501c7ab4';
    bool has(List<StoryEpisode> later) =>
        _read('ep203', later: later).choices.any((c) => c.id == diary);
    expect(has([of('ep204'), of('ep205')]), isTrue);
  });

  test('an option gives the dialogs that read its key', () {
    final c = at('env_beaconTownMapShop#a0fb7a74db978367');
    expect(c.options[0].readers, contains('env_seaTempleInterior'));
    expect(c.options[1].readers, isEmpty);
  });

  test('every option has a node of its own', () {
    for (final c in story.choices) {
      for (final o in c.options) {
        expect(o.nodes, isNotEmpty, reason: '${c.id}/${o.index}');
      }
    }
  });

  test('a log gives the option taken at each choice', () {
    const radar = 'env_beaconTown#5c9ebfc38ed24d26';
    const cool = 'env_beaconTownMapShop#a0fb7a74db978367';
    // The first season logs an episode's set, the second its number.
    for (final (set, other) in [
      (const LoggedValue.number(1), const LoggedValue.number(2)),
      (
        LoggedValue.symbol(symbolOfLua('Minecraft201')),
        LoggedValue.symbol(symbolOfLua('Minecraft202')),
      ),
    ]) {
      (String, LoggedValue) begin(LoggedValue episode) =>
          ('Begin Episode', episode);
      (String, LoggedValue) end(LoggedValue episode) =>
          ('End Episode', episode);
      (String, LoggedValue) node(int id) =>
          ('Executing Dialog Node', LoggedValue.symbol(id));
      (String, LoggedValue) pick(String id, int option) =>
          node(at(id).options[option].nodes.first);

      Map<String, int> taken(List<(String, LoggedValue)> data) =>
          story.run(_log(data), 'Minecraft201', 1).taken;

      expect(taken([begin(set), pick(radar, 2), pick(cool, 0)]), {
        radar: 2,
        cool: 0,
      });
      // The last option of a choice made twice counts.
      expect(taken([begin(set), pick(radar, 2), pick(radar, 1)]), {radar: 1});
      // A finished run stays until the next one has a choice.
      expect(taken([begin(set), pick(radar, 2), end(set), begin(set)]), {
        radar: 2,
      });
      expect(
        taken([
          begin(set),
          pick(radar, 2),
          end(set),
          begin(set),
          pick(cool, 1),
        ]),
        {cool: 1},
      );
      // Another episode's nodes do not count.
      expect(taken([begin(other), pick(radar, 2)]), isEmpty);
      // A node that several options share tells nothing.
      expect(
        taken([begin(set), node(parseHex64('86207c31d65df1e9'))]),
        isEmpty,
      );
    }
  });
}
