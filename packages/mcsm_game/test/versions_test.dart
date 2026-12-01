import 'dart:io';

import 'package:mcsm_game/mcsm_game.dart';
import 'package:test/test.dart';

void main() {
  test("the About text's versions are filled as Menu_About.lua fills them", () {
    expect(
      aboutText(
        'Build Version: {BUILD_VERSION}\n'
        'Telltale Engine Version: {ENGINE_VERSION}',
      ),
      'Build Version: $playerBuildVersion\n'
      'Telltale Engine Version: v27 - 03/2017',
    );
  });

  test("the build version is the player's own version", () {
    final pubspec = File(
      '../../apps/mcsm_player/pubspec.yaml',
    ).readAsLinesSync();
    expect(pubspec, contains('version: $playerBuildVersion'));
  });
}
