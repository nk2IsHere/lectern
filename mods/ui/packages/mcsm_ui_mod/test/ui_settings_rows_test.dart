import 'package:mcsm_ui_mod/mcsm_ui_mod.dart';
import 'package:test/test.dart';

void main() {
  test('a row gives its page, its option and the game\'s row it follows', () {
    final rows = UiSettingsRows.parse('''
- page: ui_menuControls
  option: mouseSensitivity
- page: ui_menuSettingsAudioDisplay
  option: mouseSensitivity
  after: master
''');
    expect(
      [for (final r in rows) (r.page, r.option, r.after)],
      [
        ('ui_menuControls', 'mouseSensitivity', null),
        ('ui_menuSettingsAudioDisplay', 'mouseSensitivity', 'master'),
      ],
    );
    expect(UiSettingsRows.parse('# no rows\n'), isEmpty);
  });

  test('a record that is not a row is refused with its file and number', () {
    Matcher refused(String message) => throwsA(
      isA<FormatException>().having((e) => e.message, 'message', message),
    );
    expect(
      () => UiSettingsRows.parse('page: x', from: 'f.yml'),
      refused('f.yml: the file is not a list of rows.'),
    );
    expect(
      () => UiSettingsRows.parse('- x', from: 'f.yml'),
      refused('f.yml, record 1: the record is not a map.'),
    );
    expect(
      () => UiSettingsRows.parse('- {page: p, option: o, kind: slider}'),
      refused(
        'settings_rows.yml, record 1: the field kind is not a field of a row.',
      ),
    );
    expect(
      () => UiSettingsRows.parse('- {page: p}\n'),
      refused('settings_rows.yml, record 1: option needs a name.'),
    );
    expect(
      () => UiSettingsRows.parse('- {page: p, option: [a, b]}'),
      refused('settings_rows.yml, record 1: option needs a name.'),
    );
  });
}
