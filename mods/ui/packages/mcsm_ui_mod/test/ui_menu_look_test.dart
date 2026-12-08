import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart' show mcsmRepo;
import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('menu_look'));
  tearDown(() => tmp.deleteSync(recursive: true));

  void write(String dir, String season, String text) {
    Directory('${tmp.path}/$dir/$season').createSync(recursive: true);
    File('${tmp.path}/$dir/$season/menu.yml').writeAsStringSync(text);
  }

  test('a later folder sets only the fields it gives', () {
    write('ui', 's9', 'colour: "#000000"\nfont: a\nfont_small: b\nkit: true\n');
    write('mod', 's9', 'colour: "#ffffff"\ncards: display\n');
    final l = UiMenuLook.read(['${tmp.path}/ui', '${tmp.path}/mod'], 's9');
    expect(l.colour, '#ffffff');
    expect(l.cards, UiMenuCards.display);
    expect(l.kit, isTrue);
    expect(l.fonts, ['a', 'b']);
    expect(l.fontFor('MenuBodySmall'), 'b');
    expect(l.fontFor('MenuDisplayLarge'), 'a');
  });

  test('a season without the file has the plain look', () {
    final l = UiMenuLook.read(['${tmp.path}/ui'], 's9');
    expect(l.cards, UiMenuCards.made);
    expect(l.fontFor('x'), isNull);
    expect(l.music, isNull);
  });

  test('an unknown field and a value of the wrong form are refused', () {
    write('ui', 's9', 'color: "#000000"\n');
    expect(
      () => UiMenuLook.read(['${tmp.path}/ui'], 's9'),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          endsWith('menu.yml: color is not a field of a look.'),
        ),
      ),
    );
    write('ui', 's9', 'kit: yes please\n');
    expect(
      () => UiMenuLook.read(['${tmp.path}/ui'], 's9'),
      throwsFormatException,
    );
    write('ui', 's9', 'cards: drawn\n');
    expect(
      () => UiMenuLook.read(['${tmp.path}/ui'], 's9'),
      throwsFormatException,
    );
  });

  test("the UI mod's looks read, with one kit season", () {
    final ui = '${mcsmRepo()}/mods/ui';
    final looks = [
      for (final s in ['s1', 's2']) UiMenuLook.read([ui], s),
    ];
    expect(looks.where((l) => l.kit), hasLength(1));
    for (final l in looks) {
      expect(l.still, isNotEmpty);
      expect(l.music, startsWith('event:/'));
    }
  });
}
