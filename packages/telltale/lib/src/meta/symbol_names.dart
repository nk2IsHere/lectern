import '../hash/crc64.dart';

/// Resolves a CRC64 (Symbol, Handle file name) back to a string, if known.
abstract interface class SymbolNames {
  String? nameOf(int crc);
}

class MapSymbolNames implements SymbolNames {
  MapSymbolNames(Iterable<String> names) {
    for (final n in names) {
      _m.putIfAbsent(crc64OfName(n), () => n);
    }
  }
  final _m = <int, String>{};
  @override
  String? nameOf(int crc) => _m[crc];
}

class CompositeSymbolNames implements SymbolNames {
  CompositeSymbolNames(this.parts);
  final List<SymbolNames> parts;
  @override
  String? nameOf(int crc) {
    for (final p in parts) {
      final n = p.nameOf(crc);
      if (n != null) return n;
    }
    return null;
  }
}
