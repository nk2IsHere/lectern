// S1 blends in display space (research/2026-10-13/REPORT-crack-alpha.md):
// GameApp.exe runs with "Gamma Correct" false, so its
// back buffer holds gamma values and every blend (SrcAlpha/InvSrcAlpha for
// mode 1, additive) mixes them [EXE 0x4f67a0, 0x98793f–0x9879dc]. The Tt
// materials therefore write gamma-space colour into flutter_scene's scene
// buffer, and one pass decodes it to linear before tone mapping, so the
// resolve's sRGB encode gives back the gamma bytes (opaque pixels round-trip
// exactly; blends match D3D9's).
import 'package:flutter_scene/gpu.dart' as bundles;
import 'package:flutter_scene/scene.dart';
// The shader library loader (0.24.3 is pinned).
// ignore: implementation_imports
import 'package:flutter_scene/src/gpu/gpu.dart' as gpu;

gpu.Shader? _decode;

/// Loads the decode shader (once); [applyTtLook] needs it.
Future<void> loadTtLook() async => _decode ??= await _load();

/// [loadTtLook], then [applyTtLook].
Future<void> installTtLook(Scene scene) async {
  await loadTtLook();
  applyTtLook(scene);
}

/// Sets [scene] up for S1's look: linear tone mapping at exposure 1, no
/// environment, and the display-space decode before tone mapping. Every
/// scene drawn with the Tt materials needs it.
void applyTtLook(Scene scene) {
  final shader = _decode;
  if (shader == null) throw StateError('applyTtLook before loadTtLook');
  scene
    ..toneMapping = ToneMappingMode.linear
    ..exposure = 1
    ..environment = EnvironmentMap.empty();
  final effects = scene.postProcess.customEffects;
  if (effects.any((e) => e is TtDisplayDecode)) return;
  effects.insert(0, TtDisplayDecode._(shader));
}

Future<gpu.Shader> _load() async {
  final lib = await gpu.loadShaderLibraryAsync(
    await bundles.resolveShaderBundleKey(
      'tt_display',
      package: 'mcsm_look_scene',
    ),
  );
  final s = lib?['TtDisplayDecodeFragment'];
  if (s == null) throw StateError('installTtLook: no tt_display shader bundle');
  return s;
}

/// The display-space → linear decode (`shaders/tt_display_decode.frag`).
class TtDisplayDecode extends PostEffect {
  TtDisplayDecode._(gpu.Shader shader)
    : super(fragmentShader: shader, insertion: PostInsertion.beforeTonemap);
}
