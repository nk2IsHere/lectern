@Tags(['slicedata'])
library;

import 'dart:io';

import 'package:mcsm_look/mcsm_look.dart';
import 'package:mcsm_paths/mcsm_paths.dart';
import 'package:test/test.dart';

/// A material a mesh names by its prop takes its base materials' runtime
/// names, as an embedded one does (formats/s2/materials.md "Runtime
/// properties").
void main() {
  final ep204 =
      Platform.environment['MCSM_S2_EP204_SLICE'] ??
      convertedSlice('ep204_male', season: 's2');
  test(
    "the Admin's change of rig reads its brightness through "
    "material_fx_adminTransition's runtime name",
    () {
      // fx_adminTransition.chore keys 1b07e61e8a1be71c on the agent; the
      // exe's BufferMaterialMain takes it for 2a2544fc43ef4221 (0.9344 at
      // Ep204's recap, cs_notAsTheySeem_1 2.783 s, where the prop holds 0).
      final assets = SliceAssets(ep204);
      final handles = assets.materialHandles('skM1_adminTransition_head')!;
      final runtimes = [
        for (var i = 0; i < handles.length; i++)
          assets
              .materialOf('skM1_adminTransition_head', handles, i)
              ?.compiled
              .runtime['2a2544fc43ef4221'],
      ];
      expect(runtimes, contains('1b07e61e8a1be71c'));
    },
    skip: (overlayGameFile(ep204, 'manifest.json') != null)
        ? false
        : 'no Ep204 slice at $ep204',
  );
}
