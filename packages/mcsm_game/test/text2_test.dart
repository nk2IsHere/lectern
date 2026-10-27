import 'dart:typed_data';

import 'package:mcsm_chore/testing.dart';
import 'package:mcsm_game/mcsm_game.dart';
import 'package:mcsm_look/mcsm_look.dart' show Text2Params, TextFont;
import 'package:test/test.dart';

import 'api_dialog_test.dart' show testFlow;
import 'support/session_fixture.dart';

/// [v] as Lua prints a float32 (%.14g).
String f32s(double v) {
  final f = (Float32List(1)..[0] = v)[0];
  return f == f.truncateToDouble() ? f.toInt().toString() : f.toString();
}

Map<String, Object?> _key(String k, String t, Object? v) => {
  'key': {r'$sym': hex64(symbolOfLua(k))},
  'type': t,
  'value': v,
};

/// module_text2.prop with t.dlog as the default "Text Dialog 2.0 File" (as
/// ui_notification's text agents carry ui_episode.dlog), and the line of
/// t.dlog's "ev" chain (Start → Text, landb 1).
void _textSlice(SliceFixture fx) {
  fx.json('flows/t.flow.json', testFlow().toJson());
  fx.json('json/prop/module_text2.prop.json', {
    'root': {
      'flags': 0,
      'parents': <Object?>[],
      'props': [
        _key('Text String', 'String', 'plain'),
        _key('Text Dialog 2.0 File', 'Handle<Dlg>', {
          r'$handle': hex64(symbolOfLua('t.dlog')),
          'file': 't.dlog',
        }),
        _key('Text Dialog 2.0 Node Name', 'String', ''),
      ],
    },
  });
  fx.json('json/landb/y_english.landb.json', {
    'root': {
      'mLanguageResources': {
        r'$map': [
          [
            1,
            {
              'mResName': {r'$sym': 'cccc000000000001', 'name': '1.lang'},
              'mID': 1,
              'mhAnimation': {r'$handle': '0000000000000000', 'file': ''},
              'mResolvedLocalData': {'mPrefix': '', 'mText': 'Use WASD'},
              'mFlags': 72,
            },
          ],
        ],
      },
    },
  });
}

/// The Text2 source string (REPORT-text2): a node name evaluates the agent's
/// own dialog to its first visible Text node; the dialog text wins over
/// "Text String", which shows when there is none.
void main() {
  late SessionFixture f;
  setUp(() {
    f = SessionFixture(prepare: _textSlice);
    f.run('AgentCreate("T", "module_text2.prop")');
  });
  tearDown(() => f.close());

  String text() => f.session.textOf(f.session.scenes.findAgent('T')!);

  test('a node name shows the dialog text after the next layout', () {
    expect(text(), 'plain');
    f.run('AgentSetProperty("T", "Text Dialog 2.0 Node Name", "ev")');
    f.tick();
    expect(text(), 'Use WASD');
    // A Text String change keeps the dialog text.
    f.run('AgentSetProperty("T", "Text String", "other")');
    f.tick();
    expect(text(), 'Use WASD');
  });

  test('an unknown node or an empty name falls back to Text String', () {
    f.run('AgentSetProperty("T", "Text Dialog 2.0 Node Name", "nope")');
    f.tick();
    expect(text(), 'plain');
    f.run('''
      AgentSetProperty("T", "Text Dialog 2.0 Node Name", "ev")
      AgentSetProperty("T", "Text Dialog 2.0 Node Name", "")
    ''');
    f.tick();
    expect(text(), 'plain');
  });

  test('TextGetExtents resolves a pending dialog text at once', () {
    f.run('''
      AgentSetProperty("T", "Text Dialog 2.0 Node Name", "ev")
    ''');
    f.session.flush();
    f.run('TextGetExtents("T")');
    expect(text(), 'Use WASD');
  });

  // TextGetExtents (0x732f00 → 0x6d2670) measures the agent's text in its
  // font: Notification.lua widens its background by right.x / 1000.
  test('TextGetExtents: the laid-out box in the agent\'s font', () {
    final g = SessionFixture(
      prepare: (fx) {
        _textSlice(fx);
        fx.json('json/prop/module_font.prop.json', {
          'root': {
            'flags': 0,
            'parents': <Object?>[],
            'props': [
              _key('Text Font', 'Handle<Font>', {
                r'$handle': hex64(symbolOfLua('f.font')),
                'file': 'f.font',
              }),
              _key('Text Scale', 'float', 2.0),
              _key('Text String', 'String', 'ab'),
            ],
          },
        });
        fx.json('fonts/f.json', {
          'height': 74,
          'base': 65,
          'glyphs': [
            for (final cp in [0, ...'ab'.runes])
              [cp, 0, 0, 0, 0.1, 0, 0.1, 4, 18, 29, 48, 37],
          ],
        });
      },
    );
    g.run('''
      AgentCreate("F", "module_font.prop")
      local a, b = TextGetExtents(AgentFind("F")); rec(a.x, b.x)
    ''');
    final font = TextFont.fromJson({
      'height': 74,
      'base': 65,
      'glyphs': [
        for (final cp in [0, ...'ab'.runes])
          [cp, 0, 0, 0, 0.1, 0, 0.1, 4, 18, 29, 48, 37],
      ],
    });
    final p = Text2Params.read(
      (k) => switch (k) {
        'Text Scale' => 2.0,
        _ => null,
      },
    );
    final e = p.extents(p.layout('ab', font));
    expect(e.maxX, greaterThan(0));
    expect(g.out, ['${f32s(e.minX)} ${f32s(e.maxX)}']);
  });

  // TextGetNumLines (0x732af0 → 0x6d4c00): the laid-out lines over every
  // page; with a string, that string's lines (0x6d5680); 0 without a font.
  test('TextGetNumLines: the laid-out lines in the agent\'s font', () {
    final g = SessionFixture(
      prepare: (fx) {
        _textSlice(fx);
        fx.json('json/prop/module_font.prop.json', {
          'root': {
            'flags': 0,
            'parents': <Object?>[],
            'props': [
              _key('Text Font', 'Handle<Font>', {
                r'$handle': hex64(symbolOfLua('f.font')),
                'file': 'f.font',
              }),
              _key('Text String', 'String', 'ab\nab\n\nab'),
            ],
          },
        });
        fx.json('fonts/f.json', {
          'height': 74,
          'base': 65,
          'glyphs': [
            for (final cp in [0, ...'ab'.runes])
              [cp, 0, 0, 0, 0.1, 0, 0.1, 4, 18, 29, 48, 37],
          ],
        });
      },
    );
    g.run('''
      AgentCreate("F", "module_font.prop")
      rec(TextGetNumLines(AgentFind("F")), TextGetNumLines(AgentFind("F"), "ab"))
      rec(TextGetNumLines(AgentFind("T")))
    ''');
    expect(g.out, ['4 1', '0']);
  });
}
