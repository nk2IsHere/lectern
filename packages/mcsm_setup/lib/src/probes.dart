import 'dart:typed_data';

import 'package:telltale/telltale.dart';

/// The probe of [exe] that found nothing, or null when the slicer finds
/// everything it takes from the exe of [season].
typedef ExeProbes = String? Function(Uint8List exe, GameProfile season);

/// Runs the slicer's probes of an exe. They find the registration table of
/// the engine's Lua functions, the symbol table of its type names and, in
/// S2, the direction bases of the Enlighten solvers.
String? exeProbes(Uint8List exe, GameProfile season) {
  if (engineApiNames(exe).isEmpty) return 'the registration table';
  final symbols = SymbolTable.fromExecutable(exe).names.toSet();
  if (!symbols.containsAll(_typeNames)) return 'the symbol table';
  if (season.enlighten) {
    try {
      findEnlightenBasis(exe);
    } on TelltaleFormatError {
      return 'the Enlighten bases';
    }
  }
  return null;
}

/// Type names of the meta classes that both seasons' records use.
const _typeNames = ['PropertySet', 'Chore', 'Scene', 'D3DMesh'];
