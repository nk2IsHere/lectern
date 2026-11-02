// Property sets in the typed mirror's shape (docs/formats/port/flow.md).

import 'ids.dart';

/// One key of a PropertySet: its Symbol, type name and value, the value in the
/// typed mirror's JSON encoding (kept as is).
final class FlowProp {
  const FlowProp(this.key, this.type, this.value);
  final FlowSym key;
  final String type;
  final Object? value;

  factory FlowProp.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    return FlowProp(
      FlowSym.fromJson(m['key']),
      m['type'] as String,
      m['value'],
    );
  }

  Map<String, Object?> toJson() => {
    'type': type,
    'key': key.toJson(),
    'value': value,
  };
}

/// A PropertySet: version, flags, parent prop files, typed keys in file order,
/// and the embedded value some sets carry (typed mirror JSON).
final class FlowPropertySet {
  FlowPropertySet({
    this.version = 2,
    this.flags = 0,
    this.parents = const [],
    this.props = const [],
    this.embedded,
  });

  final int version, flags;
  final List<FlowHandle> parents;
  final List<FlowProp> props;
  final Object? embedded;

  /// The key with Symbol [crc], if this set holds it (parents not consulted).
  FlowProp? operator [](int crc) {
    for (final p in props) {
      if (p.key.crc == crc) return p;
    }
    return null;
  }

  factory FlowPropertySet.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    return FlowPropertySet(
      version: m['version'] as int,
      flags: m['flags'] as int,
      parents: [for (final p in m['parents'] as List) FlowHandle.fromJson(p)],
      props: [for (final p in m['props'] as List) FlowProp.fromJson(p)],
      embedded: m['embedded'],
    );
  }

  Map<String, Object?> toJson() => {
    'version': version,
    'flags': flags,
    'parents': [for (final p in parents) p.toJson()],
    'props': [for (final p in props) p.toJson()],
    if (embedded != null) 'embedded': embedded,
  };
}

/// `DlgObjectProps`: flags bit 1 user, 2 production, 4 tool property sets.
final class FlowObjectProps {
  const FlowObjectProps({
    this.flags = 0,
    this.user,
    this.production,
    this.tool,
  });

  final int flags;
  final FlowPropertySet? user, production, tool;

  static const none = FlowObjectProps();

  factory FlowObjectProps.fromJson(Object? j) {
    final m = j as Map<String, Object?>;
    FlowPropertySet? set(String k) =>
        m[k] == null ? null : FlowPropertySet.fromJson(m[k]);
    return FlowObjectProps(
      flags: m['flags'] as int,
      user: set('user'),
      production: set('production'),
      tool: set('tool'),
    );
  }

  Map<String, Object?> toJson() => {
    'flags': flags,
    if (user != null) 'user': user!.toJson(),
    if (production != null) 'production': production!.toJson(),
    if (tool != null) 'tool': tool!.toJson(),
  };
}
