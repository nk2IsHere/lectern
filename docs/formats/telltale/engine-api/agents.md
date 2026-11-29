# Agents, transforms and screen picking

The engine's Agent and Node objects, the Lua calls that create, destroy, duplicate and move agents, the transform and vector maths behind them, and how the exe projects agents to the screen and picks them.

## Agents [EXE 0x77b740, 0x77cc10, 0x788360, 0x74f560]

### Agent and Node layout [EXE 0x6b1c80, 0x4edb90]

- An Agent (vtable 0xc3866c) keeps its name as an MSVC string at +0x28, inline below 16 characters, with its size at +0x38 and its capacity at +0x3c.
  Its Node pointer is at +0x50.
  [ORACLE ep102 adv_theNetherTransition]
- A Node keeps its flags at +0x18 (bit 0: the global transform is current), the local rotation and translation at +0x1c / +0x2c, the global ones at +0x3c / +0x4c, and its parent at +0x64.
- Skeleton bones are Nodes in the same chain.
  An agent attached to a bone (`obj_bowA` on Jesse's right hand) has the bone as its parent, up through the arm and spine to the root bone, then the agent's own node.
  [ORACLE ep102 Ghast Fight w/Axel]
- Globals are refreshed only when something reads them, so a hidden agent's chain goes stale.
  The locals hold the evaluated pose every frame.

### The Ep102 ranged bow [ORACLE ep102 Ghast Fight w/Axel]

The Lua `ChorePlay` names below come from the resolved handle's symbol, read at 0x76bd8f. [EXE 0x76bd8f]

- The weapon swap plays `ui_combat_weaponSwapMouse_swap`, `skM1_jesse_combatReachWeaponMaster`, then `combatDrawWeaponMaster`.
- The ranged idle holds `obj_bowA` at world q (−0.0708, −0.9965, −0.0399, −0.0204), the pose of `combatIdleBow`.
- A held click plays `skM1_jesse_combatDrawBow`, with FireDrawBow from 0.618 of its 1.1 s.
  The bow dips to y 1.099, rises to its drawn pose in about 0.19 s, then holds there (end pause) at (−12.6456, 1.4091, 1.4168), q (−0.0471, −0.9970, −0.0550, 0.0256), with Jesse's node at (−12.3079, 0.0200, 2.2900), yaw q (0, −1, 0, 0.0015).
- Release plays `combatFireBow` and the idle at once.
- The Ghast holds (−12.414268, 6.820585, −8.467342), q (−0.1324, 0.0039, −0.0005, −0.9912).
- Nothing turns the bow toward the ghast, which stands about 27° above it.
  The draw is the same canned pose whatever the target.
  The only aim is Jesse's yaw, set through CombatJesse.lua's rotation node. [LOCAL CombatJesse.lua]

### A released transient attach snaps to the fallback's placement [EXE 0x4ebfa0]

- The trigger is a chore's transient "Scene: Location Info" that attached an agent elsewhere: it leaves E when its last controller goes, and the fallback (R, else the scene file's value) attaches elsewhere.
- The Location Info callback 0x4ebfa0 takes the agent as `this` and the LocationInfo as its argument; the node is `agent+0x50`, its parent `node+0x64`, its local q at `node+0x1c` and its local t at `node+0x2c`.
- The callback runs in the same flush as the removal, with the fallback value.
  It re-parents the node and sets its local transform to the fallback's `mInitialLocalTransform`.
  No world transform is kept.
  [ORACLE ep102 adv_theNetherTransition]
- `obj_medallionOrder`, attached to Jesse and released 11.8 s later, goes back under `group_Nether` at its scene file placement, local t (−17.3496, −2.3732, 1.9146).
  [ORACLE ep102 adv_theNetherTransition]
- Axel, attached to the `obj_mineCart3` root four times, goes back to `group_Nether` at his scene placement (−3.0134, −3.5255, 2.8474) on each release.
  A second callback with the same fallback follows 3 ticks later; it is a no-op (same parent, same transform).
  [ORACLE ep102 adv_theNetherTransition]
- Once a persistent write has changed R's Location Info, the release snaps to that value instead.
  [ORACLE ep102 adv_theNetherTransition]

### Agents with a Mover stay at the snap [ORACLE ep101 env_wilderness_cs_firstHit_1]

- `env_wilderness_cs_firstHit_1` attaches Jesse and Zombie01 to `obj_Zombie01_combatAnchor` (keys (15.142, −1.361, 0.748) and its negation).
- When the cut ends, both Location Info callbacks run in the same tick with the fallback: each node goes to the root at its fallback local transform.
  Jesse goes from (−0.097, 0, 1.561) under the anchor to the root at (199.960, 0.003, 6.594), q (0, −0.837, 0, 0.547), about 0.5 m and 2° of heading from where he stood.
- The fallback is R's value whenever something earlier wrote R's Location Info, not the scene file's (`adv_wilderness.scene` places Jesse at (104.76, 0.03, 25.15) and Zombie01 at (151.52, −0.96, 21.76)).
- After the snap neither node moves: no Mover pull, no chore and no Lua act on it.
  Jesse holds the snap until the next cut re-attaches him to the anchor 6.7 s later; Zombie01 holds (0, 0, 1.520) at the root for 12 s.
  [ORACLE ep101 env_wilderness_cs_firstHit_1]
- After the second cut's release, 2–4 ticks later both nodes are moved without a Location Info callback (Jesse to (194.821, 0, 0.313), Zombie01 to (198.283, 0, 1.596)), then they walk in combat movement.
  What moves them in that step (combat Lua or ChoredMovement) is not identified. [INF]
- The rule is: snap to the fallback and hold.
  The zombie standing in front of Jesse in footage comes from a later placement, not from a kept world transform.

### AgentCreate [EXE 0x4953f0]

- `AgentCreate(name, prop [, pos [, rotDeg [, scene [, hidden [, transient]]]]])` sets the agent up synchronously: init, the agent-setup callbacks (main pcalls), the Location Info attach, then a full property flush, so key callbacks run as nested threads before it returns.
- The optional arguments count only with 3–7 arguments.
  Position and rotation are read only from Vector3 userdata, the rotation in degrees.
  The scene defaults to `SceneGetBottomScene()`, also for an explicit nil.
  "Scene: Transient" defaults to true.
- A name already live in that scene returns the existing agent.
- With the prop's flag 0x2 the agent gets the prop's parents instead of the prop.
- In an inactive scene the agent stays pending until the scene activates.
- A prop inheriting `module_light.prop` makes a light agent: it lights the render objects of its `Light Groups` like a scene light.
  The exe appends lights to its light list in creation order. [EXE 0x4953f0]
- The only such create in shipped Lua is ReticleSelection.lua's `AgentCreate("light_ui_dots", "ui_dotLight", nil, nil, AgentGetScene(agent))`, run when an agent with `useable` is set up and no `light_ui_dots` exists. [LOCAL ReticleSelection.lua]
- `ui_dotLight.prop` is a Local Ambient Light (type 2, white, intensity 1) in group `1515bedf65ff1223`, the group that `ui_dot.prop` maps `ui_dot.d3dtx` and `ui_dot_touch.d3dtx` to. [LOCAL ui_dotLight.prop]
  So the hint dots (black outline, white ring and centre) draw lit at full white whatever the scene's lighting.
- The light and rig creates in LightComposerCharacter.lua and LightComposerCommon.lua run only in tool builds. [LOCAL]
- A prop with a `Skeleton File` gives the created agent that skeleton, so its skinned meshes are posed and its clips play: S2's in-world QTE arrows (QuickTimeEvent_UI.lua's `QTE_UI_Init` makes `ui_quicktimeEventInWorld_arrow*` from `ui_quicktimeEvent_arrowCurved.prop`, skinned to `ui_quicktimeEvent_arrow.skl` and bent by `ui_quicktimeEvent_arrowCurvedX/Z.anm`) draw over Jesse's arm at the night treasure room's armour QTEs. [ORACLE2 ep201 Order Hall Treasure Room, env_orderHallTreasureRoom_amb_putOnArmor_1: `$MCSM_DATA/evidence/rest/oracle/oh` f008595, f008640] A port snapshot keeps the agent's skeleton with its entry; snapshots written before that restore it without one.

### AgentDestroy and destroy callbacks

- `AgentDestroy` is deferred to the next frame's processor (step 5) and deletes the AgentInfo too.
- A scene close destroys every agent and deletes the AgentInfos whose "Scene: Transient" is true.
- Destroy callbacks (`AgentAddOnDestroyCallback`: functions only, no dedupe) run as new threads with the still-valid table; then `__ScriptObject` and `mProps` are set to nil.
- `AgentDestroy` (0x496c70) queues the agent unless it is already queued. [EXE 0x496c70]
- `Agent::Destroy` (0x4ee7e0) runs the destroy callbacks with the live table, then the table loses `__ScriptObject` and `mProps`. [EXE 0x4ee7e0]
- A scene close is `Scene_Close` (0x49bb10): every agent destroyed, the transient AgentInfos dropped, then the property flush. [EXE 0x49bb10]

### AgentDuplicate [EXE 0x77c5b0, 0x4a4790]

- `AgentDuplicate(newName, src [, children, keepParent, sceneProps, allClassProps, template [, scene [, renamer]]])` goes through 0x77c5b0 to 0x4a4790.
- The name is the given one, else the renamer's, else `<src>_<n>`.
- keepParent works only within src's scene: the copy gets the same parent agent and node, and src's local transform.
- sceneProps copies src's own scene keys, then sets "Scene: Transient" to true.
- Without allClassProps only the first class prop is kept.
- children duplicates the agents under src's root and attaches them under the copy.
- The result is nil when src is missing, when the target scene is inactive (unlike `AgentCreate`) or when the name is live anywhere.
- With children, the agents attached at src's root are duplicated newest first (0x4a55f1). [EXE 0x4a55f1]
- A default name is made unique by a number appended to `<base>_<src>` (0x497ea0). [EXE 0x497ea0]
- The class props kept are src's scene-prop parents without flag 0x10000, ordered by unsigned Symbol (0x430fc0). [EXE 0x430fc0]
- The copy's Location Info is read back and rewritten (0x4a53e3–0x4a54ed): with a parent node, attached to the new parent at that node's Symbol; without, unattached; the transform is kept. [EXE 0x4a53e3–0x4a54ed]
- The copy's `Scene: Location Info` is rewritten to its new parent, so S1's menus place cloned buttons through it, not through the template's parent. [EXE 0x4a53e3]

### Other agent calls

- `AgentGetAttachments(a)` returns a table, empty without attachments. [EXE 0x77f310]
- Agent names are unique per scene, not globally: the pause menu's `ui_header` and `ui_headerBig` scenes share agent names.
- `IsScriptObject(x)` is the scripts' liveness test: false for a destroyed agent, true for a dead controller's table.
- `AgentIsValid` returns true or nil.
- `SceneFind` returns nil for a missing scene.
- `SceneGetAgentNames` is sorted.
- `AgentRotateToLocal(a, v)` returns conj(world rotation) · v; DirectControl.lua turns the move direction with it. [EXE 0x7874b0]
- `AgentGetAttachments(a)` walks breadth-first from the agent's node: a node the agent owns (its bones) is descended, a node another agent owns is collected and not descended; the result is a 1-based table in walk and child order, nil only without an agent. [EXE 0x77f1e0]

## Transforms and math [EXE]

- A node has a local position and quaternion.
  World position = parent.pos + rotate(parent.q, local.pos); world rotation = parent.q ⊗ local.q.
- Setters write the node at once; getters refresh the world cache.
- `AgentGetRot` and `AgentSetRot` are local, `AgentGetWorldRot` and `AgentSetWorldRot` world.
- `AgentGetForwardVec` and `AgentGetRightVec` use the local rotation.
- Children are listed newest first.
- Attachments go through the runtime set's "Scene: Location Info", whose callback re-parents the node synchronously; a chore's attachment writes it too.
- `SetEuler(X, Y, Z)` = qY ⊗ qZ ⊗ qX, with the products in double, then normalised.
- `GetEuler` tests the singularity at 0.499 and returns attitude +π/2 at both poles.
- Degrees convert by ×57.2957763671875 and radians by ×0.0174532924.
- `Quaternion(vec)` is a look rotation, `Quaternion(axis, angle)` takes radians, and `Quaternion(x, y, z, w)` truncates its arguments to integers.
- `MathRotateAroundAxis`, `AgentIncRot` and `AgentIncYRot` take degrees.
- Vectors are float32 with the exe's operation order: dot = (y·y′ + x·x′) + z·z′.
- The epsilon rule `n² − 1e-20 < 0` gives length 1.
- In-place functions mutate only Vector3 userdata; a table or string argument becomes a temporary.
- `VectorNormalize(v, nil)` gives zero.
- `VectorGetYawDelta` is in radians.
- `LuaToVector3` takes a Vector3 userdata, a string or number parsed as "x,y,z", or a table's x, y, z (missing ones 0); anything else is no vector, and the callers use the origin. [EXE 0x518100, 0x5158a0]
- `LuaToQuaternion` takes a table's x, y, z, w (missing ones 0, not normalised) or a string "x,y,z,w"; anything else is no quaternion, and the callers use the identity. [EXE 0x5153e0]
- The world transform is composed at 0x4866c0. [EXE 0x4866c0]
- `Node::AttachTo` (0x6b1ff0) takes a node out of its old parent's child list and puts it at the head of the new one's (0x6b23d9), so children are newest first. [EXE 0x6b1ff0, 0x6b23d9]
- The degree and radian factors are the float32 constants at 0xc4aa00 (57.2957763671875) and 0xc33c6c (0.0174532924). [EXE 0xc4aa00, 0xc33c6c]
- `rotate(q, v)` is `t = 2·(q.xyz × v)`, `v + q.w·t + q.xyz × t`, with q not normalised; `SetEuler` is 0x675c90 and `GetEuler` 0x676030. [EXE 0x675a00, 0x675c90, 0x676030]

## Screen, picking and the Selectable box [EXE 0x5f8430, 0x786920, 0x785450]

### Screen projection

- Screen and logical coordinates are one normalised 0..1 render-area space with a top-left origin.
- WorldToScreen: v = conj(camQ)·(p − camPos); x = (W/2 − v.x·f/v.z)/W, y = (H/2 − v.y·f/v.z)/H, z = v.z, with f = (H/2)/tan(½ · FOV · FOV scale · 0.75π/180).
- `CameraGetScreenPosFromWorldPos` (0x7724d0) is this projection; ForestStage's reticle occlusion test uses it. [EXE 0x7724d0]
- No agent gives nil; an agent whose scene has no camera gives (0, 0, 0).
- `AgentGetPixelScale(a)` = 0.2 · z · tan(½ · FOV · FOV scale · 0.75π/180 · aspect), with z the agent's camera-space depth and aspect the camera's "Aspect Ratio" when > 0, else W/H. [EXE 0x5f9380]
  It is 1 without an agent or camera.
- `AgentSetWorldPosFromLogicalScreenPos(a, pos [, depth [, camAgent]])` [EXE 0x77fc40, 0x5f8b20] and `AgentSetWorldPosFromScreenPos(a, pos [, depth])` (the scene camera) [EXE 0x781b50] invert the projection at the view depth and write the node at once.
  A depth below 0.001 means the agent's own depth; the depth is at least the near clip.

### The Selectable box

- The Selectable component (MCD 0x6d5800) keeps the box's min at +0x10 and its max at +0x1c.
- The box comes from module_selectable's "Extents Min" and "Extents Max". [INF]
- `AgentGetSelectionCenter(a [, world])` = (max + min) · 0.5.
  It is placed in the world (rotation and translation, no scale) only when there are exactly 2 arguments and the second is truthy.
  No box gives nil.
- The box follows a write of `Extents Min` or `Extents Max` only when the key callbacks run: written and read in one
  Lua call, `AgentGetSelectionCenter` answers the old box, and after `WaitForCallbacks` or a frame the new one.
  [ORACLE2 ep201 Treasure Room Intro, the settings menu's legend button; `$MCSM_DATA/evidence/exechk/oracle/selcenter.log`]
  LegendButton.lua's Resize sets the button's extents and then places it by its selection centre in the same call.
  Over the pause menu the settings menu's Previous Menu button is therefore centred by its scene props' extents,
  (0, −0.28) to (0.55, 0.28), and stands 0.275 left of the menu's centre (`legend.log` there).
- `AgentGetCorner(a, n)`: bit 0 set picks min.x, else max.x; bit 1 picks y and bit 2 picks z the same way.
  No box gives (0, 0, 0).
- `AgentGetSelectionScreenPos` projects the world centre, else the agent's position.
- `AgentIsOnScreen` tests the box against the camera frustum; no agent, camera or box gives false.
- `AgentDistanceToScreenPos` is the least 2D distance to the 12 projected edges; +inf without an agent, camera or box.
- `AgentCollide` is a sphere reject, then an oriented-box separating-axis test.
- `AgentContaining(a, b)` tests b's box inside a's. [INF]
- `AgentDistanceToScreenPos` is bound at 0x785b30, `AgentCollide` at 0x77d3d0 and `AgentContaining` at 0x77d8a0; the last two take both boxes in their agents' world transforms and give false when either agent or box is missing. [EXE 0x785b30, 0x77d3d0, 0x77d8a0]

### AgentDistanceToAgent [EXE 0x7856e0, 0x5225a0]

- Both arguments go through the usual agent lookup (0x5225a0); either missing gives 0.
- Otherwise each agent's node world transform is brought up to date (the dirty flag at node+0x18 bit 0; parent world ∘ local, written to +0x3c / +0x4c).
- The result is `sqrtss((dy² + dx²) + dz²)` of a's world position minus b's, in float32, with no Selectable box and no pivot node.
- Ep102 and Ep103's CombatCreeperAI.lua uses it for the creeper's react and blast range. [LOCAL CombatCreeperAI.lua]

### Picking [EXE 0x81a560, 0x81ca60, 0x81a520, 0x81a540]

- `AgentAtScreenPos` takes pixels, `trunc(W·x)`; `AgentAtLogicalScreenPos` takes floats.
  Both are selectable-only by default and take an optional scene filter.
- Picking walks the global Selectable list `[0xdd5740]`, not render objects.
- The list is partitioned with selectables first, and a selectable-only pick stops at the first non-selectable.
- Hidden agents and hidden scenes are skipped.
- The highest scene priority wins (starting from −10000), then the nearest hit.
- The box is "Extents Min/Max" (key callbacks 0x81a520 / 0x81a540), with `max = max(max, min + 0.001)` per axis.
- `SceneGetSelectableAgents` lists newest first.
- `SceneGetSelectableAgents` lists the scene's "Game Selectable" agents in the Selectable list's order; its in-camera variant also requires them visible and inside the frustum, and lists none without a camera. [EXE 0x73e230, 0x73e9d0]
- `IsAgentAtLogicalScreenPos(agent, pos)` is the agent's own hit test at pos through its scene's camera. [EXE 0x77cee0]
- `RulesAddAgentSelectionFilter` is a no-op in the retail exe. [EXE 0x728920]
- The engine's pick under the cursor returns the frontmost selectable box at that point. [EXE 0x654f10]

### Verb icons and hint dots

- On PC an object is used by clicking its verb icon (`ui_reticle_icon1..4`), not the object.
  The reticle moves by mouse deltas, with the OS cursor re-centred every frame.
  The chain is OnDoVerb → `Navigate_PathToAndUseAgent` → `PathAgentToAndWait` → `Game_UseAgent` → `Dialog_Run(sceneDlg, "use_<Useable - Name>")`.
- Every verb icon shows its own label. [LOCAL Reticle.lua]
  `setupVerbIcons` gives each icon its verb's Text and `ui_reticle_expandDefaultShow` raises every icon's Text Alpha Multiply to 1, so "Look at" and "Talk to" show together.
- A highlighted verb icon stays yellow until its own Deselect.
  `UpdateSelectedVerb` → `HighlightVerb` plays `ui_reticle_iconSelect` (Text Color (1, 1, 0.498), not transient) on the icon under the reticle but never deselects the previously highlighted one.
  Only leaving every icon runs `UnhighlightVerb`, on the last one, so moving the reticle from one label straight onto another leaves both yellow.
  [LOCAL Reticle.lua]
- In the exe, iconSelect on icon1 then icon2 leaves both at (1, 1, 0.498) until icon2's own iconDeselect, which clears icon2 only.
  [ORACLE harness]
- Hint dots draw over everything: `ui_dot.prop` has Render Depth Test false, Render Layer 100 and Camera Facing, so a dot inside its agent (Gabriel's centre, a record on a wall, the amulet on the floor) is drawn whole.
  [ORACLE ep103 portal room]
- The pig's and the hidden button's dots draw whole over the pig in the Ep103 portal room.
  [ORACLE ep103 portal room]
- The amulet's dot draws whole on the floor in the Ep102 Soren interior.
  [ORACLE ep102 soren interior]
