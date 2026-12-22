// Writes the first version of an episode's chapter file for the flowchart
// (mods/examples/flowchart/story). A person then corrects the titles, the
// splits and the order. The corrected file is the source from there on.
// Usage: --help.
import 'dart:io';

import 'src/story_chapters.dart';

const _usage = r'''
First version of the flowchart's chapters: the key choices of an episode in
the order of the logged playthroughs, below the prepared points that start
their scenes. The titles are the names of the scene scripts.

dart run tool/story_chapters.dart <episode>... [--out=<folder>] [--force]

--out: the folder of the files (default ../../mods/examples/flowchart/story).
--force: writes over an existing file and loses the corrections made in it.
''';

void main(List<String> args) {
  final episodes = args.where((a) => !a.startsWith('--')).toList();
  final unknown = episodes.where((e) => !storyEpisodes.contains(e));
  if (episodes.isEmpty || args.contains('--help') || unknown.isNotEmpty) {
    if (unknown.isNotEmpty) print('Unknown episode: ${unknown.join(', ')}');
    print(_usage);
    exitCode = args.contains('--help') ? 0 : 64;
    return;
  }
  final out = args
      .where((a) => a.startsWith('--out='))
      .map((a) => a.substring(6))
      .followedBy(['../../mods/examples/flowchart/story'])
      .first;
  final files = {for (final e in episodes) e: File('$out/$e.lua')};
  final kept = files.values.where((f) => f.existsSync());
  if (kept.isNotEmpty && !args.contains('--force')) {
    print(
      'These files exist: ${kept.map((f) => f.path).join(', ')}. '
      'Pass --force to write over them.',
    );
    exitCode = 73;
    return;
  }
  final runs = [
    for (final log in storyLogs()) ...storyRuns(log.read(), episodes),
  ];
  for (final MapEntry(key: episode, value: f) in files.entries) {
    final story = storyOf(episode);
    final taken = StoryTaken(story);
    final order = _merged([
      for (final r in runs)
        if (r.episode == episode)
          {for (final (id, _) in taken.of(r.nodes)) id}.toList(),
    ]);
    final rest = [
      for (final c in story.choices)
        if (!order.contains(c.id)) c.id,
    ];
    f.parent.createSync(recursive: true);
    f.writeAsStringSync(_file(storySlice(episode), order, rest));
    print(
      '${f.path}: ${order.length} choices in the order of the logs and '
      '${rest.length} that no log has, at the end',
    );
  }
}

/// One order of the ids in [runs], the longest run first. An id that a later
/// run adds stands after the one before it there.
List<String> _merged(List<List<String>> runs) {
  runs.sort((a, b) => b.length - a.length);
  final out = <String>[];
  for (final run in runs) {
    var at = 0;
    for (final id in run) {
      final i = out.indexOf(id);
      if (i < 0) out.insert(at, id);
      at = (i < 0 ? at : i) + 1;
    }
  }
  return out;
}

typedef _Point = ({int number, int act, String title, Set<String> dialogs});

String _file(String slice, List<String> order, List<String> rest) {
  final points = <_Point>[];
  var act = 0;
  for (final (i, p) in storyPoints(slice).indexed) {
    if (p.script == null) {
      act++;
      continue;
    }
    // The recap plays the dialog of the scene after it.
    if (p.script!.toLowerCase().startsWith('previouslyon')) continue;
    points.add((
      number: i + 1,
      act: act,
      title: p.script!.replaceAll('.lua', ''),
      dialogs: sceneDialogs(slice, p),
    ));
  }
  final b = StringBuffer('return {\n');
  var at = -1;
  var open = false;
  for (final id in order.followedBy(rest)) {
    final dialog = id.split('#').first.toLowerCase();
    final here = at >= 0 && points[at].dialogs.contains(dialog);
    bool plays(_Point p) => p.dialogs.contains(dialog);
    var next = here ? at : points.indexWhere(plays, at + 1);
    if (next < 0) next = points.indexWhere(plays);
    if (next < 0) next = at < 0 ? 0 : at;
    if (next != at || !open) {
      if (open) b.write('  } },\n');
      at = next;
      open = true;
      final p = points[at];
      b.write(
        '  { title = "${p.title}", act = ${p.act}, point = ${p.number}, '
        'choices = {\n',
      );
    }
    b.write('    "$id",\n');
  }
  if (open) b.write('  } },\n');
  b.write('}\n');
  return b.toString();
}
