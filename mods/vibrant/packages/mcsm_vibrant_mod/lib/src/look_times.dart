// The times of day of a mood. A mood is a place such as a pale garden. Its file
// has the light of one time, and the light of each other time is made from it.
import 'dart:math' as math;

/// A time of day that a scene or a shot can name beside its mood, as a word or
/// as an hour from 0 to 24.
class LookTime {
  const LookTime(this.hour);
  final double hour;

  static const night = LookTime(0),
      morning = LookTime(6.5),
      day = LookTime(12),
      evening = LookTime(18.5);

  /// The times that have a name, in the order of a day.
  static const named = {
    'morning': morning,
    'day': day,
    'evening': evening,
    'night': night,
  };

  /// Reads the `time` of an entry or of a mood's file, null for none and for a
  /// place without times such as a cave.
  static LookTime? of(Object? value) {
    if (named['$value'] case final t?) return t;
    final hour = double.tryParse('$value');
    return hour == null || !hour.isFinite ? null : LookTime(hour % 24);
  }

  /// The name, or the hour for a time without one.
  String get name {
    for (final MapEntry(:key, :value) in named.entries) {
      if (value == this) return key;
    }
    return hour.toStringAsFixed(2);
  }

  /// The place in the turn of the light, 0 by day, 1 in the evening, 2 at
  /// night and 3 in the morning. The light stays the same for hours around
  /// noon and at night.
  double get phase {
    double leg(double from, double to) {
      final t = (hour - from) / (to - from);
      return t * t * (3 - 2 * t);
    }

    return switch (hour) {
      < 4.5 || >= 21 => 2,
      < 6.5 => 2 + leg(4.5, 6.5),
      < 9 => (3 + leg(6.5, 9)) % 4,
      < 16 => 0,
      < 18.5 => leg(16, 18.5),
      _ => 1 + leg(18.5, 21),
    };
  }

  /// The name of the edits of a mood at this time. All hours with one light
  /// share it.
  String get entry => switch (phase) {
    0 => 'day',
    2 => 'night',
    _ => name,
  };

  /// The way from [a] to [b] in phases, from 0 to 2.
  static double between(double a, double b) {
    final d = (a - b).abs() % 4;
    return d > 2 ? 4 - d : d;
  }

  /// The hours from this time to [other], from 0 to 12.
  double hoursTo(LookTime other) {
    final d = (hour - other.hour).abs() % 24;
    return d > 12 ? 24 - d : d;
  }

  @override
  bool operator ==(Object other) => other is LookTime && other.hour == hour;

  @override
  int get hashCode => hour.hashCode;

  @override
  String toString() => name;
}

/// The values of a mood at another time than its own.
abstract final class LookTimes {
  /// The factors of each value in the evening and at night against the day.
  /// One factor is that of a number, three are those of a colour.
  static const _factors = <String, (List<double>, List<double>)>{
    'light.sun': ([1.1], [0.22]),
    'light.sun_tint': ([1.35, 0.92, 0.5], [0.55, 0.8, 1.45]),
    'light.ambient': ([0.85, 0.84, 0.96], [0.2, 0.27, 0.46]),
    'light.zenith': ([0.9, 0.8, 0.9], [0.16, 0.2, 0.36]),
    'light.horizon': ([1.1, 0.75, 0.7], [0.14, 0.2, 0.42]),
    'light.ground': ([1.0, 0.8, 0.7], [0.12, 0.15, 0.3]),
    'light.blocks': ([1.5], [2.6]),
    'light.faces_blocks': ([1.2], [1.8]),
    'light.rig': ([0.92], [0.62]),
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

  /// The values of the light that changes between the sun and the moon. It is
  /// weak then, as it moves from one to the other side of the sky's rim.
  static const _suns = {'light.sun', 'relight.sun', 'fog.sun'};

  /// The values that a time has whatever the mood has, by day, in the evening,
  /// at night and in the morning. The glow and the stars belong to the time.
  static const _set = <String, List<Object>>{
    'sky.warm': [
      [1.3, 0.55, 0.28],
      [1.3, 0.55, 0.28],
      [1.25, 0.6, 0.42],
      [1.25, 0.6, 0.42],
    ],
    'sky.warm_share': [0.0, 0.9, 0.0, 0.7],
    'sky.warm_width': [85.0, 85.0, 85.0, 85.0],
    'sky.warm_height': [0.22, 0.22, 0.18, 0.18],
    'sky.stars': [0.0, 0.2, 1.6, 0.2],
    'sky.halo': [0.7, 1.0, 0.15, 0.9],
  };

  /// The degrees of the sun, or at night of the moon, over the ground by hour.
  static const _heights = [
    (0.0, 42.0), (4.0, 20.0), (5.2, 4.0), (6.5, 13.0), (9.0, 34.0), //
    (12.0, 48.0), (15.0, 36.0), (17.0, 22.0), (18.5, 13.0), (19.8, 4.0), //
    (21.0, 20.0), (24.0, 42.0),
  ];

  /// The height of the light over the ground at [t] in degrees.
  static double heightAt(LookTime t) {
    var (from, low) = _heights.first;
    for (final (to, high) in _heights.skip(1)) {
      if (t.hour <= to) return _mix(low, high, (t.hour - from) / (to - from));
      (from, low) = (to, high);
    }
    return low;
  }

  /// The share of the sun's light that is left near its change with the moon.
  static double _rim(LookTime t) {
    var least = 1.0;
    for (final change in const [5.2, 19.8]) {
      final d = (t.hour - change).abs();
      if (d < 1) least = math.min(least, 0.15 + 0.85 * d * d * (3 - 2 * d));
    }
    return least;
  }

  /// The hours on which the sun goes from the place that a mood or a scene
  /// gives it to the one of the time.
  static const _way = 1.5;

  /// Returns the sections that cover the values [of] a mood made for the time
  /// [from] when it is [to]. The key of [of] is `section.name`. At [from] they
  /// are the mood's own.
  static Map<Object?, Object?> between(
    Map<String, Object?> of,
    LookTime from,
    LookTime to,
  ) {
    final out = <String, Object?>{};
    final a = from.phase, b = to.phase;
    for (final MapEntry(:key, value: both) in _factors.entries) {
      final sun = _suns.contains(key) ? _rim(to) / _rim(from) : 1.0;
      double by(int i) => sun * _factorAt(both, i, b) / _factorAt(both, i, a);
      switch (of[key]) {
        case final num v:
          out[key] = v * by(0);
        case final List l when l.length == 3 && both.$1.length == 3:
          out[key] = [for (var i = 0; i < 3; i++) (l[i] as num) * by(i)];
      }
    }
    // A sky that the mood leaves as shipped has no colours of its own.
    if ((of['sky.share'] as num? ?? 0) > 0) {
      final share = math.min(1.0, LookTime.between(a, b) * 2);
      for (final MapEntry(:key, :value) in _set.entries) {
        final leg = b.floor(), next = value[(leg + 1) % 4];
        out[key] = mixed(of[key], mixed(value[leg], next, b - leg), share);
      }
    }
    final way = math.min(1.0, from.hoursTo(to) / _way), up = heightAt(to);
    final own = (of['light.sun_height'] as num? ?? 0).toDouble();
    out['light.sun_height'] = own > 0 ? _mix(own, up, way) : up;
    // The mood does not know the height of the scene's own sun.
    out['light.sun_share'] = own > 0 ? 1.0 : way;
    if (of['relight.toward'] case final List l) {
      out['relight.toward'] = lowered(l, from, to);
    }
    return sections(out);
  }

  /// The factor [i] of evening and night [both] at a phase. The morning has
  /// less of the evening's colour.
  static double _factorAt(
    (List<double>, List<double>) both,
    int i,
    double phase,
  ) {
    final evening = both.$1[i];
    final four = [1.0, evening, both.$2[i], math.pow(evening, 0.7).toDouble()];
    final leg = phase.floor(), t = phase - leg;
    // Along equal factors, as the eye sees light.
    return four[leg] * math.pow(four[(leg + 1) % 4] / four[leg], t);
  }

  /// Returns the direction [toward] the sun, right at the time [from], at the
  /// time [to] on the same side.
  static List<double> lowered(
    List<Object?> toward,
    LookTime from,
    LookTime to,
  ) {
    final [x, y, z] = [for (final v in toward) (v! as num).toDouble()];
    final flat = math.sqrt(x * x + z * z);
    final way = math.min(1.0, from.hoursTo(to) / _way);
    final h = _mix(math.atan2(y, flat), heightAt(to) * math.pi / 180, way);
    if (flat < 1e-6) return [math.cos(h), math.sin(h), 0];
    return [x / flat * math.cos(h), math.sin(h), z / flat * math.cos(h)];
  }

  /// The values that [frames] have at the phase [at] over the values [base] of
  /// a mood made for the phase [own]. A frame holds the values for its phase.
  /// They fade towards the next frame with the same value, the mood's own time
  /// or a full phase, whichever is nearest.
  static Map<Object?, Object?> framesAt(
    double at,
    double own,
    Map<String, Object?> base,
    List<(double, Map<String, Object?>)> frames,
  ) {
    double ahead(double from, double to) => (to - from) % 4;
    final out = <String, Object?>{};
    for (final key in {for (final (_, v) in frames) ...v.keys}) {
      final has = [
        for (final (p, v) in frames)
          if (v.containsKey(key)) (p, v[key]),
      ];
      Object? value = base[key];
      final parts = <(Object?, double)>[];
      for (final (p, v) in has) {
        final forward = ahead(p, at) <= 2;
        final d = forward ? ahead(p, at) : ahead(at, p);
        var reach = 1.0;
        for (final q in [own, for (final (q, _) in has) q]) {
          final r = forward ? ahead(p, q) : ahead(q, p);
          if (r > 0) reach = math.min(reach, r);
        }
        final w = d >= reach ? 0.0 : 1 - d / reach;
        if (w > 0) parts.add((v, w));
      }
      // At most one frame on each side reaches this phase. The second one
      // takes its share from the first as well.
      final last = parts.length > 1 ? parts.last.$2 : 0.0;
      for (final (i, (v, w)) in parts.indexed) {
        value = mixed(value, v, i == 0 ? w / (1 - last) : w);
      }
      if (parts.isNotEmpty) out[key] = value;
    }
    return sections(out);
  }

  /// A value between [a] and [b], or the nearer one for words and for a value
  /// that [a] lacks.
  static Object? mixed(Object? a, Object? b, double t) => switch ((a, b)) {
    _ when t >= 1 => b,
    (_, _) when t <= 0 => a,
    (final num a, final num b) => _mix(a.toDouble(), b.toDouble(), t),
    (final List a, final List b)
        when a.length == b.length && [...a, ...b].every((v) => v is num) =>
      [
        for (var i = 0; i < a.length; i++)
          _mix((a[i] as num).toDouble(), (b[i] as num).toDouble(), t),
      ],
    (null, _) => b,
    _ => t < 0.5 ? a : b,
  };

  static double _mix(double a, double b, double t) => a + (b - a) * t;

  /// The sections of the values [of] with the keys `section.name`.
  static Map<Object?, Object?> sections(Map<String, Object?> of) {
    final out = <Object?, Object?>{};
    for (final MapEntry(:key, :value) in of.entries) {
      final dot = key.indexOf('.');
      final own = out.putIfAbsent(
        key.substring(0, dot),
        () => <Object?, Object?>{},
      );
      (own! as Map<Object?, Object?>)[key.substring(dot + 1)] = value;
    }
    return out;
  }
}
