// The times of day of a mood. A mood is a place such as a pale garden. Its file
// has the light of one time, and the other times are made from it.
import 'dart:math' as math;

/// A time of day that a scene or a shot can name beside its mood.
enum LookTime {
  day,
  evening,
  night;

  /// Reads the `time` of an entry or of a mood's file, null for none and for a
  /// place without times such as a cave.
  static LookTime? of(Object? name) {
    for (final t in values) {
      if (t.name == '$name') return t;
    }
    return null;
  }
}

/// The values of a mood at another time than its own.
abstract final class LookTimes {
  /// The factors of each value in the evening and at night against the day.
  /// One factor is that of a number, three are those of a colour.
  static const _factors = <String, (List<double>, List<double>)>{
    'light.sun': ([1.1], [0.32]),
    'light.sun_tint': ([1.35, 0.92, 0.5], [0.55, 0.8, 1.45]),
    'light.ambient': ([0.85, 0.84, 0.96], [0.3, 0.38, 0.62]),
    'light.zenith': ([0.9, 0.8, 0.9], [0.16, 0.2, 0.36]),
    'light.horizon': ([1.1, 0.75, 0.7], [0.14, 0.2, 0.42]),
    'light.ground': ([1.0, 0.8, 0.7], [0.12, 0.15, 0.3]),
    'light.blocks': ([1.5], [2.6]),
    'light.faces_blocks': ([1.2], [1.8]),
    'light.rig': ([0.92], [0.72]),
    'relight.sun': ([1.7, 0.95, 0.36], [0.16, 0.26, 0.67]),
    'relight.zenith': ([0.85, 0.75, 0.9], [0.2, 0.23, 0.42]),
    'relight.horizon': ([1.05, 0.75, 0.82], [0.15, 0.2, 0.47]),
    'relight.ground': ([1.0, 0.8, 0.7], [0.1, 0.13, 0.36]),
    'relight.warmth': ([1.3], [2]),
    'relight.most': ([0.9], [0.7]),
    'sky.zenith': ([1.25, 0.76, 0.72], [0.12, 0.09, 0.15]),
    'sky.horizon': ([1.65, 0.76, 0.55], [0.07, 0.1, 0.25]),
    'sky.cloud_sun': ([1.2, 0.75, 0.6], [0.065, 0.09, 0.19]),
    'sky.cloud_shade': ([0.72, 0.55, 0.62], [0.034, 0.046, 0.087]),
    'sky.halo_colour': ([1.0, 0.7, 0.45], [0.5, 0.75, 1.5]),
    'fog.sun': ([1.0], [0.5]),
    'fog.sun_tint': ([1.0, 0.85, 0.65], [0.7, 0.9, 1.3]),
    'fog.colour': ([1.1, 0.85, 0.8], [0.45, 0.55, 0.85]),
    'fog.lamps': ([1.6], [3]),
  };

  /// The values that a time sets whatever the mood has. The evening's glow and
  /// the stars belong to the time alone.
  static const _set = <LookTime, Map<String, Object>>{
    LookTime.day: {'sky.warm_share': 0.0, 'sky.stars': 0.0, 'sky.halo': 0.7},
    LookTime.evening: {
      'sky.warm': [1.3, 0.55, 0.28],
      'sky.warm_share': 0.9,
      'sky.warm_width': 85.0,
      'sky.warm_height': 0.22,
      'sky.stars': 0.2,
      'sky.halo': 1.0,
    },
    LookTime.night: {'sky.warm_share': 0.0, 'sky.stars': 1.6, 'sky.halo': 0.15},
  };

  /// The height of the light over the ground in degrees.
  static const heights = {
    LookTime.day: 48.0,
    LookTime.evening: 13.0,
    LookTime.night: 42.0,
  };

  /// Returns the sections that cover the values [of] a mood made for the time
  /// [from] when it is [to]. The key of [of] is `section.name`.
  static Map<Object?, Object?> between(
    Map<String, Object?> of,
    LookTime from,
    LookTime to,
  ) {
    final out = <Object?, Object?>{};
    void put(String key, Object value) {
      final [section, name] = key.split('.');
      final own = out.putIfAbsent(section, () => <Object?, Object?>{});
      (own! as Map<Object?, Object?>)[name] = value;
    }

    for (final MapEntry(:key, value: both) in _factors.entries) {
      final a = _of(both, from), b = _of(both, to);
      switch (of[key]) {
        case final num v:
          put(key, v * b[0] / a[0]);
        case final List l when l.length == 3 && a.length == 3:
          put(key, [for (var i = 0; i < 3; i++) (l[i] as num) * b[i] / a[i]]);
      }
    }
    // A sky that the mood leaves as shipped has no colours of its own.
    final painted = (of['sky.share'] as num? ?? 0) > 0;
    for (final MapEntry(:key, :value) in _set[to]!.entries) {
      if (painted) put(key, value);
    }
    put('light.sun_height', heights[to]!);
    if (of['relight.toward'] case final List l) {
      put('relight.toward', lowered(l, to));
    }
    return out;
  }

  static List<double> _of((List<double>, List<double>) both, LookTime t) =>
      switch (t) {
        LookTime.day => const [1, 1, 1],
        LookTime.evening => both.$1,
        LookTime.night => both.$2,
      };

  /// Returns the direction [toward] the sun at the height of the time [to] on
  /// the same side.
  static List<double> lowered(List<Object?> toward, LookTime to) {
    final x = (toward[0]! as num).toDouble(),
        z = (toward[2]! as num).toDouble();
    final flat = math.sqrt(x * x + z * z), h = heights[to]! * math.pi / 180;
    if (flat < 1e-6) return [math.cos(h), math.sin(h), 0];
    return [x / flat * math.cos(h), math.sin(h), z / flat * math.cos(h)];
  }
}
