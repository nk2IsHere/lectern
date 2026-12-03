@Tags(['slicedata'])
library;

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/menu/credits_data.dart';

/// The seasons' credits read from the game folder's credits dialogs.
void main() {
  final ready =
      overlayGameFile('${gameDir()}/s1', 'flows/ui_credits105.flow.json') !=
          null &&
      overlayGameFile('${gameDir()}/s2', 'flows/ui_credits205.flow.json') !=
          null;

  test('S1 shows each episode\'s roll under its own title', () {
    final s1 = seasonCredits(1, (e) => 'Episode $e');
    expect(s1, hasLength(8));
    final ep5 = s1[4];
    expect(ep5.label, 'Episode 5: Order Up!');
    expect(ep5.title, isEmpty);
    expect(ep5.blocks, hasLength(1));
    expect(
      ep5.blocks.single,
      startsWith('WRITTEN BY\nEric Stirpe - Lead\nTimothy Williams'),
    );
    for (final e in s1) {
      expect(e.blocks.join(), isNot(contains('<<id:')));
    }
  }, skip: !ready);

  test('S2 shows each department\'s role over its names, then the legal '
      'text', () {
    final s2 = seasonCredits(2, (e) => 'Episode $e');
    expect(s2, hasLength(5));
    final ep5 = s2.last;
    expect(ep5.label, 'Episode 5');
    expect(ep5.title, contains('ABOVE AND BEYOND'));
    expect(ep5.blocks.first, contains('CREATIVE LEADS\n^^Brian Freyermuth'));
    final departments = ep5.blocks.where((b) => b.contains('#FFFF9E')).length;
    expect(departments, greaterThan(100));
    // A role is followed by its names in the same block, but for the
    // section titles CAST and TELLTALE, INC.
    final titles = ep5.blocks.where(
      (b) => b.contains('#FFFF9E') && !b.contains('\n'),
    );
    expect(titles.map((b) => b.split('^').last), ['CAST', 'TELLTALE, INC.']);
    expect(ep5.blocks.last, contains('Mojang Synergies AB'));
    expect(ep5.gaps.skip(1).first, 2);
    expect(ep5.gaps.last, 1);
  }, skip: !ready);
}
