import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// An S1 episode's overlay as the cook lays it out: the plain programs in
/// `shaders/`, the pulled ones in `cooked/shaders/`.
void _overlay(String dir, {required bool max}) {
  void write(String rel) => (File(
    '$dir/$rel',
  )..parent.createSync(recursive: true)).writeAsStringSync('x');
  write('metadata.yml');
  write('shaders/programs/S1/0/TtGlowPrepareFragment.frag');
  write('cooked/shaders/programs/S1/0/TtGlowEmissiveMaskFragment.frag');
  if (max) {
    write('shaders/programs/S1/0/TtGlowPrepareOverFragment.frag');
    write('cooked/shaders/programs/S1/0/TtGlowEmissiveMaxFragment.frag');
  }
}

void main() {
  late String tmp;
  setUpAll(() {
    tmp = Directory.systemTemp.createTempSync('glow_max_cooked').path;
    addTearDown(() => Directory(tmp).deleteSync(recursive: true));
    _overlay('$tmp/folder/with', max: true);
    _overlay('$tmp/packed/with', max: true);
    _overlay('$tmp/folder/without', max: false);
    packOverlay('$tmp/packed/with');
  });

  test('a cook with the MAX programs takes the MAX pass in either form', () {
    expect(glowMaxCooked('$tmp/folder/with'), isTrue);
    expect(glowMaxCooked('$tmp/packed/with'), isTrue);
  });

  test('a cook from before the MAX programs keeps the screen blend', () {
    expect(glowMaxCooked('$tmp/folder/without'), isFalse);
  });
}
