import 'package:flutter_scene/build_hooks.dart';
import 'package:hooks/hooks.dart';

void main(List<String> args) async {
  await build(args, (input, output) async {
// flutter_scene:init:start
    // Import .glb and .fscene sources under assets/, loadable by source path
    // with loadScene (and hot-reloadable). A no-op when there are no scenes.
    buildScenes(buildInput: input, buildOutput: output);
    // Compile .fmat materials under assets/, loadable by source path with
    // loadFmatMaterial (and hot-reloadable). A no-op when there are none.
    await buildMaterials(buildInput: input, buildOutput: output);
// flutter_scene:init:end
    // S1's glow chain (lib/src/glow.dart).
    await buildTargetShaderBundleJson(
      buildInput: input,
      buildOutput: output,
      manifestFileName: 'tt_glow.shaderbundle.json',
      includeDirectories: [input.packageRoot.resolve('shaders/')],
    );
    // The display-space decode (lib/src/display_space.dart).
    await buildTargetShaderBundleJson(
      buildInput: input,
      buildOutput: output,
      manifestFileName: 'tt_display.shaderbundle.json',
    );
    // S1's FX_PostColor (lib/src/post_color.dart).
    await buildTargetShaderBundleJson(
      buildInput: input,
      buildOutput: output,
      manifestFileName: 'tt_post.shaderbundle.json',
    );
    // S1's caster pass with its slope-scaled bias (lib/src/materials.dart).
    await buildTargetShaderBundleJson(
      buildInput: input,
      buildOutput: output,
      manifestFileName: 'tt_shadow.shaderbundle.json',
    );
  });
}
