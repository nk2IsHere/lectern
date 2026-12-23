#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex mesh/mesh_four_lights.vert
// The pixel stage of the sky's meshes in a scene of display values, which a
// build-time mod's look chooses in the place of mesh_four_lights. The dome has
// the look's sky by the direction of the view (bodies/look_sky.glsl) over a
// share of the shipped colour, the clouds are solid blocks in its light and the
// disc of the sun or the moon takes its colour. The look's member fog_params.z
// says which part it draws (mcsm_look's SkyPart). The colour is multiplied by
// the alpha, as the blend of these scenes needs it.
#include "bodies/scene/pulled_materials.glsl"
layout(location = 14) flat in uvec4 vPulledMaterial;
precision highp float;
precision highp int;
#include "bodies/scene/material_varyings.glsl"
#include "bodies/scene/material_inputs.glsl"

in vec4 v_tt_light;
in vec4 v_tt_view;

#include "bodies/four_lights_params.glsl"
#include "bodies/four_lights_textures.glsl"
#include "bodies/four_lights.glsl"
#define SURFACE_ALPHA 1
#define SURFACE_OCCLUSION 0
#include "bodies/four_lights_surface.glsl"
#include "bodies/look_sky.glsl"

const float DOME = 1.0;
const float CLOUDS = 2.0;

vec3 toScreen(vec3 light) { return pow(max(light, vec3(0.0)), vec3(1.0 / 2.2)); }

void main() {
  PULL_MATERIAL_PARAMS(vPulledMaterial.x);
  float part = material_params.fog_params.z;
  MaterialInputs shipped = InitMaterialInputs();
  Surface(shipped);
  vec4 colour = vec4(shipped.base_color.rgb, 1.0) * shipped.base_color.a;
  vec3 place = TtFrame(GetWorldPosition()), view = normalize(TtFrame(-v_viewvector));
  vec3 sky = vec3(0.0);
  float share = 0.0;
  if (part == DOME) {
    share = skyBlock.horizon.w;
    vec4 square = skySquare(view);
    sky = toScreen(mix(skyOf(view) * skyGrain(gl_FragCoord.xy), square.rgb, square.a));
  } else if (part == CLOUDS) {
    share = 1.0;
    vec3 eye = place + TtFrame(v_viewvector);
    sky = toScreen(skyCloud(place, eye));
    colour.a = mix(shipped.base_color.a, material_params.lm.z, skySolid(place, eye));
    if (colour.a < 0.01) discard;
  } else {
    if (skyBlock.cloudShade.w > 0.0) discard;
    colour.rgb *= toScreen(skyBlock.square.rgb);
  }
  if (share > 0.0) {
    sky = max(TtColorCorrect(sky, v_tt_light.a) * material_params.misc.y, vec3(0.0));
    if (part == CLOUDS) colour = vec4(sky, 1.0) * colour.a;
    else colour = mix(colour, vec4(sky, 1.0), share);
  }
  frag_color = colour;
  // The branch never runs. It keeps every input in the stage's interface.
  if (gl_FragCoord.x < -1.0) frag_color.r += v_tt_view.x + lightTexel(vec2(0.0)).x + auxTexel(vec2(0.0)).x;
}
