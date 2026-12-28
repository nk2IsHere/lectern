import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

import 'support/harness.dart';

/// The Lua of Original Game Fixes for a choice made while somebody speaks,
/// over a stand-in for the loop in which the game's script waits.
void main() {
  late Harness h;

  setUp(() {
    h = Harness();
    String file(String name) =>
        File('${mcsmRepo()}/mods/fixes/$name').readAsStringSync();
    for (final name in ['guard', 'answer', 'lines', 'choose']) {
      h.vm.globals.set('source_$name', file('$name.lua'));
    }
    h.run('''
      local required = {}
      Mod = {
        Require = function(name)
          name = name:gsub("%.lua", "")
          if required[name] == nil then
            required[name] = assert(load(_G["source_" .. name], "=" .. name))(nil, Mod) or false
          end
          return required[name]
        end,
        QuietLine = function(id) rec("quiet", id) end,
      }
      local subtitle, dialog, waiting = -1, { [1] = 7, [2] = 7, [3] = 7, [9] = 8 }, {}
      function SubtitleGetDlgInstanceID(id) return dialog[id] end
      function Subtitle_GetCurrentID() return subtitle end
      function Subtitle_OnCreate(id) subtitle = id rec("line", id) end
      function Subtitle_OnDestroy(id) if subtitle == id then subtitle = -1 end end
      -- The game's ActivateChoice waits here. The choices are gone after the first press.
      local shown = true
      function Dialog_ActivateChoice(index)
        if not shown then return end
        shown = false
        local blocking, left = Subtitle_GetCurrentID(), index == 4 and 45 or 0
        while subtitle == blocking or left > 0 do
          left = left - 1
          coroutine.yield()
        end
        rec("answer")
      end
      function Dialog_ActivateDefaultChoice() Dialog_ActivateChoice(4) end
      function Dialog_ActivateCrowdPlayChoice() Dialog_ActivateChoice(1) end
      -- A press of the player is a thread of its own.
      function press(index)
        local thread = coroutine.create(Dialog_ActivateChoice)
        waiting[#waiting + 1] = thread
        assert(coroutine.resume(thread, index))
      end
      function frame()
        for _, thread in ipairs(waiting) do
          if coroutine.status(thread) == "suspended" then assert(coroutine.resume(thread)) end
        end
        if ask then Subtitle_GetCurrentID() end
      end
      function frames(n) for _ = 1, n do frame() end end
    ''');
  });

  void fix() => h.run('Mod.Require("lines") Mod.Require("choose")');

  List<String> run(String lua) {
    h.out.clear();
    h.run(lua);
    expect(h.log, isEmpty);
    return [...h.out];
  }

  const early = '''
    Subtitle_OnCreate(1)
    frames(10)
    press(2)
    frames(10)
    Subtitle_OnCreate(2)
    frames(10)
    Subtitle_OnDestroy(1)
    frames(2)
  ''';

  test('the next line cuts the running one off without the mod', () {
    // The answer comes while line 1 still runs.
    expect(run(early), ['line 1', 'line 2', 'answer']);
  });

  test('the running line ends, the next one stays silent', () {
    fix();
    expect(run(early), ['line 1', 'quiet 2', 'answer']);
    // The answer itself is heard.
    expect(run('Subtitle_OnCreate(3) frames(3)'), ['line 3']);
  });

  test('others talk on after the silent answer', () {
    fix();
    expect(run(early.replaceAll('press(2)', 'press(4)')), ['line 1', 'line 2']);
    expect(run('frames(30)'), ['answer']);
  });

  test('a line of another dialog is heard', () {
    fix();
    expect(run(early.replaceAll('OnCreate(2)', 'OnCreate(9)')).take(2), [
      'line 1',
      'line 9',
    ]);
  });

  test('a second press changes nothing', () {
    fix();
    expect(run(early.replaceAll('press(2)', 'press(2) press(4)')), [
      'line 1',
      'quiet 2',
      'answer',
    ]);
  });

  // The dialog log and other mods ask for the subtitle in each frame.
  test('a script may ask for the subtitle at any time', () {
    fix();
    const overlap = 'Subtitle_OnCreate(1) frames(5) Subtitle_OnCreate(2) ';
    expect(run('ask = true $overlap frames(5)'), ['line 1', 'line 2']);
    expect(run('Subtitle_OnDestroy(2) $early'), [
      'line 1',
      'quiet 2',
      'answer',
    ]);
  });

  test('lines without a choice are heard', () {
    fix();
    expect(
      run('Subtitle_OnCreate(1) frames(5) Subtitle_OnCreate(2) frames(5)'),
      ['line 1', 'line 2'],
    );
  });
}
