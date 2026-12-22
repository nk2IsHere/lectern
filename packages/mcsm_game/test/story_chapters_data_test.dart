@Tags(['slicedata'])
library;

import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:mcsm_flow/mcsm_flow.dart' show parseHex64;
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import '../tool/src/story_chapters.dart';

const _files = '../../mods/examples/flowchart/story';

/// The exceptions of each episode. `leftOut` has the key choices that its file
/// leaves out, by the reason. `anyOrder` has groups of choices whose order the
/// player decides and `canBeMissed` a node of each split that a player can
/// pass by. `inferred` has the choices that no log took. `askedNotTold` has
/// the nodes that a later episode asks for and the chart does not show.
final _notes =
    jsonDecode(File('test/fixtures/story_chapters.json').readAsStringSync())
        as Map;

/// The runs in the save logs of this computer, each once, by episode.
late final Map<String, List<LoggedRun>> _runs;

void main() {
  setUpAll(() {
    final seen = <String>{};
    _runs = {};
    for (final log in storyLogs()) {
      for (final r in storyRuns(log.read())) {
        if (seen.add('${r.episode} ${r.nodes.join(' ')}')) {
          (_runs[r.episode] ??= []).add(r);
        }
      }
    }
  });

  for (final episode in storyEpisodes) {
    group(episode, () => _episode(episode));
  }
}

void _episode(String episode) {
  final slice = storySlice(episode);
  late final EpisodeStory story;
  late final List<StoryChapter> chapters;
  late final Map<String, StoryChoice> byId;
  late final Set<String> leftOut;

  final flows = <String, List<Map>>{};
  List<Map> nodesOf(String dialog) =>
      flows[dialog] ??= dialogNodes(slice, dialog);

  setUpAll(() {
    story = storyOf(episode);
    byId = {for (final c in story.choices) c.id: c};
    chapters = readChapters(File('$_files/$episode.lua'));
    leftOut = {
      for (final ids
          in ((_notes[episode] as Map)['leftOut'] as Map).values.cast<List>())
        ...ids.cast<String>(),
    };
  });

  test('every key choice has one place or a reason to be left out', () {
    final placed = [for (final c in chapters) ...c.choices.map((c) => c.id)];
    expect(placed.toSet(), hasLength(placed.length));
    expect({...placed, ...leftOut}, byId.keys.toSet());
    expect(placed.toSet().intersection(leftOut), isEmpty);
  });

  test('the titles fit their buttons and every option has words', () {
    final titles = chapters.map((c) => c.title);
    expect(titles.toSet(), hasLength(chapters.length));
    expect(titles.where((t) => t.length > 16), isEmpty);
    expect(chapters.expand((c) => c.ways).where((w) => w.title.isEmpty), []);
    for (final c in chapters.expand((c) => c.choices)) {
      final options = byId[c.id]!.options;
      expect(c.labels.length, lessThanOrEqualTo(options.length), reason: c.id);
      for (final (i, label) in c.labels.indexed) {
        expect(label.isEmpty, options[i].text.isNotEmpty, reason: '${c.id} $i');
      }
      final bare = [
        for (final o in options)
          if (o.text.isEmpty && c.labels.elementAtOrNull(o.index) == null)
            o.index,
      ];
      // The silence of a timed choice.
      if (options.any((o) => o.text.isNotEmpty)) {
        bare.remove(options.length - 1);
      }
      expect(bare, isEmpty, reason: c.id);
    }
  });

  test('a point starts a scene of its chapter', () {
    final points = storyPoints(slice);
    var last = 0, act = 1;
    for (final c in chapters) {
      expect(c.act, greaterThanOrEqualTo(act), reason: c.title);
      act = c.act;
      for (final p in [c.point, ...c.ways.map((w) => w.point)].nonNulls) {
        final point = points[p - 1];
        expect(point.script, isNotNull, reason: '${c.title}: point $p');
        expect(
          sceneDialogs(
            slice,
            point,
          ).intersection({for (final d in c.dialogs) d.toLowerCase()}),
          isNotEmpty,
          reason: '${c.title}: point $p is ${point.script}',
        );
      }
      if (c.point case final p?) {
        expect(p, greaterThan(last), reason: c.title);
        last = p;
      }
    }
  });

  test('a way has nodes of its own', () {
    final seen = <String>{};
    for (final c in chapters) {
      for (final split in c.items.whereType<ChapterWays>()) {
        expect(split.ways.length, greaterThan(1), reason: c.title);
      }
      for (final w in c.ways) {
        expect(w.when.isEmpty, w.after != null, reason: w.title);
        for (final n in w.when) {
          expect(seen.add('${c.title} $n'), isTrue, reason: n);
          final [dialog, node] = n.split('#');
          expect(
            nodesOf(dialog).map((n) => n['id']),
            contains(node),
            reason: n,
          );
        }
        if (w.after case (final id, final option)?) {
          expect(byId, contains(id));
          expect(option, inInclusiveRange(1, byId[id]!.options.length));
        }
      }
    }
  });

  /// The place of each choice and each split in the chart. The choices of a
  /// free walk share one place. The ways of a split start at the same one.
  ({Map<String, int> choices, Map<ChapterWays, int> splits}) places() {
    final out = <String, int>{}, splits = <ChapterWays, int>{};
    var at = 0;
    for (final c in chapters) {
      for (final i in c.items) {
        at++;
        if (i is ChapterChoice) out[i.id] = at;
        if (i is! ChapterWays) continue;
        final start = splits[i] = at;
        for (final w in i.ways) {
          for (final (k, x) in w.choices.indexed) {
            out[x.id] = start + k;
            at = max(at, start + k);
          }
        }
      }
    }
    for (final group
        in ((_notes[episode] as Map)['anyOrder'] as List? ?? const [])
            .cast<List>()) {
      for (final id in group) {
        out[id as String] = out[group.first]!;
      }
    }
    return (choices: out, splits: splits);
  }

  /// The runs with the choices they took and the places of those. A log can
  /// hold an episode twice without a begin between, which gives no order and
  /// is left out.
  Iterable<({Set<int> nodes, Set<int> places, List<(String, int)> taken})>
  runs() sync* {
    final place = places().choices;
    final reader = StoryTaken(story);
    for (final r in _runs[episode] ?? const <LoggedRun>[]) {
      final all = reader.of(r.nodes);
      final seen = <String>{};
      var last = 0, twice = false;
      for (final (id, _) in all) {
        final p = place[id];
        if (p == null) continue;
        if (!seen.add(id) && last - p > 3) twice = true;
        last = max(last, p);
      }
      if (twice || seen.isEmpty) continue;
      yield (
        nodes: r.nodes.toSet(),
        places: {for (final id in seen) place[id]!},
        taken: all,
      );
    }
  }

  test('the chart tells what later episodes ask for', () {
    final told = {
      for (final c in chapters) ...{
        for (final x in c.choices)
          for (final o in byId[x.id]!.options) ...o.nodes,
        for (final w in c.ways)
          for (final n in w.when) parseHex64(n.split('#')[1]),
      },
      for (final c in story.choices)
        if (leftOut.contains(c.id))
          for (final o in c.options)
            if (o.episodes.isEmpty) ...o.nodes,
    };
    final dialogs = {
      for (final f in sliceFiles(slice, 'flows'))
        f.baseName.replaceAll('.flow.json', ''),
    };
    final asked = <String>{
      for (final d in dialogs)
        for (final n in nodesOf(d))
          if (story.carried.containsKey(parseHex64(n['id'] as String)) &&
              !told.contains(parseHex64(n['id'] as String)))
            '$d#${n['id']}',
    };
    expect(asked, {
      ...((_notes[episode] as Map)['askedNotTold'] as List? ?? const [])
          .cast<String>(),
    });
  });

  test('the logs took the choices in this order', () {
    final place = places().choices;
    for (final r in runs()) {
      final seen = <String>{};
      var last = '';
      for (final (id, _) in r.taken) {
        if (!place.containsKey(id) || !seen.add(id)) continue;
        if (last.isNotEmpty) {
          expect(
            place[id],
            greaterThanOrEqualTo(place[last]!),
            reason: '$last before $id',
          );
        }
        last = id;
      }
    }
  });

  test('the logs tell the ways', () {
    final splits = places().splits;
    final canBeMissed = {
      ...((_notes[episode] as Map)['canBeMissed'] as List? ?? const []),
    };
    for (final r in runs()) {
      // A run of a few choices is a test that jumps between scenes.
      if (r.places.length < 6) continue;
      final ran = r.nodes;
      final taken = {for (final (id, option) in r.taken) id: option};
      for (final c in chapters) {
        for (final split in c.items.whereType<ChapterWays>()) {
          final on = [
            for (final w in split.ways)
              if (w.when.any(
                    (n) => ran.contains(parseHex64(n.split('#')[1])),
                  ) ||
                  w.after != null && taken[w.after!.$1] == w.after!.$2 - 1)
                w,
          ];
          final reason = '${c.title}: ${on.map((w) => w.title)}';
          expect(on.length, lessThan(2), reason: reason);
          // A run can leave out scenes. Choices close to the split on both
          // sides show that it came by.
          final at = splits[split]!;
          final past = at + split.ways.map((w) => w.choices.length).reduce(max);
          if (r.places.any((p) => p < at && p > at - 3) &&
              r.places.any((p) => p >= past && p < past + 3) &&
              !split.ways.any((w) => w.when.any(canBeMissed.contains))) {
            expect(on, isNotEmpty, reason: reason);
          }
          // A run that starts after the split does not tell its way.
          if (on.isEmpty) continue;
          for (final w in split.ways) {
            if (on.contains(w)) continue;
            expect(
              w.choices.where((x) => taken.containsKey(x.id)).map((x) => x.id),
              isEmpty,
              reason: '$reason and not ${w.title}',
            );
          }
        }
      }
    }
  });

  // The game ships whole playthroughs of its first season alone. Those of the
  // second are recorded runs, which not every machine has.
  final whole = mcsmPath('evidence/u6g/stores/r204');
  test(
    'the logs cover the choices, but for those noted',
    () {
      final reader = StoryTaken(story);
      final met = {
        for (final r in _runs[episode] ?? const <LoggedRun>[])
          for (final (id, _) in reader.of(r.nodes)) id,
      };
      final noted = ((_notes[episode] as Map)['inferred'] as List? ?? const [])
          .cast<String>()
          .toSet();
      expect(byId.keys.toSet().difference(met).difference(noted), isEmpty);
    },
    skip: episode.startsWith('ep2') && !Directory(whole).existsSync()
        ? 'no recorded season in $whole'
        : false,
  );
}
