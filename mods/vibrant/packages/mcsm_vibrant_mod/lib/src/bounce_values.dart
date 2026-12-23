// The values of the bounce light for one scene, the section `bounce` of the
// mod's look/bounce.yml, of the moods and of look/scenes.yml.

/// The values of the section `bounce`.
class BounceValues {
  /// Whether the scene takes the light at all. Without it Enlighten and the
  /// ambient colours stay, and the scene is not cut into cells.
  bool on = false;
  double strength = 1, mood = 0;
  double ambient = 0, sun = 1, whiten = 0, lamps = 1, baked = 1, day = 0;

  /// The share by which a place in the open takes the hue of the sky's light,
  /// and that hue, or null for the one of the mood.
  double sky = 0;
  List<double>? skyTint;
  List<double> zenith = const [0, 0, 0], horizon = const [0, 0, 0];
  List<double> ground = const [0, 0, 0];

  /// The lowest and the highest corner of the cells, or null for the part of
  /// the scene that its play uses.
  List<double>? box;

  /// The factor of the light that blocks emit.
  double glow = 1;

  /// The seconds in which the light takes the place of the scene's own.
  double fade = 1;

  /// 1 to show the probes, 2 to show the cells by the light of their sides.
  int view = 0;

  // alloc-cold: a change of the scene or of an option.
  /// Takes [values], which stand at [where]. Throws a [FormatException] for a
  /// value of another form.
  void apply(Map<Object?, Object?> values, String where) {
    for (final MapEntry(:key, :value) in values.entries) {
      _set('$key', value, '$where.$key');
    }
  }

  void _set(String name, Object? value, String where) {
    double number() => value is num
        ? value.toDouble()
        : throw FormatException('$where is not a number.');
    List<double> numbers(int n) =>
        value is List && value.length == n && value.every((v) => v is num)
        ? [for (final v in value) (v as num).toDouble()]
        : throw FormatException('$where is not $n numbers.');
    switch (name) {
      case 'on':
        on = value is bool
            ? value
            : throw FormatException('$where is not true or false.');
      case 'strength':
        strength = number();
      case 'mood':
        mood = number().clamp(0, 1);
      case 'ambient':
        ambient = number();
      case 'sky':
        sky = number().clamp(0, 1);
      case 'sky_tint':
        skyTint = numbers(3);
      case 'whiten':
        whiten = number();
      case 'sun':
        sun = number();
      case 'lamps':
        lamps = number();
      case 'baked':
        baked = number();
      case 'day':
        day = number();
      case 'zenith':
        zenith = numbers(3);
      case 'horizon':
        horizon = numbers(3);
      case 'ground':
        ground = numbers(3);
      case 'box':
        final b = numbers(6);
        box = b.every((v) => v == 0) ? null : b;
      case 'glow':
        glow = number();
      case 'fade':
        fade = number().clamp(0, 10);
      case 'view':
        view = number().round();
      default:
        throw FormatException('$where is no value of the light.');
    }
  }
}
