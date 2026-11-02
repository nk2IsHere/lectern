import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

Map<String, Object?> _imap(String name, List<(int, int, String)> m) => {
  'root': {
    r'$type': 'InputMapper',
    'mName': name,
    'mMappedEvents': [
      for (final (code, type, fn) in m)
        {
          r'$type': 'InputMapper::EventMapping',
          'mInputCode': code,
          'mEvent': type,
          'mScriptFunction': fn,
          'mControllerIndexOverride': -1,
        },
    ],
  },
};

/// The exe's input path (REPORT-input Q3): dispatch at frame step 6 with
/// the cursor resample, the gate, the pending merge, rollover and the event
/// loop; HandleEvent starts one thread per matching mapping.
void main() {
  late SessionFixture f;
  setUp(() {
    f = SessionFixture(
      prepare: (fx) => fx
        ..json(
          'json/imap/Test.imap.json',
          _imap('Test.imap', [
            (0x330, 1, 'OnClick'),
            (0x41, 0, 'OnA'),
            (0x41, 0, 'OnA2'),
            (0x320, 0, 'OnRollOn'),
            (0x320, 1, 'OnRollOff'),
          ]),
        )
        ..json(
          'json/imap/other.imap.json',
          _imap('other.imap', [(0x41, 0, 'OnOther')]),
        ),
    );
    f.session.controls.focused = true;
    f.run('''
      function OnClick(e) rec("click", e.code, e.type, e.agentName, e.controller) end
      function OnA(e) rec("A", e.code, e.type, e.agentName == "", e.agent) end
      function OnA2(e) rec("A2") end
      function OnOther(e) rec("other") end
      function OnRollOn(e) rec("on", e.agentName) end
      function OnRollOff(e) rec("off", e.agentName) end
    ''');
  });
  tearDown(() => f.close());

  void activate() {
    f.run('InputMapperActivate("Test"); InputMapperActivate("other.imap")');
    f.tick(); // the pending maps merge at the next dispatch
    f.out.clear();
  }

  test(
    'mappings match code and type, in order, one new thread each; mappers head to tail',
    () {
      activate();
      f.run('function OnA2(e) Yield(); rec("A2 resumed") end');
      f.session.post(InputEvent(0x41, 0));
      f.tick();
      expect(f.out, ['A 65 0 true nil', 'other', 'A2 resumed']);
    },
  );

  test('a handler that deactivates its mapper ends that event\'s walk', () {
    activate();
    f.run('function OnA(e) rec("A") InputMapperDeactivate("Test") end');
    f.session.post(InputEvent(0x41, 0));
    f.tick();
    expect(f.out, ['A']);
  });

  test(
    'the platform remap: a left release is 0x330 then 0x300, with the agent',
    () {
      activate();
      f.session.post(
        InputEvent(
          0x1080,
          1,
          x: .5,
          y: .5,
          agent: f.session.scenes.findAgent('Other'),
        ),
      );
      f.tick();
      expect(f.out, ['click 816 1 Other -1']);
    },
  );

  test(
    'rollover: on for the agent under the cursor, off when it leaves; reset re-arms',
    () {
      f.run('''
      CameraPush("cam1"); PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      AgentSetPos("Other", Vector(0, 0, 5))
    ''');
      activate();
      f.session.controls.hostCursor = (x: .5, y: .5);
      f.tick(2);
      f.session.controls.hostCursor = (x: .02, y: .02);
      f.tick();
      f.session.controls.hostCursor = (x: .5, y: .5);
      f.tick();
      f.run('RolloverResetStatus()');
      f.tick();
      expect(f.out, ['on Other', 'off Other', 'on Other', 'on Other']);
    },
  );

  test('the gate: nothing is queued or dispatched without focus', () {
    activate();
    f.session.post(InputEvent(0x41, 0));
    f.session.controls.focused = false;
    f.tick();
    f.session.post(InputEvent(0x41, 0));
    f.session.controls.focused = true;
    f.tick();
    expect(f.out, isEmpty);
  });

  test('a nil handler is looked up again at the next matching event', () {
    f.run('OnA2 = nil');
    activate();
    f.session.post(InputEvent(0x41, 0));
    f.tick();
    f.run('function OnA2(e) rec("late A2") end');
    f.session.post(InputEvent(0x41, 0));
    f.tick();
    expect(f.out.where((l) => l.contains('A2')), ['late A2']);
  });

  test('the cursor: resampled at dispatch, set at once, picked under', () {
    f.run('''
      CameraPush("cam1"); PropertyCreate(AgentGetRuntimeProperties("cam1"), "Field of View", "float", 60)
      AgentSetPos("Other", Vector(0, 0, 5))
    ''');
    f.session.controls.hostCursor = (x: .5, y: .5);
    f.tick();
    f.run('''
      local p = CursorGetPos(); rec(p.x, p.y, AgentGetName(CursorGetAgent()))
      CursorSetAtScreenCenter(); CursorSetPos(Vector(.25, .75, 0)); p = CursorGetPos(); rec(p.x, p.y)
    ''');
    expect(f.out, ['0.5 0.5 Other', '0.25 0.75']);
  });

  test('CursorHide only hides the drawn cursor (+0xd; REPORT-input)', () {
    expect(f.session.controls.cursorHidden, isFalse);
    f.run('CursorHide(true)');
    expect(f.session.controls.cursorHidden, isTrue);
    f.run('CursorHide(false)');
    expect(f.session.controls.cursorHidden, isFalse);
  });

  test('queued events wait out dt <= 0 frames', () {
    activate();
    f.session.post(InputEvent(0x41, 0));
    f.session.tick(0);
    expect(f.out, isEmpty);
    f.session.tick(1 / 30);
    expect(f.out.first, startsWith('A'));
  });

  test(
    'InputMapperQueueEvent: controller 4, the cursor position; codes outside 1..0x402 dropped',
    () {
      activate();
      f.session.controls.hostCursor = (x: .25, y: .5);
      f.tick();
      f.run(
        'function OnA(e) rec("q", e.controller, e.x, e.y) end OnA2 = nil OnOther = nil',
      );
      f.run('InputMapperQueueEvent(0x41, 0); InputMapperQueueEvent(0x500, 0)');
      f.tick();
      expect(f.out, ['q 4 0.25 0.5']);
    },
  );

  // The exe's warp moves the OS pointer, so the next resample reads the
  // warped position (REPORT-input Q4): a still host cursor keeps it.
  test(
    'a Lua cursor warp survives the next dispatch while the host cursor is still',
    () {
      f.session.controls.hostCursor = (x: .7, y: .5);
      f.tick();
      f.run('CursorSetAtScreenCenter()');
      f.tick();
      f.run('local p = CursorGetPos(); rec(p.x, p.y)');
      expect(f.out, ['0.5 0.5']);
    },
  );

  test(
    'a malformed input map loads as empty, logged, and the frame goes on',
    () {
      final fx = f.session.slice.root;
      File(
        '$fx/json/imap/Broken.imap.json',
      ).writeAsStringSync('{"root": {"mMappedEvents": [{"mInputCode": "x"}]}}');
      f.run('InputMapperActivate("Broken")');
      f.session.post(InputEvent(0x41, 0));
      f.tick(2);
      expect(f.log.where((l) => l.contains('Broken.imap')), hasLength(1));
    },
  );
}
