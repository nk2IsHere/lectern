# The flowchart and the dialog log: design

Two mods that players add. They show the story of an episode and the last lines of dialog. The owner picked the mockups
on 2026-12-22: one wide chart, and a transcript with the choices in it. Both mods are also the test of the mod API. A
call that they need and that the API lacks goes into the API, not into the mod's own workaround.

## The flowchart

### On the screen

- The whole episode runs from left to right in chapters. The path of the playthrough is a lit redstone wire.
- A choice shows its question with the speaker, its options and the note of the game, such as "Petra will remember
  that". The option taken is red, the others are grey.
- A line in orange names a later chapter whose scenes read the choice again.
- A chapter that the playthrough has not reached shows `???`, without texts. A way not taken shows `?`.
- The strip at the bottom shows the chapters with the previews of the playthrough's own saves and moves the view. Zooming
  out shows the episode as a whole.
- The main menu has the page, for each playthrough and episode. The pause menu opens it at the current chapter.
- "Play From Here" copies the playthrough as it was at the last save before the choice and goes on in the copy. A
  playthrough from before Lectern kept every save can lack that save. The prepared point of the chapter then starts in a
  new playthrough without its choices. The screen says which one it is before the start.

### Data

| Part | Source |
|---|---|
| Choices, options, keys, readers | The branch table of the cook, `cooked/branches.json` |
| Texts and question | The dialogs' language files. The question is the last line of the exchange before the choice. |
| Notes | The `Notification_ShowChoice` nodes, as Your Choices reads them |
| Option taken | The event log of the save slot. The game logs each dialog node that it runs. |
| Chapters, their order and splits | A data file of the mod, one per episode |

A choice is a key choice when an option leads to a note or sets a key that a later scene reads. Episode 1 of Season Two
has about 25 of them among 126 choices.

The first node that only one option leads to identifies the option in the log. In the dialogs of Season Two's Episode 1
all 429 options have such a node. The other episodes need the same check.

The data file holds chapter titles, dialog names, node ids and the prepared points. It holds no text of the game. A
tool writes its first version from the prepared points and the recorded runs. A person checks the order and the splits.

### API

- `Player.Story(episode, playthrough)` gives the key choices with their texts, notes, readers and, with a playthrough,
  the option taken. It gives nil until the reader is done and then sends the event `library`.
- During play the event `choice` gives the dialog, the node and the option when the player picks one.

## The dialog log

### On the screen

- A transcript, the latest line at the bottom. The speaker stands to the left in the colour of the game's subtitles and
  once for consecutive lines.
- A choice stands among the lines with all its options. The option taken is red. The note of the game stands beneath.
- A new scene starts with its title.
- Up and down scroll. Left and right go to the choice before or after.

### API

- A list without buttons scrolls with the keys and the stick.
- `Text` reports its size to the layouts that ask for it. Today it is zero high in an `IntrinsicHeight`.
- The event `choice` gives the options and the pick, also to the mod's Lua beside the game. The event `note` gives the
  note of the game when it shows. A conditional after the choice can decide the note, thus the pick does not have it.
- `stops` of a list are the entries that left and right go to, counted from the middle of the view. `fade` softens the
  lines that the ends of the list cut.
- `Mod.Set` and `Mod.Get` keep the entries, as the game starts its Lua anew with each part of an episode.
- `Mod.Episode` gives the title of the episode. The speaker's colour needs no call. The game's Lua has it as the
  `Text Color` of its subtitle.

## Order of work

1. The story reader in `packages/mcsm_game`, tested with Episode 1 of Season Two and a recorded save log.
2. `Player.Story` and the event `choice`.
3. The widget changes.
4. The dialog log, in the place of `mods/examples/dialog_log`.
5. The flowchart with Season Two's Episode 1, then the data files of the other episodes.
6. A run in the real app for both, then the guide.

## Not part of it

- Scene variants without a choice, such as a fight won or lost.
- Percentages of other players beside each option. The game has them only for its own five choices an episode.
- Playing a line again from the log.
