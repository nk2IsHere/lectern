# Free combat: Minecraft's rules with a camera behind Jesse

Status: design (2026-12-29) with the owner's direction of the same day. Nothing is built. The first part is a playable
prototype of one fight.

## Goal

A fight in which the player walks anywhere, looks anywhere, strikes, blocks, jumps and shoots by Minecraft's rules. The
camera is behind Jesse and adapts to the place and to the enemies. The story around the fight, its lines and its scenes
stay as they are. The original fights stay in the game: it is a mod with a switch.

## Decisions

1. "A mix, minecraft rules with adaptable camera behind jesse" (the owner, 2026-12-29).
2. Both seasons count the same (the owner, 2026-12-29).
3. The weapons follow the story: Jesse fights with what Jesse has at that point. In Season One's Episodes 1 to 4 the
   friends are a ragtag team, so there is no shield. It comes with the adventurers' gear of Episode 5 and stays from then
   on, also in Season Two. The bow comes where the game gives Jesse one.
4. The mod is Dart that is compiled into Lectern, with values in files that can be edited while the game runs. The rules
   need each frame, tests and a state in the snapshots. The Lua of a mod has none of the three at this price.
5. New abilities of the engine carry no names of the game and are open to every mod.

## The state today

The facts and their sources are in the coordinator's report of 2026-12-29. In short:

- Season Two has 22 fights with a combat system, about 7 minutes. Season One has 13, about 2 minutes in the part that was
  recorded. Prompts make up about four fifths of the fights in Season Two and nine tenths in Season One.
- In Season Two W and S go to the target and away from it, A and D roll on a circle around it. Jesse always faces it.
  In Season One Jesse is on a straight line.
- A fight begins when a node of a dialog switches the fighters on. It ends by counting deaths. The story reads no places,
  apart from the triggers of some bosses.
- The marked places are wide: 142 to 1,360 m², with ceilings of 8 m or more.
- Swing, sprint, knockback and hurt exist as clips. A jump on the spot, a raised shield and a walk with a bow do not.
- The chore engine mixes a pose for each group of bones. Nothing offers that to a mod yet.

## Season One

It has its own scripts, and five versions of them, so it needs more of its own than Season Two.

| Difference | Answer |
|---|---|
| Jesse runs on a line, and the free walk is there underneath | The mod leaves the line out and steers Jesse itself, with the same steps as in Season Two. The one trigger that a line passes (the grinder's pipe) is reached on foot |
| The free walk turns Jesse to where the way goes | The legs and the trunk of "The player" below, no free walk of the game |
| Most prompt fights have no floor for Jesse to walk on | The floor comes from the grid of blocks ("Space" in "The parts"), with limits in the fight's file |
| A zombie walks 0.7 m/s and Jesse runs 4 | The enemies get a faster step for the fight, and more of them come. A limit keeps the fight in its place |
| A touch of an enemy is a hit, from any side | A hit needs an attack with its warning |
| The last hit starts a scene that cannot miss, at a fixed place | In the first version the last enemy of such a fight dies as the others do, and the scene that follows starts with its cut. A scene that tells something stays |
| Six swings, no roll to the right, no shield, no walk with the bow | The layers and the poses of our own, and clips borrowed within the season |

The first prototype of Season One is the horde before the fortress in Ep105: 20 zombies at once on 2,500 m² without a
drop, and each dies as a puff of smoke without a scene. Its clock of 22 s has to become a goal, such as a number of
zombies, and it needs a checkpoint of its own.

Prompt fights that have the room and the enemies for real fighting:

| | Whole | In part |
|---|---|---|
| Season One | the portal room (Ep103), the fortress outside (Ep105), the graveyard (Ep106), the mob in the Badlands and the zombies under the lab (Ep107) | Ivor (Ep102), the grinder's platforms (Ep103), Aiden and Gill and burning Sky City (Ep105), the White Pumpkin and the yard (Ep106), the foot of the towers and Harper's lab (Ep107), Slab and Clutch, Hadrian and Mevia (Ep108) |
| Season Two | the creepers before the gate (Ep201), the mine's last zombies (Ep203), Ivor on the road (Ep204) | about 420 s in other fights, by the facts |

About two thirds of the prompts are climbs, flights, rides and single scenes. They stay.

## The rules

Values are those of Minecraft's Java Edition. A block is a metre.

| Rule | Value |
|---|---|
| Walk, sprint, sneak | 4.3, 5.6 and 1.3 m/s. The clips' own speeds decide the last tenth, so that no foot slides |
| Jump | 1.25 m high, 0.6 s. A sprint jump is longer |
| Cooldown of a sword | 0.85 s from full swing to full swing. An earlier swing is weak: harm by `0.2 + 0.8 t²` for the share t, hardly a push and no stop of the enemy |
| Stamina | Season Two's bar, in both seasons: 100 points. A full swing takes 7, an early one 10, a sprint 4 a second and nothing while no enemy is within 4 m, a jump 3, a blocked hit 10. It comes back 0.35 s after the last use, 40 a second. After a full swing it comes back at once at a tenth of that speed, and in a sprint near enemies at a quarter. Empty means slow swings and no sprint until 25 are back. Who swings in rhythm is never tired, wild clicking tires after about 10 s |
| Critical hit | 1.5 times the harm to one enemy, while falling, from 85 % of the cooldown on and not in a sprint |
| Sweep | On the ground, without a sprint and with a full cooldown the swing hits everyone within the reach and 130 degrees before Jesse: full harm for the first three, half for more, a push for all |
| Weight of a hit | The impact is louder than the swish, and heavier for a critical and a last hit. Jesse's swing and the enemy hold still for 0.05 to 0.07 s, 0.1 s for the heavy ones |
| Direction of a swing | The direction that is held, also to the side and behind. Without one, the look |
| Dodge | A quick step of 2.2 m in the direction that is held, 0.2 s without harm, 12 stamina and 3 while a blow is on its way. In the last moment it opens the enemy for 0.6 s |
| Parry | A guard raised at most 0.2 s before the blow opens the enemy for 1.2 s and sends an arrow back. Without a shield the sword parries and holds nothing else |
| Knockback | The enemy is pushed back, twice as far by a sprint hit, which ends the sprint |
| After a hit | Half a second without harm, for both sides |
| Shield | Raised after 0.25 s, stops everything from the front half. Slow steps while it is up. An axe takes it away for 5 s |
| Bow | Full draw in 1 s, an arrow with a fall. Slow steps while drawing |
| Reach | 3 m |

One full hit takes one point of an enemy's health, as today, so the number of hits stays near the original. Jesse's hearts
and the harm of each enemy stay those of the game. Hearts come back slowly outside of danger, 4 s after the last hit. The
game makes a fight easier after deaths, and that stays.

A setting has Minecraft's own steps: Easy, Normal and Hard. They change the harm to Jesse, the number of enemies that
attack at once and the pause between their attacks.

## The player

- **Aim.** The camera's middle is the aim. The way of the blade decides who is hit, against bodies made 0.3 m wider. The
  aim helps: Jesse turns up to 25 degrees more and steps up to 0.9 m to the enemy near the middle. A gamepad gets a light
  pull toward it. The attacks of the enemies follow the same rule, so a step aside avoids them. No lock is needed. The camera turns softly
  by a part of the way to the enemy of the swing. The player's hand always wins, and the option Camera Help sets how
  much it does (off, light, strong).
- **Legs and trunk.** The legs go where the keys point and the trunk where the player looks. Up to 60 degrees to the side
  the hips turn and the spine turns back. Beyond that Jesse walks backwards. So four clips are enough for all directions.
- **Layers.** Swing, shield, bow and hurt play on the upper body over the walk. This uses the mixer's bone groups.
- **Jump.** A curve of height by gravity, a tuck of the legs from a hop's clip and a short landing. The shadow and the
  walk boxes stay on the ground.
- **Own clips.** The shield's pose, the draw while walking and the tuck are poses of our own, written as numbers in a
  file. No clip of the game is changed.

| | Keyboard and mouse | Gamepad |
|---|---|---|
| Walk, look | W, A, S, D, mouse | sticks |
| Attack | left button | right trigger |
| Use what is in the hand: shield with the sword, draw the bow, put a block | right button | left trigger |
| Jump | Space | A |
| Sprint | Shift held | B held, or the left stick pressed |
| Take the sword, the bow, the blocks | 1, 2, 3 or the wheel | bumpers |
| Dodge | Shift pressed, or Left Alt | B pressed |
| Pause | Escape | Start |

The second button always uses the thing in the hand, as in Minecraft. The owner asked for it in place of a key for
building ("sane controls. right click of a mouse or triggers on controller"). The wheel and the bumpers go through the
things that the place gives. Each has a cell at the lower right, and the one in the hand has the season's frame of a
chosen cell and the picture of the button.

Space pauses the game today. It jumps while a fight runs. The keys are rows on the Controls page.

## The camera

It keeps Jesse at the left third and the aim at the middle. Each value moves smoothly to its goal, over about 0.4 s.

| Situation | Distance | Height | Aside |
|---|---|---|---|
| Usual | 4.3 m | 2.3 m | 0.95 m |
| An enemy within 3 m, or a narrow place | 2.7 m | 1.95 m | 0.9 m |
| Three or more enemies within 10 m | 5.5 to 7 m | 3 to 4.6 m | 0.6 m |
| A boss | up to 8 m by its size and distance | 1.5 m | 1.9 m |
| The bow drawn | 2.2 m | 1.8 m | 0.8 m |

- A ray from Jesse's head to the camera keeps it out of walls. The camera comes nearer at once and goes back slowly.
- A thing between the camera and Jesse that is no wall fades. Leaves and vines have a soft hole there instead, since they
  are parts of large meshes, and there are none close to the camera in the whole frame.
- The fight begins with a cut, as today. The camera then looks to the nearest enemy. It ends with the game's own cut.
- The mouse is slower near an enemy in the middle with a gamepad alone. Speed and inversion are settings.

## The enemies

The game's scripts keep their attacks, their clips and their deaths. The mod takes over their steps.

- **Way.** They go around obstacles and each other. The field of the walk boxes holds the distance to Jesse.
- **Turns.** As in Ocarina of Time, two enemies attack for real on Normal (one, two and three by the setting). The turn
  goes to the one that the player has before the camera, so nobody there is ignored. The others pretend: they circle at
  2.5 to 4 m, lean in, begin a blow and break it off, and groan. No pretended blow reaches Jesse or gives a sign.
- **Look.** Every enemy looks at the one that it fights, at all times, and steps whenever it moves or turns.
- **Warning.** Each attack shows itself for 0.45 s or more before it hits, so that it can be dodged and parried.
- **Pressure.** The first attack comes within 2 s. A full hit stops an enemy for 0.35 s and not twice within 2 s, so
  nobody is held by hits. They attack when Jesse turns away or swings at another one.
- **Zombies** press on. **Strays and skeletons** keep 6 to 12 m away, step aside and shoot with a visible draw. **Spiders**
  leap at the place where Jesse was. **Creepers** hiss, and going back stops them.
- **More of them.** A fight has further enemies in waves, by the setting: about twice the original on Normal, the original
  on Easy, three times on Hard, at most 8 alive. They come from out of the frame. The story counts its own enemies only,
  and the fight ends when all are dead.
- **Nobody is lost.** An enemy that has not been near Jesse for 15 s comes to a place in reach out of the frame. The story
  waits for its death.
- **Friends** fight in fixed scenes. Enemies of the fight keep out of their places. Where a place has friends of the
  mod, the next section holds.

## More than clicking

These are parts of the core with values for each place, for both seasons.

- **Rescue.** A friend stands in a ring of enemies and calls. Who beats the ring sets the friend free, in any order, and
  the friend fights along from then on. This is the goal of the fight in place of a number of dead. Friends use the
  game's own clips, battle sounds and short lines, never kill the fight for the player and never die.
- **Creepers as bombs.** A hit lights a creeper for 1.5 s, and a push sends it into the crowd. The blast throws enemies
  and hurts Jesse. Going away in time stops it.
- **Special enemies.** Archers at the edge ask for the shield or a parry. An armoured one opens to a critical hit, a parry
  or a blast alone. A small fast one is to be dodged. At most two kinds at once.
- **Building** comes after these, in all fights ("Building in a fight").

### Building in a fight

Blocks change the ground of a fight, they do no harm themselves. They are a thing in the hand like the sword. The attack
takes the sword out and swings in the same press, thus Jesse always has a defence.

| Rule | Value |
|---|---|
| Button | The one that uses the thing in the hand. A press places one block. Held for 0.35 s, it goes on every 0.2 s |
| Place | Where the look meets the ground, a block or a wall within 4 m of Jesse, on the side that is looked at. A farther look puts it on the ground under the cross, 2.5 m from Jesse, and held it goes on with a wall across the look: two high, then to both sides. The wall stays in its line when Jesse turns |
| Never dead | Where Jesse or an enemy stands at the place that is looked at, the block goes under the cross. A held button puts nothing at the side of its own blocks, as the wall would come towards Jesse |
| Outline | Shows the next place while the blocks are in the hand. What is behind figures and blocks is not drawn |
| Under the feet | In a jump the block comes under Jesse, or at a wall that is looked at. This is the way up onto a pillar |
| In the hand | A block of 0.35 m in place of the sword, and the arm goes out as one is placed. No shield meanwhile, which is the price of building |
| Number | 8 at the start of a fight, in the cell of the blocks. A blast and a beaten armoured enemy leave some more, 12 at most. After the last one the sword comes back by itself |
| Hold | A block takes 4 blows of a zombie. Its cracks show how many are left. A creeper's blast breaks all within 2.5 m |
| End | All blocks break when the fight ends, thus no later shot has them |
| Material | By the place: dirt in the first night, cobblestone from the fortress and the street |

- **A wall** is two blocks high. Enemies go around it, thus it turns a ring into a front. Archers cannot shoot through.
- **A funnel** is two walls with a gap. The sweep then hits everyone who comes through.
- **A step** is one block. A jump from it falls longer, thus the critical hit is easier.
- **A pillar** saves Jesse for a moment only. Zombies break it from below, archers shoot at it, and a creeper at its foot
  sends Jesse down.

Enemies without a way to Jesse go to the block that is nearest on the way and break it, at most three at a time. The
director counts them as attackers, so building never makes a fight stand still.

The grid of a scene is shared and stays as it is. A fight has a small set of placed cells above it, at most 32. The rays,
the bodies and the floors ask both. The ways know of a placed cell by a mark at the places around it, and the field of
distances is computed again within the next 0.5 s as today. Sight and arrows ask the same cells.

The blocks use the block meshes of the season, and the sounds are those of the material. A block counts as a part of the
scene: it has the light of the ground on which it stands. Season One has that light in maps, which the space of the scene
reads as it is cut. The lights of the figures do not reach a block, as they are two to three times brighter than a scene
at night. Season Two lights the loose things of a scene by the lights of the scene, and a block with them.

## The story

- The mod starts at the node that switches the fighters on and ends at the one that switches them off. All dialogs of a
  death, of a lost fight and of a tutorial run as today. Tutorials show the new keys.
- Clocks and triggers of the bosses stay. A fight that asks for a place shows it.
- A prompt within a fight stays a prompt in the first version.
- With the mod off, or in a fight that it does not know, nothing changes.

## The parts

| Part | Place | Content |
|---|---|---|
| Body layers | chore engine | A clip or a pose of numbers on a group of bones over what plays, with weight, fade and speed |
| Space | runtime | Rays, free room and heights over a grid of blocks, cut from the fixed meshes of a scene and kept on the disk |
| Follow camera | runtime | The camera above as a part that any mod can use |
| Control axes | player and runtime | Mouse travel, sticks, held keys and buttons for a mod, recorded in the route |
| Rules | `mods/combat/packages/mcsm_combat_mod` | Fighters, hits, cooldown, shield, bow, jump, enemies |
| Fights | `mods/combat/fights/*.yml` | One entry for each fight: weapons, enemies, camera, places, limits |
| Screen | The game's own scenes of Season Two (`Health`, `ui_combat`) in both seasons, and `mods/combat/packages/mcsm_combat_mod_screens` | Hearts, stamina and the weapon where the game has them. The aim, the cooldown and faint warnings from outside the frame |

The rules hold their state in the extension's part of a snapshot. They allocate nothing in a frame. Their time step is the
game's. Chance comes from the session's seed.

## Steps

1. **Prototype: Ep202, the street of Beacon Town.** Three fights with strays and zombies, sword only, no jump attack at
   first. It answers: do the steps look right, does the camera feel right, are the enemies a danger. The owner plays it.
2. Shield, bow, jump and critical hit, in the same street.
3. Prototype of Season One: the horde before the fortress in Ep105.
4. The other fights with a combat system in both seasons.
5. The bosses, one after the other: snow golem, magma golem, the snowman, the rivals, the ghasts, the witch.
6. Prompt fights that have a floor, enemies of their own and room for it become real fights. The list comes from the facts
   and the owner decides on it.

Each step ends with a build that the owner plays.

## Checks

- Unit tests of the rules: cooldown, critical hit, shield, turns, damage, end of a fight.
- A driver that plays each fight by the new rules without a screen: it must win on Easy, and no fight may stay open.
- Each fight played on and off, and the story's values compared afterwards.
- A replay of a recording gives the same fight. A snapshot in a fight goes on the same.
- The frame's time at 120 Hz, with and without the mod.
- Films for the steps, the layers and the camera at walls, looked at in motion before the owner sees them.

## Open points

- The clips' feet at 4.3 m/s, the side of the strafes and the sword's hand while the trunk turns. Step 1 shows them.
- The big ghast stands over a ring of 0.7 m. It may need a place of its own rules.
- The game's walk boxes are flat. A jump onto a block is not part of the first version.
- The autopilot of the corpus does not get past five of Season One's fights. The driver of the new rules has to.
