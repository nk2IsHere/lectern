import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/menu/conversion_status.dart';
import 'package:mcsm_player/src/app/setup/ready_popup.dart';
import 'package:mcsm_player/src/app/setup/setup_controller.dart';
import 'package:mcsm_player/src/app/setup/setup_data.dart';

import 'setup/setup_fixtures.dart';

/// The texts of the main page's panel of a conversion and of the popup of
/// a first episode that became playable, over real lines of the tool.
void main() {
  test('the panel lists the first episodes ready, then the overlays in '
      'work up to four lines', () {
    final c = parallel().conversion;
    expect(statusHeading(c), 'Converting the Game');
    expect(
      statusValue(c),
      matches(RegExp(r'^\d+ % · About \d+ (min|h) left$')),
    );
    final lines = statusLines(c);
    expect(
      [for (final l in lines) l.$1],
      [
        'Season One, Episode 1',
        'Season Two, Episode 1',
        'Season One, Episode 1, female',
        '2 more in work',
      ],
    );
    expect(lines[0].$2, 'Ready to play');
    expect(statusLines(c, most: 8).length, 5);
  });

  test("a step without a count shows its time, and a paused conversion's "
      'overlays show Paused', () {
    final c = ownerFirst().conversion;
    expect(statusLines(c).map((l) => l.$2), ['Ready to play', '23 min']);
    final paused = SetupConversion(
      episodes: c.episodes,
      balances: c.balances,
      paused: true,
    );
    expect(statusHeading(paused), 'Conversion Paused');
    expect(statusValue(paused), '1 %');
    expect(statusLines(paused).last.$2, 'Paused');
    expect(
      statusHeading(SetupConversion(episodes: c.episodes)),
      'Conversion Stopped',
    );
  });

  test('each first episode is told once, and only where it shows', () {
    final s = SetupController(state: ownerFirst());
    expect(s.takeReady((season) => false), isEmpty);
    expect(s.takeReady(), [1]);
    expect(s.takeReady(), isEmpty);
    s.state = parallel();
    expect(s.takeReady(), [2]);
    expect(s.takeReady(), isEmpty);
  });

  test('the popups name the ready first episodes', () {
    expect(
      readyMessage([1]),
      'Season One, Episode 1 is ready to play. The conversion goes on while '
      'you play. The main menu shows how far it is.',
    );
    expect(
      readyMessage([1, 2]),
      startsWith('The first episodes of Season One and Season Two are ready'),
    );
    expect(
      menuReadyText([2]).message,
      'Season Two, Episode 1 is ready to play. The rest of Season Two '
      'follows while you play.',
    );
  });
}
