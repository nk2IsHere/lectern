import 'dart:typed_data';

import 'package:prismarine_frame/prismarine_frame.dart' show programFormId;

/// A static feature of an effect: its values and the stages that declare
/// it.
typedef EffectStatic = ({
  String name,
  List<int> values,
  bool vertex,
  bool pixel,
});

/// An effect of the app's effects folder, mcsm_look_scene's
/// `shaders/effects/`. It has its vertex and pixel stages, its static
/// features, its specialized features with their constant ids and its
/// flags, each in the order of its declarations. A flag's bit is its index.
class EffectInfo {
  const EffectInfo(
    this.vertex,
    this.pixel, {
    this.statics = const [],
    this.constants = const [],
    this.flags = const [],
  });
  final String vertex, pixel;
  final List<EffectStatic> statics;
  final List<({String name, int id})> constants;
  final List<String> flags;
}

/// The program of a draw of an effect, with the ids of its two stages and
/// the specialization constants of its pipeline, null for an effect without
/// them.
class EffectProgram {
  EffectProgram(this.vertex, this.pixel, this.constants);
  final String vertex, pixel;
  final Float32List? constants;
}

/// The programs of [effect], each made once per combination of values.
class EffectForms {
  EffectForms(this.effect)
    : _widths = [
        for (final s in effect.statics)
          s.values.fold(1, (w, v) => v.bitLength > w ? v.bitLength : w),
        for (final _ in effect.constants) 4,
      ] {
    if (_widths.fold(0, (a, w) => a + w) > 63) {
      throw StateError(
        '${effect.vertex}: its features need more than 63 bits of a form '
        'key. Give EffectForms a wider key.',
      );
    }
  }
  final EffectInfo effect;

  /// The bits of the form key that each static, then each specialized
  /// feature takes, by its largest value.
  final List<int> _widths;
  final _made = <int, EffectProgram>{};

  /// Returns the program with the static features at [statics] and the
  /// specialized features at [specialized], each a value per feature in the
  /// order of the effect's declarations. A feature without a value is 0. A
  /// static feature's value is one of its declared values and a specialized
  /// one is below 16.
  EffectProgram program([
    List<int> statics = const [],
    List<int> specialized = const [],
  ]) {
    final n = effect.statics.length;
    var key = 0;
    for (var i = 0; i < _widths.length; i++) {
      final v = i < n
          ? (i < statics.length ? statics[i] : 0)
          : (i - n < specialized.length ? specialized[i - n] : 0);
      if (v < 0 || v >> _widths[i] != 0) {
        throw ArgumentError.value(v, 'value', 'outside the feature\'s bits');
      }
      key = key << _widths[i] | v;
    }
    return _made[key] ?? (_made[key] = _make(statics, specialized));
  }

  // alloc-cold: once per combination of values.
  EffectProgram _make(List<int> statics, List<int> specialized) {
    List<(String, int)> stage(bool Function(EffectStatic s) declares) => [
      for (final (i, s) in effect.statics.indexed)
        if (declares(s)) (s.name, i < statics.length ? statics[i] : 0),
    ];
    for (final v in [...statics, ...specialized]) {
      if (v < 0 || v > 15) throw ArgumentError.value(v, 'value', '0 to 15');
    }
    Float32List? constants;
    if (effect.constants.isNotEmpty) {
      var n = 0;
      for (final c in effect.constants) {
        if (c.id + 1 > n) n = c.id + 1;
      }
      constants = Float32List(n);
      for (final (i, c) in effect.constants.indexed) {
        constants[c.id] = i < specialized.length
            ? specialized[i].toDouble()
            : 0;
      }
    }
    return EffectProgram(
      programFormId(effect.vertex, stage((s) => s.vertex)),
      programFormId(effect.pixel, stage((s) => s.pixel)),
      constants,
    );
  }

  /// Returns the bit of the flag word for the flag [name].
  int flag(String name) {
    final i = effect.flags.indexOf(name);
    if (i < 0) throw ArgumentError.value(name, 'name', 'no such flag');
    return 1 << i;
  }
}
