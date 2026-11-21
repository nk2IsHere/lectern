// The episode probe: an unattended run on an episode slice (usage: --help).

import 'dart:io';

import 'episode_probe/probe_run.dart';

const _usage = r'''
The episode probe: a new game on the episode slice — or a
scene entered as the shipped debug menu enters it — with a route and the
autopilot, until the episode ends or the game stalls; reports scene opens,
stalls (no line, choice, chore or scene event for a while), unbound /
unimplemented calls and engine problems.

dart run tool/episode_probe.dart <slice> <route.json> <outDir> [maxSeconds]
    [--scene=<Script> [--logic=<key>=<value>,...]] [--lines]
    [--watch=<Lua returning a value> [--watch-from=s] [--watch-every=s]]
    [--choices=random|A|B|save] [--route=<route.jsonl>] [--god] [--patient]
    [--combat]
    [--freewalk[=s]] [--prefer=<agent>[@<scene>][:<verb>],…] [--avoid=<agent>[:<item>…],…]
    [--stand=<trigger prefix>]
    [--all-events]
    [--record=<route.jsonl[.gz]>] [--seed=<n>]
    [--human] [--person] [--person-keys] [--pause] [--watchdog]
    [--saves=<dir>] [--continue=<store>]
    [--until-opens=<n>]

--human: play as a person does: the autopilot answers a struggle or QTE
only while its prompt is drawn (ui_quicktimeEvent* agents), 0.4 s after
it shows, mashing about seven times a second; a choice on screen, timed or not, is
clicked on its button (ui_dialog_mouse<n>) 1.5 s after it shows, its
least-tried option. --pause: the pause menu opened with Escape and closed
with Escape once in every game scene and once in each kind of moment (a
drawn prompt, a choice, a free walk, a cutscene). --person: what
--human leaves to direct calls, played with the mouse and keyboard's
device events only (pointer travel and its move event, the left button
with the agent under the cursor, keys as their VKs): in a peek, an agent
to use in view gets the reticle moved onto it and a click; otherwise each
shown direction's key (W, S, A, D) is pressed in turn. In a free walk or
station the least-tried dot on screen is aimed at and its least-tried verb
clicked (the dot for one verb, its icon for more); with none left, Jesse
walks by W, A, S and D into the nearest enabled dialog trigger; a fight's
approach (--combat) walks by the keys too. --person-keys: --person with
choices taken by the keyboard alone (Down, then Enter), without --human.
--watchdog (on with
--human or --pause): stalls.txt lists where a player would be left
waiting (nothing for 6 s outside a free walk, station, choice, drawn
prompt or the pause menu), the shown camera within a metre of the origin,
script errors, a dialog that ended with nothing after it, a pause menu
that did not open or close, a choice click that took nothing.
--saves=<dir>: the game saves into <dir>/live, copied to
<dir>/<nn>-<time>-<scene> at each new save. --continue=<store>: Continue
from a copy of that store, as the main menu's Continue does (the route's
start keeps an untouched copy, start_store). --until-opens=<n>: end after
n game scene opens (a checkpoint reload's reopen of the same scene not
counted).

--seed: the run's time() seed (default fixedTimeSeed, 1793318400): os.time and RandomSeed(0) (Project.lua's, every
boot) read it plus the game clock's whole seconds, as a replay of a route
with that seed does. The exe's time() is never 0, and seed 0 leaves the
engine RNG in its all-zero state, stuck at 0 (every random idle at time 0 and speed 0.85,
every math.random the same), so 0 is refused.

--record: write the run as a route that tool/corpus.dart replays exactly
(the input frames plus the driver's own calls under each frame's
`probe`).
--route: replay a recorded run (its start, store and frames) first, then
carry on with the route script and the autopilot. --god: the debug god
mode. --patient: the autopilot as the player's live one plays (late QTE
answers, struggles at a player's pace). --combat: while ui_combat is up, a 1.5 s left-button hold every
2 s (a bow shot or a sword swing), a right click (weapon switch)
every 20 s of the same fight, and each second, an S2 combat target
over 2.2 m away (ranged enemies) a path towards it.
--freewalk[=s]: when nothing has progressed for s seconds (default 8),
select the next untried registered choice of a running dialog directly
(DlgSelectChoice, as Reticle_OnChoicesAvailable does after the walk-to
and use, or walks into the least-tried enabled dialog trigger; an
untimed dialog choice on screen takes the least-tried option, by the
shown buttons' indices, which S2 maps from the bottom):
free-walk hubs and untimed choices advance without a route.
Chored movement: W, D, S or A held in turn until the chore advances.
Peek (Peek.lua, eModePeek): the least-tried shown direction is tapped
(its arrow key) like a reticle use. A voice line in a play mode (a nag
such as the maze's "Quickly, Jesse!") is no progress, and an ambient
exchange (an `_amb_` chore: a timed beat the player acts in, e.g. the
lab's douse-a-friend reticle) doesn't hold the driver back.
S2's free build (Build.lua, eModeFreeBuild): a second after it opens,
laid out to its design ("Free Build - Completed Data") as a mouse player
does it (wrong blocks removed with the remove tool, then, when the
inventory holds the design's items, each missing block's item picked and
a visible neighbour face aimed at and clicked, far blocks first), else
completed as it stands (Build_OnComplete).
An ambient beat (an `_amb_` exchange) whose chore plays a QTE agent holds
the free walk back as a QTE run does.
InventorySelection (a station that asks for an inventory item): Down
selects the next item, a click presents it.
Crafting (Crafting.lua, eModeCrafting): the open recipe (the first one
Crafting_AddRecipe gave whose card shows, read from Crafting.lua's
upvalue) is laid out
as the cursor does it, Crafting_CursorSelect grabbing a matching
inventory button's item and placing it in each slot the recipe fills;
S2's table is then confirmed (Crafting_CheckRecipe).
S2's station (Station.lua, eModeStation) is free play: its logical
objects are used as a free walk's.
Death (Death.lua): Enter on the death screen (Death_OnButtonPress →
SaveLoad_AutoLoad, the last checkpoint), and the attempt goes on with
the uses and choices it has tried least: a timed choice round taken
since the last scene open before a death is answered from then on with
its least-tried option (one second in) instead of waiting for its
default.
S2's end of the episode: the stats screen's continue two seconds after
the closing credits end (Menu_Stats_EndEpisodeContinue).
The episode's end (Menu_EndEpisode): a click on a splash popup's first
button (the offline stats notice) once it has shown 1.5 s; the probe
ends when the main menu opens (Game_EndEpisode("Menu", "Menu_Main")
after the credits).
--avoid=<agent>[:<item>|<item>…],…: in a free walk, never use these, or
not until the inventory holds one of the items (Ep202's item frames:
--avoid=obj_logicalItemFrame1:Inventory - Spider Eye|Inventory - Diamond,
…, whose Look At soft-locks the game without them).
--stand=<trigger prefix>: with --person in a fight, Jesse walks onto the
enabled trigger of that prefix taken least often (the nearest) and stays
6 s, then the next, instead of closing in on the target; with none
enabled, the fight goes on as without (Ep204's Romeo challenge:
--stand=trigger_Stage1PressurePlate_Jesse).
--prefer=<agent>[@<scene>][:<verb>],…: in a free walk, use these first,
in order, each when it is on offer (the verb by its reticle text, e.g.
Use; a peek as peek:<direction>), with @<scene> only while that scene is
open (Ep202's ride choice: peek@adv_wonderlandHub:Right,
peek@adv_wonderlandHub:Select picks Petra).
--all-events: also write the whole runtime event log (events.jsonl) and
the log in order with game times (log_timed.txt).

--scene: Episode.lua's debug-menu entry (DebugMenu_OnPressButton: the
button's LogicSet command, OnDebugMenuLoadScript's `Script - Previous` =
"DebugMenu", then LoadScript(<Script>.lua)); --logic values are the
button's LogicSet pairs (numbers, true/false, else strings), e.g.
--scene=TownFair --logic=Act=2. --command=<Lua>: instead of --logic, the
button's command as the menu runs it (GameSession.bootDebugEntry), e.g.
--scene=SkylandThroneRoomNight --command='LogicSet(kAct, 2);
Inventory_AddItem("Inventory - Lever")'.
''';

void main(List<String> args) {
  if (args.contains('--help') || args.contains('-h')) {
    stdout.write(_usage);
    exit(0);
  }
  ProbeRun(args).run();
}
