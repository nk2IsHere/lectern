import 'package:test/test.dart';

import 'support/session_fixture.dart';

void main() {
  late SessionFixture f;
  setUp(() => f = SessionFixture());
  tearDown(() => f.close());

  // Scene_Activate ends with agent setup 0x4ee940: setup callbacks, the
  // Location Info attach, then a full property flush (REPORT-engine Q5,
  // REPORT-api-rest A).
  // The flushes between the processor and the walk are each activation's
  // (0x4ee940 ends in 0x42d460); SaveLoadManager and the ScriptManager
  // reach none. So a WaitForCallbacks in an open's code is released in the
  // same frame only by a later activation in that pass (an add); otherwise
  // FLUSH #3 releases it in the next frame's walk.
  test(
    'WaitForCallbacks in scene code: an add’s activation flush releases it this frame',
    () {
      f.run('''
      function Go() local f0 = GetFrameNumber(); WaitForCallbacks(); rec("released +" .. (GetFrameNumber() - f0)) end
      function a() end
      SceneOpen("b", "Go"); SceneAdd("a")
    ''');
      f.tick(2);
      expect(f.out, ['released +0']);
    },
  );

  test('WaitForCallbacks in an open’s code with no add: the next frame', () {
    f.run(
      'function Go() local f0 = GetFrameNumber(); WaitForCallbacks(); rec("released +" .. (GetFrameNumber() - f0)) end SceneOpen("b", "Go")',
    );
    f.tick(2);
    expect(f.out, ['released +1']);
  });

  test('key callbacks queued by setup callbacks run before the scene code', () {
    f.run('''
      PropertyAddKeyCallback("module_x", "Speed", function() rec("key") end)
      EngineAddOnAgentSetupCallback(function(a)
        if AgentGetName(a) == "Widget" then PropertySet("module_x", "Speed", 7) end
      end)
      function Go() rec("code") end SceneOpen("b", "Go")
    ''');
    f.tick();
    expect(f.out, ['key', 'code']);
  });
}
