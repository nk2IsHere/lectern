// Compares, for every material of a slice, the values that the builder
// takes from a material's glTF description (LookMaterial) with the ones it
// takes from the compiled record and the property chain. Run as
// `dart run compare.dart <slice>`.
import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';

void main(List<String> args) {
  final dir = args[0];
  final assets = SliceAssets(dir);
  final sm = SliceMaterials(dir);
  var n = 0, without = 0;
  final differ = <String, int>{};
  final examples = <String, String>{};
  void check(String where, SliceMaterial? m) {
    if (m == null || m.compiled.slots[0] == null) return;
    n++;
    final look = m.look;
    if (look == null) {
      without++;
      return;
    }
    final slot = m.compiled.slots[0]!;
    final c = m.chain;
    void same(String what, Object? a, Object? b) {
      if (a == b) return;
      differ[what] = (differ[what] ?? 0) + 1;
      examples.putIfAbsent(what, () => '$where: look $a, record $b');
    }

    same('blendMode', look.blendMode, keyEnum(c, 'Material - Blend Mode', 0));
    same(
      'legacyBlend',
      look.runtimeOf('blend') != null,
      m.compiled.legacyBlend != null,
    );
    same(
      'doubleSided',
      look.doubleSided,
      keyBool(c, 'Material - Double Sided', false),
    );
    same(
      'lightModel',
      look.lightModel,
      keyEnum(c, 'Material - Light Model', 3).clamp(0, 11),
    );
    same(
      'rimLight',
      look.rimLight,
      keyBool(c, 'Material - Light Rim Enable', false),
    );
    same('glows', look.glows, slot.glows);
    same('visible', look.visible, c('Material - Visible') != false);
    same(
      'castsShadow',
      look.castsShadow,
      c('Material - Shadow Cast Enable') != false,
    );
    String? rt(String name) => m.compiled.runtime[symbolConcat('0' * 16, name)];
    same(
      'visibleRuntime',
      look.runtimeOf('visible') != null,
      rt('Material - Visible') != null,
    );
    same(
      'castRuntime',
      look.runtimeOf('shadowCast') != null,
      rt('Material - Shadow Cast Enable') != null,
    );
  }

  for (final file in sm.files()) {
    if (file.endsWith('.d3dmesh')) {
      final stem = file.substring(0, file.length - 8);
      final handles = assets.materialHandles(stem);
      if (handles == null) continue;
      for (var i = 0; i < handles.length; i++) {
        check('$stem#$i', assets.materialOf(stem, handles, i));
      }
    } else if (file.endsWith('.prop')) {
      check(file, assets.propMaterial(file));
    }
  }
  print('materials $n, without a description $without');
  for (final MapEntry(:key, :value) in differ.entries) {
    print('$key: $value differ, e.g. ${examples[key]}');
  }
  exit(0);
}
