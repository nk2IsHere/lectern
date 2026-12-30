/// The folders of a mod that is a program of its own.
final class ModFolders {
  const ModFolders({
    required this.own,
    required this.data,
    required this.cache,
  });

  /// The folder of the mod's files, which it only reads.
  final String own;

  /// The folder for what the player made with the mod. It does not have to
  /// exist yet.
  final String data;

  /// The folder for files that the mod can make again, shared by all mods. A mod
  /// uses a folder of its own in it.
  final String cache;

  Map<String, Object?> toJson() => {'own': own, 'data': data, 'cache': cache};

  static ModFolders fromJson(Map<String, Object?> j) => ModFolders(
    own: j['own']! as String,
    data: j['data']! as String,
    cache: j['cache']! as String,
  );
}
