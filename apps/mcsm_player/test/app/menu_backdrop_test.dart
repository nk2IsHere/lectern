import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/brightness.dart';
import 'package:mcsm_player/src/app/launch/args.dart' show InputDevice;
import 'package:mcsm_player/src/app/menu/game_menu.dart';
import 'package:mcsm_player/src/app/platform/bindings.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

const _live = Key('live');

Widget _menu({required bool shown}) => MaterialApp(
  home: UiTheme(
    kit: UiKit.empty(),
    child: GameMenu(
      catalog: const {},
      stores: const {},
      seasons: const {},
      options: PlayerOptions(
        inputDevice: InputDevice.auto,
        pads: const [],
        renderPrefs: const {brightnessKey: '100'},
        onInputDevice: (_) {},
        onRenderPref: (_, _) {},
        bindings: InputBindings.defaults(),
        onBindings: (_) {},
      ),
      backdrop: const ColoredBox(key: _live, color: Color(0xFF00FF00)),
      backdropShown: shown,
      onStart: (_) {},
      onExit: () {},
    ),
  ),
);

double _stillOpacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(
      find.ancestor(
        of: find.byWidgetPredicate((w) => w is UiImage),
        matching: find.byType(AnimatedOpacity),
      ),
    )
    .opacity;

void main() {
  testWidgets('the still key art covers the live backdrop until it draws', (
    tester,
  ) async {
    await tester.pumpWidget(_menu(shown: false));
    await tester.pump(const Duration(milliseconds: 100));
    // The live backdrop is mounted under the still key art.
    expect(find.byKey(_live), findsOneWidget);
    expect(_stillOpacity(tester), 1);
    await tester.pumpWidget(_menu(shown: true));
    await tester.pump(const Duration(seconds: 1));
    expect(_stillOpacity(tester), 0);
    // Settings keeps the live backdrop under its dimming.
    final m = tester.state<GameMenuState>(find.byType(GameMenu));
    m.open('settings');
    await tester.pump(const Duration(milliseconds: 300));
    expect(
      tester
          .widget<Visibility>(
            find.ancestor(
              of: find.byKey(_live),
              matching: find.byType(Visibility),
            ),
          )
          .visible,
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
}
