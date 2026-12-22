# rfw's text format

`model.dart` and `text.dart` are `lib/src/dart/model.dart` and `lib/src/dart/text.dart` of the package
[rfw](https://pub.dev/packages/rfw) 2.0.0 by the Flutter Authors, under the BSD licence in `LICENSE`. `dart format` ran
over them. They have no other change.

The package rfw needs the Flutter SDK. The `mcsm` tool is built with a Dart SDK alone and checks a mod's screens with
these files. The player draws the screens with the package itself. A test of `mcsm_ui` compares the files with the
package that it resolves, so a new version of rfw needs a new copy here.
