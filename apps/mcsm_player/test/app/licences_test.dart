import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/menu/licences.dart';

String _text(String licence) => licenceText(licence);

const _bsd = '''
Copyright 2013, the Dart project authors.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are
met:

    * Redistributions of source code must retain the above copyright
      notice, this list of conditions and the following disclaimer.
    * Redistributions in binary form must reproduce the above
      copyright notice, this list of conditions and the following
      disclaimer in the documentation and/or other materials provided
      with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES ARE DISCLAIMED.
''';

const _apache = '''
      "Contribution" shall mean any work of authorship, excluding
      communication that is conspicuously marked or otherwise
      designated in writing by the copyright owner as "Not a Contribution."

      "Contributor" shall mean Licensor and any individual or Legal Entity
      on behalf of whom a Contribution has been received by Licensor.

   2. Grant of Copyright License. Subject to the terms and conditions of
      this License, each Contributor hereby grants to You a perpetual
      copyright license.

   3. Grant of Patent License. Subject to the terms and conditions of
      this License, each Contributor hereby grants to You a patent license.
''';

const _mit = '''
Copyright (C) 1994-2013 Lua.org, PUC-Rio.

Permission is hereby granted, free of charge, to any person obtaining
a copy of this software and associated documentation files (the
"Software"), to deal in the Software without restriction.

The above copyright notice and this permission notice shall be
included in all copies or substantial portions of the Software.
''';

void main() {
  test('a BSD licence keeps its paragraphs and each item on one line', () {
    expect(
      _text(_bsd),
      'Copyright 2013, the Dart project authors.\n\n'
      'Redistribution and use in source and binary forms, with or without '
      'modification, are permitted provided that the following conditions '
      'are met:\n\n'
      '* Redistributions of source code must retain the above copyright '
      'notice, this list of conditions and the following disclaimer.\n'
      '* Redistributions in binary form must reproduce the above copyright '
      'notice, this list of conditions and the following disclaimer in the '
      'documentation and/or other materials provided with the distribution.'
      '\n\n'
      'THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS '
      '"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES ARE DISCLAIMED.',
    );
  });

  test('an Apache licence keeps its definitions and numbered sections as '
      'its own paragraphs', () {
    final t = _text(_apache);
    expect(t.split('\n\n'), hasLength(4));
    expect(t, contains('"Not a Contribution."\n\n"Contributor" shall mean'));
    expect(t, contains('received by Licensor.\n\n2. Grant of Copyright'));
    expect(t, contains('perpetual copyright license.\n\n3. Grant of Patent'));
  });

  test('an MIT licence joins its wrapped lines', () {
    final t = _text(_mit);
    expect(t.split('\n\n'), hasLength(3));
    expect(t, contains('obtaining a copy of this software'));
  });
}
