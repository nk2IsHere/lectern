import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_tool/src/game/game_folder.dart';
import 'package:mcsm_tool/src/game/game_import.dart';
import 'package:mcsm_tool/src/game/game_rebase.dart';
import 'package:test/test.dart';

/// `mcsm game import` of a game folder `a` made from three episodes, whose
/// season takes the clip that two of them share, into folders without a
/// season and with one made from the first episode alone.
void main() {
  late Directory tmp;
  late String a;
  setUp(() async {
    tmp = Directory.systemTemp.createTempSync('game_import');
    for (final (e, clip) in [('ep1', 'old'), ('ep2', 'new'), ('ep3', 'new')]) {
      void write(String rel, String text) => (File(
        '${tmp.path}/slices/$e/$rel',
      )..parent.createSync(recursive: true)).writeAsStringSync(text);
      write('manifest.json', '{"slice": "$e", "format": $gameFormat}');
      write('animations/clip.glb', clip);
      write('textures/t.png', 'same');
    }
    a = '${tmp.path}/a';
    await buildGameFolder(a, [
      for (final e in ['ep1', 'ep2', 'ep3'])
        (season: 's1', name: e, dir: '${tmp.path}/slices/$e'),
    ]);
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  GameSource source(String e) =>
      (season: 's1', name: e, dir: '${tmp.path}/slices/$e');

  test('a whole game folder comes into an empty one as it is', () async {
    final b = '${tmp.path}/b';
    File('$a/ui.yml').writeAsStringSync('path: mods/ui\n');
    final out = StringBuffer();
    final run = await importOverlays(b, [a], out: out);
    expect(File('$b/ui.yml').readAsStringSync(), 'path: mods/ui\n');
    expect(run.taken, unorderedEquals(['ep1', 'ep2', 'ep3']), reason: '$out');
    expect(out.toString(), contains('s1: copied whole'));
    expect(foreignOverlays(b), isEmpty);
    for (final e in ['ep1', 'ep2', 'ep3']) {
      expect(await checkGameEpisode(b, source(e)), isEmpty, reason: e);
    }
    expect(
      Directory(b).listSync().map((d) => baseNameOf(d.path)),
      isNot(contains(endsWith('.import'))),
    );
  });

  test('episodes of a game folder are rebased over this season, and one '
      'that this folder has is kept', () async {
    final b = '${tmp.path}/b';
    await buildGameFolder(b, [source('ep1')]);
    final out = StringBuffer();
    final run = await importOverlays(b, [a], out: out);
    expect(run.kept, ['ep1']);
    expect(run.taken, unorderedEquals(['ep2', 'ep3']), reason: '$out');
    expect(foreignOverlays(b), isEmpty);
    for (final e in ['ep1', 'ep2', 'ep3']) {
      expect(await checkGameEpisode(b, source(e)), isEmpty, reason: e);
    }
  });

  test('a single overlay comes in from its record where this folder holds '
      'what it read, and is left out where it does not', () async {
    final alone = '${tmp.path}/usb/ep2';
    for (final f in Directory('$a/ep2').listSync(recursive: true)) {
      if (f is! File) continue;
      final rel = f.path.substring('$a/ep2'.length + 1);
      File('$alone/$rel').parent.createSync(recursive: true);
      f.copySync('$alone/$rel');
    }
    final b = '${tmp.path}/b';
    await buildGameFolder(b, [source('ep1')]);
    var run = await importOverlays(b, [alone], out: StringBuffer());
    expect(run.left, ['ep2']);
    expect(Directory('$b/ep2').existsSync(), isFalse);
    final c = '${tmp.path}/c';
    await buildGameFolder(c, [source('ep1'), source('ep3')]);
    run = await importOverlays(c, [alone], out: StringBuffer());
    expect(run.taken, ['ep2']);
    expect(await checkGameEpisode(c, source('ep2')), isEmpty);
  });

  test('each overlay has its step lines and ends taken in, kept or left '
      'out', () async {
    final b = '${tmp.path}/b';
    await buildGameFolder(b, [source('ep1')]);
    final lines = <String>[];
    final out = _Lines(lines);
    await importOverlays(
      b,
      [a],
      out: out,
      progress: (w) => lines.add('progress: $w'),
      taken: (n) async => lines.add('hook $n'),
    );
    expect(lines.where((l) => !l.contains('rebased over')), [
      'progress: import 1/3 ep1',
      'ep1: this game folder has it; kept (--replace takes it)',
      'progress: import 2/3 ep2',
      'progress: ep2 rebuilding',
      'hook ep2',
      'ep2: taken in',
      'progress: import 3/3 ep3',
      'progress: ep3 rebuilding',
      'hook ep3',
      'ep3: taken in',
    ]);
    final c = '${tmp.path}/c';
    lines.clear();
    await importOverlays(
      c,
      ['$a/ep1'],
      out: out,
      progress: (w) => lines.add('progress: $w'),
    );
    expect(lines, [
      'progress: import 1/1 ep1',
      'progress: s1 copying',
      's1: copied whole',
      'progress: ep1 copying',
      'ep1: copied whole over s1',
      'ep1: taken in',
    ]);
  });
}

/// A sink of whole lines into a list.
final class _Lines implements StringSink {
  _Lines(this.lines);
  final List<String> lines;

  @override
  void writeln([Object? o = '']) => lines.add('$o');

  @override
  void write(Object? o) => lines.add('$o');

  @override
  void writeAll(Iterable<Object?> objects, [String separator = '']) =>
      lines.add(objects.join(separator));

  @override
  void writeCharCode(int charCode) => lines.add(String.fromCharCode(charCode));
}
