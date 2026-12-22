# Moods and bounce light of the Vibrant look: design

This design extends the [Vibrant Visuals design](2026-12-22-vibrant-visuals-design.md) with two parts. A mood sets the
light, the sky, the air, the water and the colours of a scene, as a biome does in Vibrant Visuals. Bounce light
computed on the GPU replaces Enlighten and the baked bounce light while the look is on. The original look keeps both.

"Inferred" marks a conclusion that no source or measurement states.

## The owner's decisions

- The bounce light of `prismarine_pbr` replaces Enlighten in the look.
- The mood of each scene can be set in general, like the biomes of Vibrant Visuals.
- The frames of the treasure room and of Stella's city still miss something of the real look.

## The gap

The comparison puts the two frames beside five frames of the real look in similar light.

| The real look | Ours today |
|---|---|
| One light ties the sky, the clouds, the air, the shade and the ground together. | The sky and the clouds keep the paint of the original game, whatever light falls on the blocks. |
| The sun is visible, has a wide warm halo and tints the clouds near it. | The sun and the sky never glow. |
| Shade is lifted and coloured, blue or violet by day. Black is rare. | The original grading and its vignette stay on top. They deepen black and give hard contrast. |
| Sunlit white stays below white and keeps its texture. | White blocks reach white. Each scene needs its own lower sun. |
| Distant things fade into the colour of the sky. | Stella's towers are as crisp as the llama in front of them. |
| Characters stand in the same light as the blocks. | Characters that no local light reaches keep the original shading. |
| Glass and water mirror the scene. | Water and glass mirror a computed sky only. |

Each row needs a control that the values of today lack. More tuning of the present values does not close the gap.

## Moods

### Files

```
mods/vibrant/look/
  materials.yml
  scenes.yml        the mood of each scene, with its own changes
  moods/
    clear_noon.yml
    golden_hour.yml
    lamp_night.yml
    deep_sea.yml
    ...
```

- A mood is one file with the sections below. A value that it leaves out comes from `moods/default.yml`.
- `scenes.yml` names the mood of a scene and can change single values: `adv_rivalTown: {mood: golden_hour}`.
- A scene without an entry takes the values of `moods/default.yml`, or the mood `baked_light` when its light is baked.
  A rule on the scene's own data comes later: a key light with a sky, its height and the choice of sun or moon on
  `obj_skydomeSoluna`.
- The groups of today's `scenes.yml` become moods.

### Sections

The names of the first version's sections stay: `light` for sun, shade and lamps, `fog` for the air, `shadow`, `bloom`
and `exposure`. The table groups the values by what they do.

| Section | Values |
|---|---|
| `sun` | strength, tint, halo of the disc, warmth of the clouds near it |
| `shade` | strength, colours from above, from the horizon and from the ground, the lift of black |
| `sky` | colours above and at the horizon with the share that they replace of the painted sky, brightness of the clouds |
| `air` | the present fog values and the distance at which things take the colour of the horizon |
| `water` | tint, depth, caustics |
| `lamps` | strength, tint, bloom |
| `bounce` | strength and saturation of the bounce light |
| `grade` | exposure, tone curve, contrast, saturation, the share of the original grading and of its vignette |

- Strengths are factors of the scene's own light by default. The artists' sun direction always stays.
- `grade` ends the rule that the scene's own grading is the base. Its share goes from 1 to 0 per mood. A tone curve
  with a soft shoulder takes its place, so sunlit white keeps its texture without a lower sun.
- An earlier curve of ours worked per channel and raised the saturation. It gave the odd colours that the owner
  rejected. The new one works on the brightness and lets very bright colours lose saturation.

### Change over time

- `Player.Mood(name, seconds)` in a mod's `player.lua` blends to another mood. Numbers blend linearly and colours in
  linear light.
- A scene can list moods by the time of a cutscene later. The first version has one mood per scene.
- A cut to another scene takes its mood at once.

### Mods of players

- A player's mod can hold `look/moods/*.yml` and a `look/scenes.yml`. A mood of the same name replaces ours and an
  entry of a scene adds its values to ours, in the order of the mods.
- A mistake keeps the last good values and names the file and the line on the mod's page.
- The developer page reads the files again on demand, so a mood can be tuned in the running game.

## Bounce light

### Role

With the look on, probes give a surface the light of the sky and of all bounces. They replace the lightmap, Enlighten
and the ambient colours of the scene. The sun, the lamps and the rigs of the characters stay direct lights. Enlighten's
solve does not run while the probes are on.

The option `Vibrant - Bounce Light` has the values off, medium and high. Off keeps today's sources.

### Probes in the scene

- `prismarine_pbr` traces rays through a grid of about two million cells and updates at most 8,192 probes. Its grid
  covers one scene with one cell size. A town would get cells wider than a block (inferred from the size of the sets).
- The volume becomes a set of nested boxes that are fixed in the scene. The outer box holds the whole set with coarse
  cells. Inner boxes with cells of a quarter of a block cover the places where the characters stand and walk.
- Boxes fixed in the scene keep their light across a cut of the camera. Boxes around the camera would show the light
  build up after each cut, and cutscenes cut every few seconds.
- The probes settle before the first frame of a scene, within the time of the loading. After that a fixed number
  updates each frame, first those whose light changed.
- Characters receive the light of the probes and give none back.

### Data

- The grid needs the triangles, the base colours and the emissive values of the sets. The look builds it in an isolate
  when a scene loads and keeps it in a cache beside the converted game. The faithful game folder does not change.
- The build takes about two seconds for Sponza. A cold scene starts with today's ambient light and blends over.
- The free memory decides on the inner boxes, as for our other caches.

### Lights

- A hit of a ray takes the light of our cascades, of the lights in our light grid and of the block lights.
- The tint of a window colours the sunlight behind it, from the same map as the window's shadow.
- `prismarine_pbr` reads its own sun map and at most 16 point lights today. It gets an interface for a host's lights
  and shadows and knows nothing of our scenes.

### Season One

The sets there hold most light in baked maps. The probes replace these maps together with a real sun. The trial in
`adv_forestTreehouse` of the first design stays the first step.

## Characters

Characters that no local light reaches take the look's shading as well. Their rig lights, the soft shadows on
themselves and their exposure stay. The faces are checked at close range in five cutscenes.

## Cost

The budget is 7.5 ms at p99 at 3840 × 2160 on the RTX 4060 Ti. Occlusion, reflections and probes together took about
1 ms at 1920 × 1080 in prismarine's own scenes. Tracing does not depend on the window's size. The step that applies the
probes to each pixel does. No number exists for our scenes yet.

## Order

| Step | Work | Check |
|---|---|---|
| M1 | Mood files, the rule for scenes without an entry, the tone curve and the share of the original grading | Stella's city and the treasure room beside the real frames |
| M2 | Sky colours, the sun's halo, the clouds, the colour of the distance | The same two and Beacon Town |
| M3 | Characters in the look's light | Five close shots |
| M4 | Moods of players' mods, `Player.Mood`, the guide | A mod that turns Beacon Town into evening |
| G1 | The interface in prismarine and the grid of one of our scenes | The debug view of the probes in the treehouse and in one scene with Enlighten |
| G2 | The probes light that scene, beside Enlighten | Side by side frames and the time on the RTX |
| G3 | Nested boxes, settling, cache | Beacon Town, cuts in a cutscene |
| G4 | All scenes of S2, then S1 with its new sun | Captures of the owner's list |

G2 decides on G3. If Enlighten looks better in its scenes, the look can feed it our block lights there and use the
probes in the other scenes.

## Checks

- With the look off, the plans stay equal byte for byte.
- The mood files are read in tests, which check every name and every scene file.
- No allocation per frame, also while two moods blend.
- Frames are compared beside the real ones before the owner sees them.
