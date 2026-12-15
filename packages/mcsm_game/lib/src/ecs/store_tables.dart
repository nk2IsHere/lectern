import 'package:prismarine_ecs/prismarine_ecs.dart' show StoreDescriptor;

/// The sim store's tables for its readers, sent with a frame when they
/// changed. A [descriptor] starts a new store, whose readers drop the tables
/// they had before they apply the rest.
final class StoreTables {
  const StoreTables({
    this.descriptor,
    this.despawned = const [],
    this.spawned = const [],
    this.names = const [],
    this.keys = const [],
    this.firstString = 1,
    this.strings = const [],
    this.skeletons = const [],
  });

  final StoreDescriptor? descriptor;

  /// The entities that the frame despawned, applied before [spawned].
  final List<int> despawned;

  /// The entities that the frame spawned, each with its lower-cased agent
  /// name and its agent key at the same place in [names] and [keys].
  final List<int> spawned;
  final List<String> names;
  final List<int> keys;

  /// The strings added to the string table, the first with the id
  /// [firstString].
  final int firstString;
  final List<String> strings;

  /// The skeletons that the store's poses met, each with its id and joint
  /// names.
  final List<(int, List<String>)> skeletons;
}
