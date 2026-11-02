import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

import 'support/session_fixture.dart';

/// The overlay model: the shown UI scenes' visible text agents, placed
/// through their scene's camera.
void main() {
  test('prompt labels (REPORT-sp4f-montage Q4): keyboard meshes name their '
      'key, arrows their direction; facebutton meshes and bare parts none', () {
    expect(
      promptLabel(
        'ui_struggle_buttonMash',
        'ui_action_promptKeyboardQ.d3dmesh',
      ),
      'Q',
    );
    expect(
      promptLabel(
        'ui_struggle_buttonFinishX',
        'ui_action_promptKeyboardE.d3dmesh',
      ),
      'E',
    );
    expect(
      promptLabel('ui_action_promptUp', 'ui_action_promptKeyboardUp.d3dmesh'),
      '↑',
    );
    expect(promptLabel('ui_action_arrowLeft', null), '←');
    expect(promptLabel('ui_actionInWorld_down_arrow', null), '↓');
    expect(
      promptLabel(
        'ui_actionInWorld_x_icon',
        'ui_action_promptKeyboardq.d3dmesh',
      ),
      'Q',
    );
    expect(
      promptLabel(
        'ui_struggle_buttonMash',
        'ui_action_promptFacebuttonDown.d3dmesh',
      ),
      isNull,
    );
    expect(
      promptLabel('ui_struggle_pointer', 'ui_struggle_pointer.d3dmesh'),
      isNull,
    );
  });

  late SessionFixture f;
  setUp(() => f = SessionFixture());
  tearDown(() => f.close());

  List<OverlayText> texts() => f.session.overlay().texts;

  void ui() {
    f.run('''
      function ui_test() end SceneAdd("ui_test")
    ''');
    f.tick();
    f.run('''
      CameraPush("ui_cam"); PropertyCreate(AgentGetRuntimeProperties("ui_cam"), "Field of View", "float", 60)
      PropertyCreate(AgentGetProperties("ui_label"), "Text String", "String", "Hi")
      AgentSetPos("ui_label", Vector(0, 0, 5))
    ''');
  }

  test('a visible text agent in a shown UI scene, with its box around it', () {
    ui();
    final t = texts().single;
    expect(t.agent, 'ui_label');
    expect(t.text, 'Hi');
    expect([t.sx, t.sy], [closeTo(.5, 1e-6), closeTo(.5, 1e-6)]);
    final b = t.box!;
    expect(b.left < .5 && .5 < b.right && b.top < .5 && .5 < b.bottom, isTrue);
  });

  test(
    '"Text Alignment Horizontal": 1 Left, 2 Centered (default), 3 Right',
    () {
      ui();
      expect(texts().single.align, 2);
      f.session.runtime.agentRuntimeSet('ui_label').setLocal(
        symbolOfLua('Text Alignment Horizontal'),
        'EnumHTextAlignmentType',
        {r'\$type': 'EnumHTextAlignmentType', 'mVal': 1},
      );
      expect(texts().single.align, 1);
      f.session.runtime
          .agentRuntimeSet('ui_label')
          .setLocal(
            symbolOfLua('Text Alignment Horizontal'),
            'EnumHTextAlignmentType',
            'Right Justified',
          );
      expect(texts().single.align, 3);
    },
  );

  test('hidden agents, hidden scenes and empty texts are left out', () {
    ui();
    f.run('AgentHide("ui_label", true)');
    expect(texts(), isEmpty);
    f.run('AgentHide("ui_label", false); SceneHide("ui_test", true)');
    expect(texts(), isEmpty);
    f.run(
      'SceneHide("ui_test", false); AgentSetProperty("ui_label", "Text String", "")',
    );
    expect(texts(), isEmpty);
  });

  test('the rollover agent is the selected one', () {
    ui();
    f.session.controls.rollover = f.session.scenes.findAgent('ui_label');
    expect(texts().single.selected, isTrue);
  });

  test('texts are decoded from the Lua string bytes (UTF-8)', () {
    ui();
    f.run(
      r'AgentSetProperty("ui_label", "Text String", "wouldn\226\128\153t")',
    );
    expect(texts().single.text, 'wouldn’t');
  });

  test('a shown mesh agent without text is a mark, with its box', () {
    ui();
    expect(f.session.overlay().marks, isEmpty);
    f.run('AgentSetProperty("ui_label", "Text String", "")');
    final m = f.session.overlay().marks.single;
    expect(m.agent, 'ui_label');
    expect(m.scene, 'ui_test.scene');
    expect([m.sx, m.sy], [closeTo(.5, 1e-6), closeTo(.5, 1e-6)]);
    expect(m.box!.left, lessThan(.5));
    f.run('AgentHide("ui_label", true)');
    expect(f.session.overlay().marks, isEmpty);
  });
}
