# flutter_scene's GLSL in S1's effects

These are files of flutter_scene 0.24.3 that S1's mesh effects (`mesh/mesh_four_lights`, `mesh/outline_hull` and the
stages that pair with their vertex stage) include, with its licence in [LICENSE](LICENSE). `unskinned_body.glsl` and
`skinned_body.glsl` read their inputs in pulled form through `pulled_vertex.glsl` and `pulled_rows.glsl`, which are
ours. `post/fxaa.frag` and `post/scene_resolve.frag` are flutter_scene's FXAA and resolve programs, the resolve with the
display tone mapping of the old look. A change to a file changes the frames of S1.
