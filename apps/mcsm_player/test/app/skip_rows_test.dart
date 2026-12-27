import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_game/mcsm_game.dart' show DebugMenuEntry;
import 'package:mcsm_player/src/app/realtime/skip_rows.dart';
import 'package:mcsm_ui/mcsm_ui.dart';

const _points = [
  DebugMenuEntry(1, 1, 'Act 1', null, null),
  DebugMenuEntry(1, 2, 'Beacon Town', 'BeaconTown.lua', null),
  DebugMenuEntry(
    1,
    3,
    'Beacon Town - Freewalk',
    'BeaconTown.lua',
    "LogicSet('1 - Jump To Beacontown Freewalk', true)",
  ),
];

const _chores = [
  'adv_beaconTown_cs_intro',
  'adv_beaconTown_cs_outro',
  'env_beaconTown_birds',
  'adv_beaconTown_beaconPerson9_idle',
];

/// The Skip tab on its own, with the developer page's open state.
class _Skip extends StatefulWidget {
  const _Skip(this.points);

  final List<DebugMenuEntry>? points;

  @override
  State<_Skip> createState() => _SkipState();
}

class _SkipState extends State<_Skip> {
  bool open = false;
  final ran = <String>[];

  @override
  Widget build(BuildContext context) => UiView(
    child: UiSettingsScreen(
      UiSettingsPage(
        path: const ['Paused', 'Developer'],
        tab: 0,
        onTab: (_) {},
        onBack: () {},
        tabs: [
          UiSettingsTab(
            'skip',
            'Skip',
            skipRows(
              points: widget.points,
              chores: _chores,
              animationsOpen: open,
              onAnimations: () => setState(() => open = !open),
              onPoint: (d) => ran.add('point ${d.text}'),
              route: UiSettingChoice(
                'skipRoute',
                'Route',
                values: const ['Golden'],
                index: 0,
                onChanged: (_) {},
              ),
              onSkip: (c) => ran.add('skip $c'),
              onRestartAt: (c) => ran.add('restart $c'),
            ),
          ),
        ],
      ),
    ),
  );
}

Finder _text(String t) =>
    find.byWidgetPredicate((w) => w is UiText && w.text == t);

Future<void> _pump(WidgetTester tester, List<DebugMenuEntry>? points) async {
  tester.view.physicalSize = const Size(1280, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    WidgetsApp(
      color: const Color(0xFF000000),
      builder: (_, _) => UiActiveInputScope(
        child: UiTheme(kit: UiKit.empty(), child: _Skip(points)),
      ),
    ),
  );
  await tester.pump(const Duration(milliseconds: 50));
}

double _top(WidgetTester tester, String t) =>
    tester.getTopLeft(_text(t).first).dy;

void main() {
  testWidgets('the game points come first and the animations show behind '
      'their row', (tester) async {
    await _pump(tester, _points);
    final order = [
      'Game Points',
      'Act 1',
      'Beacon Town',
      'Beacon Town - Freewalk',
      'Animations',
      'By Scene',
    ];
    for (var i = 1; i < order.length; i++) {
      expect(
        _top(tester, order[i]),
        greaterThan(_top(tester, order[i - 1])),
        reason: '${order[i]} below ${order[i - 1]}',
      );
    }
    expect(_text('cs_intro'), findsNothing);
    expect(_text('Route'), findsNothing);

    await tester.tap(_text('Beacon Town - Freewalk').first);
    await tester.pump(const Duration(milliseconds: 50));
    final h = tester.state<_SkipState>(find.byType(_Skip));
    expect(h.ran, ['point Beacon Town - Freewalk']);

    await tester.tap(_text('Show').first);
    await tester.pump(const Duration(milliseconds: 50));
    expect(h.open, isTrue);
    expect(_text('Hide'), findsWidgets);
    expect(_top(tester, 'Route'), greaterThan(_top(tester, 'By Scene')));
    expect(_top(tester, 'cs_intro'), greaterThan(_top(tester, 'Route')));
    expect(_text('env_beaconTown_birds'), findsOneWidget);
    // A chore that is neither a cutscene nor an environment stays out.
    expect(_text('adv_beaconTown_beaconPerson9_idle'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an episode without game points shows the animations at once', (
    tester,
  ) async {
    await _pump(tester, const []);
    expect(_text('Game Points'), findsNothing);
    expect(_text('By Scene'), findsNothing);
    expect(_top(tester, 'cs_intro'), greaterThan(_top(tester, 'Route')));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the game points show a loading row while they are read', (
    tester,
  ) async {
    await _pump(tester, null);
    expect(_text('Loading the game points…'), findsOneWidget);
    expect(_text('cs_intro'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('a game point starts as the launcher starts a debug menu button', () {
    expect(gamePointStart(_points[2], slice: '/game/ep201_male'), {
      'kind': 'debug',
      'script': 'BeaconTown.lua',
      'command': "LogicSet('1 - Jump To Beacontown Freewalk', true)",
    });
    expect(gamePointStart(_points[1], slice: '/game/ep201_male'), {
      'kind': 'debug',
      'script': 'BeaconTown.lua',
    });
    expect(
      gamePointStart(_points[1], slice: '/game/ep201_male', testRun: true),
      {'kind': 'debug', 'script': 'BeaconTown.lua', 'slot': 'saveslot0.bundle'},
    );
  });
}
