#version 460 core
#extension GL_EXT_samplerless_texture_functions : require
// vertex mesh/mesh_four_lights.vert
// The pixel stage of S1's block clouds when the faults of the original games are
// corrected. The game draws a cloud as the sides of a box whose alpha ends at 0
// at the top, which shows a flat sheet from above, a wedge from the side and
// hard ends everywhere. This stage takes the box as a body of mist. It steps
// along the view from the side of the box to its other end through the shape of
// the layer (mcsm_look's cloud_shape.dart). The colour is that of the shipped
// surface, a little darker towards the underside. It is multiplied by the alpha,
// as the blend of these scenes needs it. LOOK_SKY takes the colours of the sky of
// a build-time mod's look, which draws its clouds as solid blocks from below.
// static LOOK_SKY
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
// Mist has no sides. Its light is that of a side towards the camera, which the
// shipped surface takes in the place of the light of the vertices.
vec4 mistLight;
vec4 shippedLight() { return v_tt_light; }
#define v_tt_light mistLight
#define SURFACE_ALPHA 1
#define SURFACE_OCCLUSION 0
#include "bodies/four_lights_surface.glsl"
#undef v_tt_light
#if LOOK_SKY
#include "bodies/look_sky.glsl"

vec3 toScreen(vec3 light) { return pow(max(light, vec3(0.0)), vec3(1.0 / 2.2)); }
#endif

uniform CloudSlab {
  // the rows that take a place of the frame to the mesh
  vec4 toMesh[3];
  // xy the factors and zw the offsets that take the mesh's x and z to the shape
  vec4 map;
  // x the lowest solid side, y the range of the solid sides, z the largest
  // thickness, w the absorption of full density over one unit
  vec4 slab;
  // x 1 for boxes that stand up from their solid side and -1 for hanging ones, y
  // 1 for groups of small blocks, which keep their shipped form from the solid
  // side, z the longest way through the mist in units, w the metres of one unit
  vec4 box;
}
cloudSlab;

uniform texture2D cloud_shape;
uniform sampler s5;
#define cloud_shape_S s5

// The way along the layer of one step in units of the usual thickness and the
// most steps. The height within a step is exact, thus a view straight down
// through a cloud takes one.
const float STRIDE = 1.5;
const float MOST = 8.0;
// The metres in front of the camera in which a cloud fades in.
const float NEAR = 3.0;
const float NEAR_END = 45.0;

vec4 shapeAt(vec2 xz) {
  return textureLod(sampler2D(cloud_shape, cloud_shape_S), xz * cloudSlab.map.xy + cloudSlab.map.zw, 0.0);
}

// The mist below the height [high] of a column whose top is at [top], both in
// shares of its thickness. The mist is full up to the middle and thins out from
// there.
float column(float high, float top) {
  float full = 0.45 * top, thin = clamp(high, full, top) - full;
  return clamp(high, 0.0, full) + thin - thin * thin / (1.1 * top);
}

// The mist that the view meets in the box, its light times its alpha in x and its
// alpha in y. [away] is the way from the camera to the side of the box at [place].
vec2 softCloud(vec3 place, vec3 ray, float away) {
  vec4 at = vec4(place, 1.0);
  vec3 from = vec3(dot(cloudSlab.toMesh[0], at), dot(cloudSlab.toMesh[1], at), dot(cloudSlab.toMesh[2], at));
  vec3 along = vec3(dot(cloudSlab.toMesh[0].xyz, ray), dot(cloudSlab.toMesh[1].xyz, ray),
                    dot(cloudSlab.toMesh[2].xyz, ray)) * cloudSlab.box.w;
  float rise = along.y * cloudSlab.box.x;
  float high = (from.y - cloudSlab.slab.x - shapeAt(from.xz).b * cloudSlab.slab.y) * cloudSlab.box.x;
  float reach = rise < 0.0 ? high / max(-rise, 0.0001) : (cloudSlab.slab.z - high) / max(rise, 0.0001);
  reach = clamp(reach, 0.0, cloudSlab.box.z);
  float steps = ceil(clamp(12.0 / STRIDE * reach * length(along.xz) / cloudSlab.box.z, 1.0, MOST));
  float size = reach / steps, clear = 1.0, light = 0.0;
  bool inside = false;
  for (float i = 0.5; i < steps && clear > 0.02; i++) {
    float way = i * size;
    vec3 middle = from + along * way;
    vec4 shape = shapeAt(middle.xz);
    // The next cloud on the way is drawn by its own sides.
    if (inside && shape.r <= 0.0) break;
    inside = inside || shape.r > 0.0;
    float tall = max(shape.g * cloudSlab.slab.z, 0.01);
    float share = (middle.y - cloudSlab.slab.x - shape.b * cloudSlab.slab.y) * cloudSlab.box.x / tall;
    // The heights at both ends of the step. A level step has some height too, as
    // the difference below is divided by it.
    float span = max(abs(0.5 * size * rise) / tall, 0.01);
    // The top is lower where the cloud is thin.
    float top = 0.35 + 0.65 * shape.r;
    float dense = shape.r * (column(share + span, top) - column(share - span, top)) / (2.0 * span);
    dense *= smoothstep(NEAR, NEAR_END, away + way * cloudSlab.box.w);
    float stopped = clear * (1.0 - exp(-dense * cloudSlab.slab.w * size));
    light += stopped * mix(0.88, 1.02, clamp(share, 0.0, 1.0));
    clear -= stopped;
  }
  return vec2(light, 1.0 - clear);
}

void main() {
  PULL_MATERIAL_PARAMS(vPulledMaterial.x);
  vec3 place = GetWorldPosition(), ray = normalize(-v_viewvector);
  // A box counts once, from the side where the view enters it. The sides of a
  // solid one count as the game draws them, front and back.
  vec2 soft = dot(v_normal, ray) > 0.0 ? vec2(0.0) : softCloud(place, ray, length(v_viewvector));
#if LOOK_SKY
  vec3 at = TtFrame(place), eye = at + TtFrame(v_viewvector);
  float solid = skySolid(at, eye);
#else
  float up = dot(cloudSlab.toMesh[1].xyz, ray) * cloudSlab.box.w * cloudSlab.box.x;
  float solid = cloudSlab.box.y * smoothstep(0.03, 0.2, up);
#endif
  if (soft.y < 0.004 && solid <= 0.0) discard;
  mistLight = TtLit(TtFrame(place), TtFrame(-ray), vec3(1.0));
#if !LOOK_SKY
  mistLight = mix(mistLight, shippedLight(), solid);
#endif
  MaterialInputs shipped = InitMaterialInputs();
  Surface(shipped);
  float opacity = materialRow(M_LM).z;
#if LOOK_SKY
  // The light of such a sky comes from above.
  vec3 sky = mix(skyBlock.cloudShade.rgb, skyBlock.cloudSun.rgb, 0.5 - 0.5 * ray.y);
  vec3 colour = max(TtColorCorrect(toScreen(sky), mistLight.a) * materialRow(M_MISC).y, vec3(0.0));
  vec3 side = max(TtColorCorrect(toScreen(skyCloud(at, eye)), mistLight.a) * materialRow(M_MISC).y, vec3(0.0));
  vec4 box = vec4(side, 1.0) * opacity;
#else
  vec3 colour = shipped.base_color.rgb;
  vec4 box = vec4(colour, 1.0) * shipped.base_color.a;
#endif
  frag_color = mix(vec4(colour * soft.x, soft.y) * opacity, box, solid);
  if (frag_color.a < 0.004) discard;
  // The branch never runs. It keeps every input in the stage's interface, and
  // the block ViewInfo read where the colour of the shipped surface is not used.
  if (gl_FragCoord.x < -1.0) {
    frag_color.r += v_tt_light.x + v_tt_view.x + lightTexel(vec2(0.0)).x + auxTexel(vec2(0.0)).x + view_info.camera_forward.w;
  }
}
