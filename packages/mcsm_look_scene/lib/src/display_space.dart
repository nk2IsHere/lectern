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

import 'post_color.dart';

gpu.Shader? _decode, _post;

/// Loads the decode and post-colour shaders (once); [applyTtLook] needs
/// them.
Future<void> loadTtLook() async {
  _decode ??= await _load('tt_display', 'TtDisplayDecodeFragment');
  _post ??= await _load('tt_post', 'TtPostColorFragment');
}

/// [loadTtLook], then [applyTtLook].
Future<void> installTtLook(Scene scene) async {
  await loadTtLook();
  applyTtLook(scene);
}

/// Whether the resolve writes the scene buffer's display-space colour as it
/// is (flutter_scene P16's `ToneMappingMode.display`: clamped, no sRGB
/// encode), as the exe's back buffer holds it (D3D9 with Gamma Correct
/// off). Off: a full-window pass decodes it to linear and the resolve
/// encodes it back (a pass per scene, and the RGBA16F linear values round
/// some bytes a level off).
bool displayPassthrough = true;

/// Sets [scene] up for S1's look: exposure 1, no environment, the scene
/// buffer's display-space colour resolved as it is ([displayPassthrough]),
/// and the (disabled) FX_PostColor pass after tone mapping, which
/// `LookBinding` drives. Every scene drawn with the Tt materials needs it.
void applyTtLook(Scene scene) {
  final shader = _decode, post = _post;
  if (shader == null || post == null) {
    throw StateError('applyTtLook before loadTtLook');
  }
  scene
    ..toneMapping = displayPassthrough
        ? ToneMappingMode.display
        : ToneMappingMode.linear
    ..exposure = 1
    ..environment = EnvironmentMap.empty();
  final effects = scene.postProcess.customEffects;
  if (!displayPassthrough && !effects.any((e) => e is TtDisplayDecode)) {
    effects.insert(0, TtDisplayDecode._(shader));
  }
  if (!effects.any((e) => e is TtPostColor)) effects.add(TtPostColor(post));
}

/// The scene's FX_PostColor pass ([applyTtLook] adds it).
TtPostColor? ttPostColorOf(Scene scene) {
  for (final e in scene.postProcess.customEffects) {
    if (e is TtPostColor) return e;
  }
  return null;
}

Future<gpu.Shader> _load(String bundle, String name) async {
  final lib = await gpu.loadShaderLibraryAsync(
    await bundles.resolveShaderBundleKey(bundle, package: 'mcsm_look_scene'),
  );
  final s = lib?[name];
  if (s == null) throw StateError('installTtLook: no $bundle shader bundle');
  return s;
}

/// The display-space → linear decode (`shaders/tt_display_decode.frag`).
class TtDisplayDecode extends PostEffect {
  TtDisplayDecode._(gpu.Shader shader)
    : super(fragmentShader: shader, insertion: PostInsertion.beforeTonemap);
}
