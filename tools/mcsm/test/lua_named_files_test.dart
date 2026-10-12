import 'package:mcsm_tool/src/slice_job.dart';
import 'package:test/test.dart';

void main() {
  test('Lua-named props, chores and dialogs, bare or with their extension', () {
    final files = {
      'project_audio.prop',
      'ui_dialog_timer.chore',
      'ui_text.dlog',
      'x.prop',
    };
    expect(
      luaNamedFiles([
        'project_audio',
        'ui_dialog_timer',
        'ui_text.dlog',
        'x.lua',
        'nothing',
        'a.b',
      ], files.contains),
      {'project_audio.prop', 'ui_dialog_timer.chore', 'ui_text.dlog'},
    );
  });

  test(
    'Lua-named animations and input maps, bare or with their extension (4d2)',
    () {
      final files = {'ui_action_arrowCurved.anm', 'Dialog.imap', 'Button.imap'};
      expect(
        luaNamedFiles([
          'ui_action_arrowCurved.anm',
          'Dialog',
          'Button.imap',
          'x.anm',
        ], files.contains),
        {'ui_action_arrowCurved.anm', 'Dialog.imap', 'Button.imap'},
      );
    },
  );
}
