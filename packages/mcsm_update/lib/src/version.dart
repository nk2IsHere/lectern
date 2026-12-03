/// A version of the player of the form `MAJOR.MINOR.PATCH`, such as `0.4.0`.
final class PlayerVersion implements Comparable<PlayerVersion> {
  const PlayerVersion(this.major, this.minor, this.patch);

  final int major, minor, patch;

  /// Reads [text] of the form `0.4.0`. Returns null for any other form.
  static PlayerVersion? tryParse(String text) {
    final m = RegExp(r'^(\d+)\.(\d+)\.(\d+)$').firstMatch(text.trim());
    if (m == null) return null;
    return PlayerVersion(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!));
  }

  @override
  int compareTo(PlayerVersion other) => major != other.major
      ? major.compareTo(other.major)
      : minor != other.minor
      ? minor.compareTo(other.minor)
      : patch.compareTo(other.patch);

  bool operator >(PlayerVersion other) => compareTo(other) > 0;
  bool operator <(PlayerVersion other) => compareTo(other) < 0;

  @override
  bool operator ==(Object other) =>
      other is PlayerVersion && compareTo(other) == 0;

  @override
  int get hashCode => Object.hash(major, minor, patch);

  @override
  String toString() => '$major.$minor.$patch';
}
