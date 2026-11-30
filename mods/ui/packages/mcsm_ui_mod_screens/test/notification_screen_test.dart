import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';
import 'package:prismarine_ui/prismarine_ui.dart';

import 'shots.dart';

UiReplica _notification(UiModel model) {
  model
    ..open('notification')
    ..set('notification', 'text', 'text', 'Silence is a valid option.')
    ..set('notification', 'text', 'node', 'tut_Silence')
    ..set('notification', 'tutorial', 'node', 'tut_Silence')
    ..set('notification', 'text', 'visible', true)
    ..set('notification', 'text', 'alpha', 1.0)
    ..set('notification', 'text', 'textOffsetX', 0.4);
  return UiReplica()..apply(model.takeDelta()!);
}

Widget _layer(UiReplica ui, UiKit kit, List<UiEvent> posted) => UiLayer(
  ui: ui,
  kit: ValueNotifier(kit),
  screenOf: (s) => Offset.zero & s,
  post: posted.add,
);

void main() {
  registerUiModScreens();
  testWidgets('a bound notification shows its text at the top left and '
      'hides with its agent', (tester) async {
    final model = UiModel();
    final ui = _notification(model);
    final posted = <UiEvent>[];
    await shoot(
      tester,
      UiKit.empty(),
      'empty',
      _layer(ui, UiKit.empty(), posted),
    );
    final text = find.text('Silence is a valid option.');
    expect(text, findsOneWidget);
    final at = tester.getTopLeft(text);
    expect(at.dx, lessThan(1280 * 0.2));
    expect(at.dy, lessThan(720 * 0.15));

    model.set('notification', 'text', 'visible', false);
    ui.apply(model.takeDelta()!);
    await tester.pump();
    await tester.pump();
    expect(find.text('Silence is a valid option.'), findsNothing);
    expect(posted, isEmpty);
  });

  testWidgets('the notification in the S2 theme, for a look beside the '
      'shipped frame (MCSM_UI_SHOTS)', (tester) async {
    final root = seasonTwo();
    if (root == null) return markTestSkipped('no S2 season in the data folder');
    final kit = (await tester.runAsync(
      () async =>
          UiKit(await UiAssets.load(root, textures: notificationTextures)),
    ))!;
    await shoot(
      tester,
      kit,
      'notification',
      _layer(_notification(UiModel()), kit, []),
    );
  });
}
