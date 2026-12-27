import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

/// A folder of mods in the temporary folder, as the tests of the Mods page
/// need them.
final class ModsFixture {
  ModsFixture() : tmp = Directory.systemTemp.createTempSync('mods_page') {
    PlayerMods.shipped = false;
    PlayerMods.root = root;
  }

  final Directory tmp;
  String get root => '${slashed(tmp.path)}/mods';

  static const options = '''
- id: greet
  label: Show a Greeting
  description: Shows a line at the start of each episode.
  kind: toggle
  default: true
- id: corner
  label: Corner
  description: The corner of the screen that shows the clock.
  kind: choice
  values: [Left, Right]
  default: Right
- id: size
  label: Text Size
  description: The size of the clock's digits.
  kind: slider
  min: 1
  max: 3
  step: 0.5
  default: 2
''';

  /// Writes a mod into [dir], by default into the player's mods.
  String mod(
    String id, {
    required String title,
    String version = '1.0',
    String deps = 's1, s2',
    int api = 1,
    String description = '',
    String options = '',
    String player = '',
    String? dir,
  }) {
    final to = '${dir ?? root}/$id';
    void write(String name, String text) => File('$to/$name')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    write(
      'metadata.yml',
      'api: $api\ntitle: "$title"\nauthor: Ann Example\nversion: "$version"\n'
          'dependencies: [$deps]\ndescription: "$description"\n'
          'player: [$player]\n',
    );
    if (options.isNotEmpty) write('options.yml', options);
    write('init.lua', 'local x = 1\n');
    PlayerMods.forget();
    return to;
  }

  /// Three mods, one on, one off and one that stopped.
  void three() {
    mod(
      'play_clock',
      title: 'Play Clock',
      version: '1.2',
      description:
          'Shows a small clock in a corner of the screen while you play.',
      options: options,
    );
    mod(
      'longer_choices',
      title: 'Longer Choices',
      description: 'Gives you twice the time to answer.',
    );
    mod(
      'red_sky',
      title: 'Red Sky',
      version: '0.3',
      deps: 's2',
      description: 'Colors the sky at sunset.',
    );
    PlayerMods.setOn('play_clock', true);
    PlayerMods.setOn('red_sky', true);
    PlayerMods.move('play_clock', -2);
    PlayerMods.move('red_sky', 2);
    PlayerMods.setErrors(
      'red_sky',
      count: 3,
      text:
          'red_sky/scripts/Sky.lua:12: attempt to index a nil value '
          "(field 'agent')",
      stopped: true,
      version: '0.3',
    );
  }

  void close() {
    PlayerMods.root = null;
    tmp.deleteSync(recursive: true);
  }
}
