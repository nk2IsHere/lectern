import 'dart:convert';
import 'dart:io';

/// The file of a built mod with the licences of the code in its program.
const programNoticesFile = 'THIRD_PARTY_NOTICES.txt';

/// Writes [programNoticesFile] into [to]: the licence of each package whose
/// code is in [kernel], with the notices of the code in it that comes from
/// elsewhere, and the licences of Dart and of Flutter, whose core libraries
/// are in each program. The package in the folder [own] is the author's own.
///
/// [packages] is the package configuration of the program and [dartSdk] the
/// Dart SDK that built it. Returns the packages without a file for their
/// licence.
List<String> writeProgramNotices(
  File kernel, {
  required File packages,
  required String own,
  required Directory dartSdk,
  required String to,
}) {
  final texts = <String, List<String>>{};
  void add(String text, String name) =>
      (texts[text.replaceAll('\r\n', '\n').trim()] ??= []).add(name);
  final without = <String>[];
  final roots = _rootsOf(packages);
  final ownFolder = Directory(own).resolveSymbolicLinksSync();
  for (final name in programPackages(kernel)) {
    final root = roots[name];
    if (root == null) continue;
    final folder = Directory.fromUri(root);
    if (folder.existsSync() && folder.resolveSymbolicLinksSync() == ownFolder) {
      continue;
    }
    final licence = _licenceOf(root);
    if (licence == null) {
      without.add(name);
    } else {
      add(licence.readAsStringSync(), name);
    }
    for (final f in _notices) {
      final notices = File.fromUri(root.resolve(f));
      if (notices.existsSync()) {
        add(notices.readAsStringSync(), 'Code in $name from elsewhere');
      }
    }
  }
  final dart = File('${dartSdk.path}/LICENSE');
  if (dart.existsSync()) add(dart.readAsStringSync(), 'Dart');
  add(_flutter, 'Flutter');
  final line = '=' * 78;
  File('$to/$programNoticesFile').writeAsStringSync(
    [
      'program.dill has code of others beside the code of the mod. These are '
          'their licences.\nKeep this file in the mod when you share it.\n',
      for (final MapEntry(key: text, value: names) in texts.entries)
        '$line\n${names.join(', ')}\n$line\n\n$text\n',
    ].join('\n'),
  );
  return without;
}

/// The packages whose code is in [kernel], in alphabetical order. The file has
/// the address of each source file as `program:///<package>/<path>`.
List<String> programPackages(File kernel) {
  final text = latin1.decode(kernel.readAsBytesSync());
  return {
    for (final m in RegExp('program:///([a-z_][a-z0-9_]*)/').allMatches(text))
      m[1]!,
  }.toList()..sort();
}

/// The folder of each package in the package configuration [packages].
Map<String, Uri> _rootsOf(File packages) {
  final config = jsonDecode(packages.readAsStringSync()) as Map;
  return {
    for (final p in (config['packages'] as List).cast<Map>())
      p['name'] as String: packages.absolute.uri.resolve(
        '${'${p['rootUri']}'.replaceFirst(RegExp(r'/$'), '')}/',
      ),
  };
}

const _licences = [
  'LICENSE',
  'LICENSE.txt',
  'LICENSE.md',
  'LICENCE',
  'COPYING',
];
const _notices = [
  'THIRD_PARTY_NOTICES.md',
  'THIRD_PARTY_NOTICES.txt',
  'NOTICE',
];

/// The licence of the package in [root]. A package of a repository with more
/// than one can have it at the top of the repository.
File? _licenceOf(Uri root) {
  File? inside(Directory d) => _licences
      .map((name) => File('${d.path}/$name'))
      .where((f) => f.existsSync())
      .firstOrNull;
  final folder = Directory.fromUri(root);
  final path = folder.path.replaceFirst(RegExp(r'[/\\]$'), '');
  if (inside(Directory(path)) case final f?) return f;
  // The packages of pub.dev are in no repository of their own.
  if (root.pathSegments.contains('hosted')) return null;
  for (var d = Directory(path); ; d = d.parent) {
    if (FileSystemEntity.typeSync('${d.path}/.git') !=
        FileSystemEntityType.notFound) {
      return inside(d);
    }
    if (d.parent.path == d.path) return null;
  }
}

/// The licence of Flutter, which a Dart SDK without Flutter does not have.
const _flutter = '''
Copyright 2014 The Flutter Authors. All rights reserved.

Redistribution and use in source and binary forms, with or without modification,
are permitted provided that the following conditions are met:

    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.
    * Neither the name of Google Inc. nor the names of its
      contributors may be used to endorse or promote products derived
      from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS" AND
ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED
WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT OWNER OR CONTRIBUTORS BE LIABLE FOR
ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES;
LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON
ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT
(INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS
SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
''';
