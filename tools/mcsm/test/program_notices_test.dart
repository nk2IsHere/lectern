// The licences that `mcsm mods build` puts beside a program.
import 'dart:convert';
import 'dart:io';

import 'package:mcsm_tool/src/mods/program_notices.dart';
import 'package:test/test.dart';

void main() {
  late Directory work;
  setUp(() => work = Directory.systemTemp.createTempSync('notices'));
  tearDown(() => work.deleteSync(recursive: true));

  void write(String path, String text) => File('${work.path}/$path')
    ..createSync(recursive: true)
    ..writeAsStringSync(text);

  test('each package in the program is there once, and no other one', () {
    write('mod/program/lib/main.dart', '');
    write('sdk/LICENSE', 'the licence of Dart');
    // Two packages of a repository with its licence at the top.
    write('repo/.git/HEAD', '');
    write('repo/LICENSE', 'the licence of the repository\r\n');
    write('repo/packages/one/lib/one.dart', '');
    write('repo/packages/one/THIRD_PARTY_NOTICES.md', 'the licence of a port');
    write('repo/packages/two/lib/two.dart', '');
    // One of pub.dev without a licence, in a cache inside of a repository.
    write('repo/cache/hosted/pub.dev/bare-1.0/lib/bare.dart', '');
    write('repo/cache/hosted/pub.dev/unused-1.0/LICENSE', 'unused');
    write(
      'mod/program/.dart_tool/package_config.json',
      jsonEncode({
        'configVersion': 2,
        'packages': [
          {'name': 'mine', 'rootUri': '../'},
          for (final name in ['one', 'two'])
            {'name': name, 'rootUri': '../../../repo/packages/$name'},
          for (final name in ['bare', 'unused'])
            {
              'name': name,
              'rootUri': '../../../repo/cache/hosted/pub.dev/$name-1.0/',
            },
        ],
      }),
    );
    final kernel = File('${work.path}/program.dill')
      ..writeAsBytesSync([
        0xff,
        for (final name in ['mine', 'two', 'one', 'bare', 'one'])
          ...utf8.encode('\u00e9program:///$name/lib/a.dart'),
        ...utf8.encode('package:unused/unused.dart'),
      ]);
    expect(programPackages(kernel), ['bare', 'mine', 'one', 'two']);
    final without = writeProgramNotices(
      kernel,
      packages: File('${work.path}/mod/program/.dart_tool/package_config.json'),
      own: '${work.path}/mod/program',
      dartSdk: Directory('${work.path}/sdk'),
      to: '${work.path}/mod',
    );
    expect(without, ['bare']);
    final text = File(
      '${work.path}/mod/$programNoticesFile',
    ).readAsStringSync();
    expect('the licence of the repository'.allMatches(text), hasLength(1));
    expect(text, contains('\none, two\n'));
    expect(text, contains('\nCode in one from elsewhere\n'));
    expect(text, contains('the licence of a port'));
    expect(text, contains('the licence of Dart'));
    expect(text, contains('The Flutter Authors'));
    expect(text, isNot(contains('unused')));
    expect(text, isNot(contains('mine')));
  });
}
