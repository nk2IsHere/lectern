import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_ui/mcsm_ui.dart';
import 'package:mcsm_ui_mod_screens/mcsm_ui_mod_screens.dart';
import 'package:mcsm_ui_mod_screens/src/notification_screen.dart';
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

Widget _layer(
  UiReplica ui,
  UiKit kit,
  List<UiEvent> posted, {
  double Function() clock = noGameClock,
}) => UiLayer(
  ui: ui,
  kit: ValueNotifier(kit),
  screenOf: (s) => Offset.zero & s,
  post: posted.add,
  clock: clock,
);

/// S1's tutorial notification of Ep101 at 133.5 s [LOCAL ep101-A route],
/// its show chore [time] seconds in.
UiModel _tutorialOfScene(double time) {
  const s = 'ui_notification';
  return UiModel()
    ..open(s)
    ..set(s, 'ui_notification_background', 'shown', true)
    ..set(s, 'ui_notification_tutorialIcon', 'shown', true)
    ..set(s, 'ui_notification_tutorialText', 'shown', true)
    ..set(
      s,
      'ui_notification_tutorialText',
      'text',
      'You have a limited time to choose!',
    )
    ..set(s, 'tutorialShow', 'playing', true)
    ..set(s, 'tutorialShow', 'time', time)
    ..set(s, 'tutorialShow', 'length', 0.5);
}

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

  testWidgets("S1's notification moves at its show chore's time, then on "
      "the game's clock past that chore's end", (tester) async {
    var now = 20.0;
    final model = _tutorialOfScene(0.1);
    final ui = UiReplica()..apply(model.takeDelta()!);
    await shoot(
      tester,
      UiKit.empty(),
      'empty',
      _layer(ui, UiKit.empty(), [], clock: () => now),
    );
    final text = find.text('You have a limited time to choose!');
    Future<double> topAt(double clock, {double? time, bool? playing}) async {
      now = clock;
      if (time != null) {
        model.set('ui_notification', 'tutorialShow', 'time', time);
      }
      if (playing != null) {
        model.set('ui_notification', 'tutorialShow', 'playing', playing);
      }
      if (model.changed) ui.apply(model.takeDelta()!);
      await tester.pump(const Duration(milliseconds: 16));
      return tester.getTopLeft(text).dy;
    }

    // The chore's time leads while it plays, a frame behind the clock as
    // the game's chores are. Past its end the clock moves the bar on.
    final early = await topAt(20.0);
    final follow = await topAt(20.1, time: 0.15);
    final mid = await topAt(20.3, playing: false);
    final rest = await topAt(21.0);
    double middle(double t) => notificationMiddle(notificationShow(t).y);
    double share(double t) =>
        (middle(t) - middle(0.1)) / (middle(0.81) - middle(0.1));
    expect(rest, greaterThan(mid));
    expect(mid, greaterThan(follow));
    expect(follow, greaterThan(early));
    expect((follow - early) / (rest - early), closeTo(share(0.15), 1e-3));
    expect((mid - early) / (rest - early), closeTo(share(0.35), 1e-3));
    // The display's clock does not move it while the game's stands.
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.getTopLeft(text).dy, rest);
  });

  test("S2's show and hide chores, as the trace of Ep201 at 107.97 s and "
      '115.04 s gives them', () {
    // The ends of each key.
    expect(notificationShow(0).y, 6);
    expect(notificationShow(0.81).y, closeTo(4.4, 1e-9));
    expect(notificationShow(0).alpha, closeTo(0.112, 0.001));
    expect(notificationShow(0.802).alpha, 1);
    expect(notificationShow(0.483).textAlpha, 1);
    expect(notificationShow(0.809).textOffset, closeTo(0.35, 1e-9));
    expect(notificationHide(0.5).y, 6);
    expect(notificationHide(0.25).alpha, 1);
    expect(notificationHide(0.5).alpha, 0);
    // The slide eases in and out: the trace's text agent is 0.017 of the
    // view down at 108.399 s, 0.399 s into the chore, between -0.0558 above
    // the view and 0.0924 at rest.
    final share = (540 - notificationShow(0.399).y * uiUnit) / 1080;
    expect(share, closeTo(0.017, 0.001));
    expect(notificationMiddle(4.4), closeTo(100, 1e-9));
  });
}
