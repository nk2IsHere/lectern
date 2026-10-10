import '../hash/crc64.dart';
import '../meta/value.dart';

/// A property value found by [PropChain], with where it came from.
class PropValue {
  const PropValue(this.value, this.typeName, this.definedIn);
  final Object? value;
  final String typeName;

  /// CRC of the `.prop` that defined it; null when the local set did.
  final int? definedIn;
}

/// Key lookup through a PropertySet's parent-prop DAG (docs/formats/narrative.md):
/// the local set first, then each parent in list order, depth-first. The precedence
/// is not engine-verified.
class PropChain {
  PropChain(this.load);

  /// The `.prop` file whose name CRC is given, or null when it is missing.
  final MetaPropertySet? Function(int crc) load;

  PropValue? lookup(MetaPropertySet local, String key) =>
      lookupCrc(local, crc64OfName(key));

  PropValue? lookupCrc(MetaPropertySet local, int keyCrc) {
    final own = _find(local, keyCrc, null);
    if (own != null) return own;
    for (final p in parentsInOrder(local)) {
      final ps = load(p);
      final v = ps == null ? null : _find(ps, keyCrc, p);
      if (v != null) return v;
    }
    return null;
  }

  /// The effective PropertySet: every key reachable through the chain, the first
  /// occurrence in lookup order winning.
  Map<int, PropValue> flatten(MetaPropertySet local) {
    final out = <int, PropValue>{};
    void take(MetaPropertySet ps, int? from) {
      for (final g in ps.groups) {
        for (final (k, v) in g.entries) {
          out.putIfAbsent(k, () => PropValue(v, g.typeName, from));
        }
      }
    }

    take(local, null);
    for (final p in parentsInOrder(local)) {
      final ps = load(p);
      if (ps != null) take(ps, p);
    }
    return out;
  }

  /// The local set's own keys only (no parents), first occurrence winning.
  Map<int, PropValue> flattenLocal(MetaPropertySet local) {
    final out = <int, PropValue>{};
    for (final g in local.groups) {
      for (final (k, v) in g.entries) {
        out.putIfAbsent(k, () => PropValue(v, g.typeName, null));
      }
    }
    return out;
  }

  /// Every reachable parent, in lookup order, each once.
  List<int> parentsInOrder(MetaPropertySet local) {
    final out = <int>[];
    final seen = <int>{};
    void visit(List<int> parents) {
      for (final p in parents) {
        if (!seen.add(p)) continue;
        out.add(p);
        final ps = load(p);
        if (ps != null) visit(ps.parents);
      }
    }

    visit(local.parents);
    return out;
  }

  static PropValue? _find(MetaPropertySet ps, int keyCrc, int? from) {
    for (final g in ps.groups) {
      for (final (k, v) in g.entries) {
        if (k == keyCrc) return PropValue(v, g.typeName, from);
      }
    }
    return null;
  }
}
