import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_player/src/app/menu/game_catalog.dart';
import 'package:mcsm_player/src/app/menu/menu_look.dart';
import 'package:mcsm_ui/mcsm_ui.dart' show uiWarningGlyph;

CatalogEntry _ep(String name, int season) => CatalogEntry(
  name: name,
  path: '/game/$name',
  season: season,
  episodeSet: 'Minecraft${name.substring(2, 5)}',
  scene: 'adv_x.scene',
);

void main() {
  final both = {
    1: [_ep('ep101_male', 1)],
    2: [_ep('ep201_male', 2)],
  };
  final oneOnly = {
    1: [_ep('ep101_male', 1)],
  };
  final twoOnly = {
    2: [_ep('ep201_male', 2)],
  };

  test("the look is the one season's, else the player's choice", () {
    expect(menuLookOf(oneOnly, MenuLook.fromId('s2')), MenuLook.fromId('s1'));
    expect(menuLookOf(twoOnly, MenuLook.fromId('s1')), MenuLook.fromId('s2'));
    expect(menuLookOf(both, MenuLook.fromId('s1')), MenuLook.fromId('s1'));
    expect(menuLookOf(both, MenuLook.fromId('s2')), MenuLook.fromId('s2'));
    expect(MenuLook.fromId(null), MenuLook.fromId('s2'));
    expect(MenuLook.fromId('s1'), MenuLook.fromId('s1'));
  });

  test("the still art is S2's key art or our art of S1", () {
    expect(
      menuStillArt(MenuLook.fromId('s2')),
      'ui_carouselDisplay_imageEpisode1',
    );
    expect(menuStillArt(MenuLook.fromId('s1')), 'episode_art_ep101');
  });

  test('the row is a dropdown of both looks with both seasons', () {
    MenuLook? picked;
    final row = menuLookRow(both, MenuLook.fromId('s2'), (l) => picked = l);
    expect(row.values, ['Season Two', 'Season One']);
    expect(row.index, 0);
    expect(row.dropdown, isTrue);
    expect(row.disabled, isNull);
    row.onChanged(1);
    expect(picked, MenuLook.fromId('s1'));
  });

  test('with one season the row shows it and says why it takes no pick', () {
    final row = menuLookRow(
      oneOnly,
      MenuLook.fromId('s2'),
      (_) => fail('picked'),
    );
    expect(row.values, ['Season One']);
    expect(
      row.disabled,
      'The main menu has the look of Season One, the one season converted. '
      'Convert Season Two in Settings, Game to choose.',
    );
    row.onChanged(0);
  });

  test("our kit holds the episode select's textures that S1 lacks", () {
    // S1's look reads them from our kit. Without them the art draws black,
    // the cards grey and the glyph of More Options as a black square.
    for (final t in [
      'ui_carouselDisplay_mainButton',
      'ui_carouselDisplay_backgroundGradient',
      'ui_carouselElement_colorHolder',
      'ui_legend_moreIcon',
      uiWarningGlyph,
    ]) {
      expect(
        File('${mcsmRepo()}/mods/ui/made/textures/$t.png').existsSync(),
        isTrue,
        reason: t,
      );
    }
  });
}
