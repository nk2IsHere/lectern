import 'dart:io';

import 'package:mcsm_paths/mcsm_paths.dart';

/// A folder of mods in the temporary folder, as the tests of the Mods page
/// need them.
final class ModsFixture {
  ModsFixture() : tmp = Directory.systemTemp.createTempSync('mods_page') {
    PlayerMods.shipped = false;
    PlayerMods.root = root;
    ModTrust.path = '${slashed(tmp.path)}/trusted.json';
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
    String? program,
    int programApi = ModProgram.lecternApi,
    String? programDart,
  }) {
    final to = '${dir ?? root}/$id';
    void write(String name, String text) => File('$to/$name')
      ..parent.createSync(recursive: true)
      ..writeAsStringSync(text);
    write(
      'metadata.yml',
      'api: $api\ntitle: "$title"\nauthor: Ann Example\nversion: "$version"\n'
          'dependencies: [$deps]\ndescription: "$description"\n'
          'player: [$player]\n'
          '${program == null ? '' : 'program: {api: $programApi, dart: ${programDart ?? ModProgram.lecternDart}}\n'}',
    );
    if (program != null) write(ModProgram.file, program);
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

  /// Four mods with programs, one that runs, one that waits for the player, one
  /// for another version and one that does not compile.
  void programs() {
    mod(
      'better_bows',
      title: 'Better Bows',
      version: '2.0',
      description: 'A bow that shows where the arrow will land.',
      options: options,
      program: 'runs',
    );
    mod(
      'rain_and_fog',
      title: 'Rain and Fog',
      version: '0.8',
      deps: 's1',
      description: 'Weather for the scenes outside.',
      program: 'waits',
    );
    mod(
      'old_camera',
      title: 'Free Camera',
      version: '1.1',
      description: 'Moves the camera with the mouse.',
      program: 'old',
      programApi: ModProgram.lecternApi + 1,
      programDart: '3.12.0',
    );
    mod(
      'speed_run',
      title: 'Speed Run Timer',
      description: 'Counts the time of each episode.',
      program: 'broken',
    );
    mod(
      'play_clock',
      title: 'Play Clock',
      version: '1.2',
      description: 'Shows a small clock in a corner of the screen.',
    );
    for (final id in ['better_bows', 'old_camera', 'speed_run']) {
      final m = PlayerMods.all().firstWhere((m) => m.id == id);
      ModTrust.add(m.dir, m.programHash);
    }
    PlayerMods.forget();
    for (final m in [...PlayerMods.all()]) {
      PlayerMods.setOn(m.id, true);
    }
  }

  void close() {
    ModTrust.path = null;
    PlayerMods.root = null;
    tmp.deleteSync(recursive: true);
  }
}
