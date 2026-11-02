import 'package:flutter_scene/build_hooks.dart';
import 'package:hooks/hooks.dart';

/// GLSL ES 3.00 for the GLES backend (Windows through ANGLE, Linux), as
/// flutter_scene compiles its engine shaders and the .fmat materials: a GL
/// program links only shaders of one language version, and the default
/// (1.00) fragments failed to link with flutter_scene's 3.00 vertex stages.
const int _gles = 300;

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
    // S1's glow chain (lib/src/post/glow.dart).
    await buildTargetShaderBundleJson(
      buildInput: input,
      buildOutput: output,
      manifestFileName: 'tt_glow.shaderbundle.json',
      glesLanguageVersion: _gles,
      includeDirectories: [input.packageRoot.resolve('shaders/')],
    );
    // The display-space decode (lib/src/post/display_space.dart).
    await buildTargetShaderBundleJson(
      buildInput: input,
      buildOutput: output,
      manifestFileName: 'tt_display.shaderbundle.json',
      glesLanguageVersion: _gles,
    );
    // S1's depth of field (lib/src/post/depth_of_field.dart).
    await buildTargetShaderBundleJson(
      buildInput: input,
      buildOutput: output,
      manifestFileName: 'tt_dof.shaderbundle.json',
      glesLanguageVersion: _gles,
      includeDirectories: [input.packageRoot.resolve('shaders/')],
    );
    // S1's FX_PostColor (lib/src/post/post_color.dart).
    await buildTargetShaderBundleJson(
      buildInput: input,
      buildOutput: output,
      manifestFileName: 'tt_post.shaderbundle.json',
      glesLanguageVersion: _gles,
    );
    // S1's SMAA (lib/src/post/smaa.dart).
    await buildTargetShaderBundleJson(
      buildInput: input,
      buildOutput: output,
      manifestFileName: 'tt_smaa.shaderbundle.json',
      glesLanguageVersion: _gles,
    );
    // The instanced TtMesh colour stages (perf3, lib/src/instancing/tt_mesh_instancing.dart;
    // shaders/generated/ from tool/gen_instanced_tt_mesh.dart).
    await buildTargetShaderBundleJson(
      buildInput: input,
      buildOutput: output,
      manifestFileName: 'tt_mesh_instanced.shaderbundle.json',
      glesLanguageVersion: _gles,
    );
    // S1's caster pass with its slope-scaled bias (lib/src/draw/materials.dart).
    await buildTargetShaderBundleJson(
      buildInput: input,
      buildOutput: output,
      manifestFileName: 'tt_shadow.shaderbundle.json',
      glesLanguageVersion: _gles,
      includeDirectories: [input.packageRoot.resolve('shaders/')],
    );
  });
}
