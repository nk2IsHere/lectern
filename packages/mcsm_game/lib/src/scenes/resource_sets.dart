// Resource sets as the boot sees them: the slice manifest's `resourceSets`
// (every description, its mode, priority, location, files, and whether this
// boot enables it).

import '../lua/objects.dart';

class ResourceSet {
  ResourceSet(
    this.name,
    this.priority,
    this.mode,
    this.location,
    this.fileNames, {
    required this.enabled,
  }) : files = {for (final f in fileNames) f.toLowerCase()};
  final String name;
  int priority;

  /// constant, bootable or localization.
  final String mode;
  final String location;

  /// The scripts and props it maps, as named and lower-cased.
  final List<String> fileNames;
  final Set<String> files;
  bool enabled;

  bool get dynamic => mode != 'constant';
  bool get bootable => mode == 'bootable';
  bool get sticky => mode == 'localization';
}

class ResourceSets {
  /// From the slice's resource set descriptions ([SliceIndex.resourceSets]).
  ResourceSets(List<Object?> descriptions) {
    for (final m in descriptions.cast<Map>()) {
      final s = ResourceSet(
        m['name'] as String,
        (m['priority'] as num).toInt(),
        m['mode'] as String,
        m['location'] as String? ?? '',
        (m['files'] as List? ?? const []).cast<String>(),
        enabled: m['enabled'] as bool? ?? false,
      );
      _byCrc[symbolOfLua(s.name)] = s;
      all.add(s);
    }
  }

  final all = <ResourceSet>[];
  final _byCrc = <int, ResourceSet>{};

  /// By `LuaToSymbol` (case-insensitive).
  ResourceSet? bySymbol(int crc) => _byCrc[crc];

  /// By name (case-insensitive).
  ResourceSet? byName(String name) => _byCrc[symbolOfLua(name)];
}
