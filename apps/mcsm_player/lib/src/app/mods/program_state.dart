// The state of a mod that is a program, in words for the Mods page.
import 'package:mcsm_paths/mcsm_paths.dart';

/// Where the program of a mod is on its way to run.
enum ProgramStage {
  /// Nothing keeps it from running.
  ready,

  /// The player has not confirmed this very file.
  waits,

  /// The file is another one than the player confirmed.
  changed,

  /// It was made for another interface or for another Dart.
  otherVersion,
  compiles,

  /// The compiler refused it.
  broken,

  /// Lectern ended early with mods on, and the player has not answered the
  /// question about it.
  held,

  /// It did not start or was ended.
  stopped,
}

/// The stage of a program and its reason, which is empty without one.
typedef ProgramState = ({ProgramStage stage, String reason});

/// The difference between the versions of [p] and of this Lectern, with both
/// numbers of each that differs.
String versionsOf(ModProgram p) {
  const api = ModProgram.lecternApi;
  final dart = ModProgram.lecternDart;
  String of(int a, String d) => [
    if (p.api != api) 'interface $a',
    if (p.dart != dart) d.isEmpty ? 'an unknown Dart' : 'Dart $d',
  ].join(' and ');
  return 'It was made for ${of(p.api, p.dart)}. This Lectern has '
      '${of(api, dart)}.';
}

/// The [reason] of the end of a program in words for the player. It starts with
/// the file of the library or with the word for the part that ended.
String reasonOf(String reason) => reason
    .replaceFirst(RegExp(r'^.*?\.(dylib|so|dll): '), '')
    .replaceFirst(RegExp(r'^(player|game|look) '), 'It ');

/// The [reason] without the stack of an exception.
String withoutStack(String reason) =>
    reason.split(RegExp(r'\s#0\s')).first.trimRight();

/// The warning's title and its three sentences.
const programTitle = 'This mod is a program';
const programCan =
    'It can read, change and delete your files and use the internet, like any '
    'program that you install.';
const programUnchecked = 'Lectern cannot check or limit what it does.';
const programTrust = 'Add it only if you trust the person who made it.';
