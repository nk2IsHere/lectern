// Property values as the look's key readers take them: a number, bool,
// colour, vector or Symbol, else the reader's default.
import 'package:vector_math/vector_math.dart';

double keyNum(Object? v, double fallback) => v is num ? v.toDouble() : fallback;
bool keyBool(Object? v, bool fallback) => v is bool ? v : fallback;
Vector4 keyColor(Object? v, Vector4 fallback) => v is List && v.length >= 3
    ? Vector4(
        (v[0] as num).toDouble(),
        (v[1] as num).toDouble(),
        (v[2] as num).toDouble(),
        v.length > 3 ? (v[3] as num).toDouble() : 1,
      )
    : fallback;
Vector2 keyVec2(Object? v, Vector2 fallback) => v is List && v.length >= 2
    ? Vector2((v[0] as num).toDouble(), (v[1] as num).toDouble())
    : fallback;
String? keySym(Object? v) => switch (v) {
  {r'$sym': final String s} => s,
  final String s => s,
  _ => null,
};
String? keyGroup(Object? v) => switch (keySym(v)) {
  final String s when s.isNotEmpty && s != '0000000000000000' => s,
  _ => null,
};
String? keySymName(Object? v) => switch (v) {
  {'name': final String n} => n,
  {r'$sym': final String h} => h,
  final String s => s,
  _ => null,
};

Vector3 keyVec3(Object? v, Vector3 fallback) => v is List && v.length >= 3
    ? Vector3(
        (v[0] as num).toDouble(),
        (v[1] as num).toDouble(),
        (v[2] as num).toDouble(),
      )
    : fallback;
