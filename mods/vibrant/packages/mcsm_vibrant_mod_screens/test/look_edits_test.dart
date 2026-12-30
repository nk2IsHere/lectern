// The file of a person's edits comes back whole after a change and an undo.
// It runs on a sample and on copies of the edits in the data folder.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:mcsm_vibrant_mod_screens/mcsm_vibrant_mod_screens.dart';

const _sample = '''
# The values that the editor of the look changed, over the ones of the files
# moods/ and scenes.yml of the look.
scenes:
  adv_forestTreehouse:
    mood: plains
    time: morning
    relight: {toward: [-0.609, 0.409, -0.679], mist: 1.0}
    sky: {haze: 0.56}
  adv_forestTreehouse/1:
    camera: cam_cutsceneChore
    at: [7.62, 2.28, 36.77]
    toward: [-0.04, 0.08, -1.0]
    time: 19.0
    fog: {density: 0.00027, sun: 5.199}
moods:
  plains/night:
    light: {sun: 1.5}
''';

void main() {
  late Directory work;
  setUp(() => work = Directory.systemTemp.createTempSync('look_edits'));
  tearDown(() => work.deleteSync(recursive: true));

  void roundTrip(String text) {
    final file = File('${work.path}/edits.yml')..writeAsStringSync(text);
    var changes = 0;
    final edits = LookEdits(file.path, changed: () => changes++)
      ..begin()
      ..set(EditTarget.scene, 'adv_forestTreehouse', 'fog.sun', 2.5)
      ..set(EditTarget.mood, 'plains', 'light.sun', 3.0)
      ..flush();
    expect(file.readAsStringSync(), isNot(text));
    edits
      ..undo()
      ..flush();
    expect(file.readAsStringSync(), text);
    edits.hidden = true;
    expect(file.readAsStringSync(), 'hidden: true\n$text');
    edits.hidden = false;
    expect(file.readAsStringSync(), text);
    expect(changes, 4);
  }

  test('a sample of edits comes back whole', () => roundTrip(_sample));

  test('the first change of a data folder keeps a copy of the edits', () {
    LookEdits open(String path) => LookEdits(path, changed: () {});
    void change(LookEdits edits, double value) => edits
      ..set(EditTarget.scene, 'adv_a', 'fog.sun', value)
      ..flush();
    for (final folder in ['one', 'two']) {
      final file = File('${work.path}/$folder/edits.yml');
      final first = File(LookEdits.firstOf(file.path));
      expect(first.path, endsWith('$folder/edits.before-program.yml'));
      file
        ..createSync(recursive: true)
        ..writeAsStringSync(_sample);
      change(open(file.path), 1);
      expect(first.readAsStringSync(), _sample);
      change(open(file.path), 2);
      expect(first.readAsStringSync(), _sample);
    }
    // A player without edits gets none.
    final none = '${work.path}/none/edits.yml';
    change(open(none), 1);
    expect(File(none).existsSync(), isTrue);
    expect(File(LookEdits.firstOf(none)).existsSync(), isFalse);
  });

  final own = [
    File(mcsmPath('vibrant/edits.yml')),
    if (Directory(mcsmPath('evidence/vibrant/owner-moods')) case final d
        when d.existsSync())
      ...d.listSync().whereType<File>().where((f) => f.path.endsWith('.yml')),
  ].where((f) => f.existsSync()).toList();
  test('the edits in the data folder come back whole from copies', () {
    for (final f in own) {
      final text = f.readAsStringSync();
      roundTrip(text);
      expect(f.readAsStringSync(), text);
    }
  }, skip: own.isEmpty ? 'no edits in the data folder' : false);
}
