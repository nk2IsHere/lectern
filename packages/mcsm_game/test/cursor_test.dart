import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

Map<String, Object?> _prop(
  List<String> parents,
  List<Map<String, Object?>> props,
) => {
  'root': {
    r'$type': 'PropertySet',
    'version': 2,
    'flags': 0,
    'parents': [
      for (final p in parents) {r'$handle': '1', 'file': p},
    ],
    'props': props,
  },
};

// The keys' CRC64s as the shipped props carry them.
const _syms = {
  'Cursor Offset X': '32af6d03d2fd0a18',
  'Cursor Offset Y': '705f8ce87b173c8b',
  'Cursor Size': '87f300c689f9a363',
  'Cursor Color': '442f606aead225e8',
};

Map<String, Object?> _float(String name, double v) => {
  'type': 'float',
  'key': {r'$sym': _syms[name], 'name': name},
  'value': v,
};

Map<String, Object?> _texture(String? file) => {
  'type': 'Handle<T3Texture>',
  'key': {r'$sym': '51c25e409538692a'},
  'value': {r'$handle': '2', 'file': ?file},
};

/// The PC cursor (REPORT-ui-traces (d)): an engine overlay drawn from the
/// cursor prop `CursorSet` names — its "Cursor Texture" (51c25e409538692a),
/// Size, Offset X/Y and Color, inherited from cursor.prop/module_cursor.prop.
void main() {
  late SessionFixture f;
  setUp(() {
    f = SessionFixture(
      prepare: (fx) => fx
        ..json(
          'json/prop/module_cursor.prop.json',
          _prop(const [], [
            _float('Cursor Offset X', 0),
            _float('Cursor Offset Y', 0),
            _float('Cursor Size', 32),
            {
              'type': 'Color',
              'key': {r'$sym': _syms['Cursor Color'], 'name': 'Cursor Color'},
              'value': [1.0, 0.5, 1.0, 1.0],
            },
            _texture(null),
          ]),
        )
        ..json(
          'json/prop/cursor.prop.json',
          _prop(
            const ['module_cursor.prop'],
            [_float('Cursor Offset X', -16), _float('Cursor Offset Y', 16)],
          ),
        )
        ..json(
          'json/prop/cursor_default.prop.json',
          _prop(const ['cursor.prop'], [_texture('ui_cursor_default.d3dtx')]),
        )
        ..json(
          'json/prop/Cursor_Highlight.prop.json',
          _prop(const ['cursor.prop'], [_texture('ui_cursor_highlight.d3dtx')]),
        ),
    );
  });

  test('no cursor look before CursorSet', () {
    expect(f.session.cursorLook, isNull);
  });

  test('CursorSet picks the named prop (case-insensitive, .prop implied)', () {
    f.run('CursorSet("cursor_highlight")');
    final look = f.session.cursorLook!;
    expect(look.texture, 'ui_cursor_highlight');
    expect(look.size, 32);
    expect(look.offsetX, -16);
    expect(look.offsetY, 16);
    expect(look.color, [1.0, 0.5, 1.0, 1.0]);
    f.run('CursorSet("cursor_default")');
    expect(f.session.cursorLook!.texture, 'ui_cursor_default');
  });
}
