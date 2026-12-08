# Overlays from another computer

## Goal

A person converts some episodes on one computer and copies them to another, as single overlays (`ep202`,
`ep202_female`) or as a whole game folder. Lectern takes them in correctly and automatically: an overlay that was made
over other files of its season is not played as it is, and `mcsm game update` makes it right for this computer's
season, without slicing again where the overlay brings what it needs.

## The problem

An overlay holds only what differs from the overlays beneath it, its season for an episode. Its `metadata.yml` gives
the season by name alone. An overlay made over another season reads this computer's season wherever its own files do
not hold a path, and so reads other bytes wherever the two seasons differ. Two seasons differ after another first
episode, another tool commit or another balance: since 0.2.5 every first conversion balances its seasons, and the
balance moves the units that most of the made episodes share, which differs between computers. `mcsm game check`
compares against slices, which the other computer does not have.

The Metal libraries in S2's shader bundles are the second difference. Only a Mac with Apple's Metal compiler puts them
into `cooked/shaders/bundle/metal/`. An overlay made on Linux or Windows plays on a Mac, as the engine compiles a
program's source when a draw first uses it, but those first draws are slow. A Mac without the compiler makes the same
bundles as Linux.

## Records

All records are written by the tools, never by hand.

| Record | In | Holds |
|---|---|---|
| `contents:` | `metadata.yml` of an overlay that others depend on (a season) | The content id of the overlay's files that its dependents can read |
| `base:` | `metadata.yml` of an overlay that depends on others | The `contents:` of each overlay beneath it, to any depth, when its view was last made right |
| `cooked/base.json` | the same overlay | Each path of its view that it reads from beneath, with the CRC-32 and size of that file |
| `metal:` | `metadata.yml` of an overlay with Metal bundles | True when its Metal bundles carry Metal libraries |

The content id is the first 16 hex digits of the SHA-256 of the sorted lines `<lower-cased path>\t<CRC-32>\t<size>`
of every file of the overlay that a dependent can read. An overlay's own units (its top-level files, `scenes/`,
`cooked/`, `shaders/`, see `unitOf`) are left out: no dependent reads them, and a recook of an episode then leaves its
id as it was. A packed overlay's id comes from its archives' indexes, whose entries carry their CRC-32 (0.4 s for
`s2.zip` with 140,970 entries, 0.8 s for `s1.zip` with 191,670, on the Mac). A loose file is read for its CRC-32. The
id depends on the files alone, not on their form or computer: a season packed or unpacked, or made on another
computer from the same first episode at the same commit and balanced the same way, has the same id.

`cooked/base.json` is a cooked record of the overlay. It goes with the overlay when it is copied, and the cook's other
records and checks leave it alone. An S2 episode reads about 54,000 paths from its season, which makes the record
about 4 MB as a loose file and about 1 MB in `cooked.zip`.

## Checks

An overlay is foreign when an overlay beneath it has a `contents:` that its `base:` does not hold, or when it has no
`base:` at the format that records it. The check reads only the `metadata.yml` files that `overlayProblem` reads
already, so the player's catalog costs nothing more at start. `OverlayFit.foreign` joins the fits that the player does
not play: the episode's card says that it was converted on another computer and that Settings, Game, Update Game
Folder makes it right, and the row lists it.

`mcsm game update --check` and the update itself also check each season's recorded `contents:` against its files
(about 1.2 s for both seasons). A season whose files changed without the tools writing its id gets its id again. Its
episodes then read as foreign and are checked one by one (below).

The Metal record is not part of the fit: an overlay without Metal libraries plays the same picture. On a Mac where the
tools find the Metal compiler, `mcsm game update` lists it and compiles its libraries, and the player lists it in the
Update Game Folder row.

## Writing the records

Each tool that leaves an overlay's view right writes its records at its end, before the overlay is put in place
where it can: `mcsm game build`, `take` and `remake` (`mergeEpisode`), the balance (the season's id and every
episode's records once the season is packed), the migrations (each season with its episodes after the season's step)
and the update's rebuilds. A stop between a change of the season and the new records leaves episodes that read as
foreign. The next update finds each recorded file at its path, beneath or in the episode, and only writes the records
again. A tool that forgets to write them costs a rebuild that finds every file, not a wrong read.

## Rebuilding a foreign overlay

`mcsm game update` (and `--migrations-only`, which the player's Update Game Folder runs) rebuilds each foreign
overlay after the migrations and before the missing episodes:

1. Each recorded path of `cooked/base.json` is looked for with its CRC-32 and size: beneath the overlay first, then at
   the same path in the other overlays of the game folder (an episode that kept its own copy of a unit) and in the
   folder of an import (below).
2. When every path is found, the overlay is rebased. Its whole view, its own files and the found ones, is merged
   against this computer's season as `mergeEpisode` merges a remake: a unit whose files all match beneath is left to
   it, any other unit goes into the overlay whole. The new overlay is written beside the old one (`<name>.next`) with
   its records, checked (every recorded path reads its CRC-32 and size), and swapped in. Nothing beneath is written.
3. When a path is not found, or the overlay has no record, the overlay is made again from the install as a missing
   episode is.
4. The season is marked unbalanced, and the next full update balances it.

A rebased overlay reads the bytes that a fresh make of the same commit reads on this computer: both are the same view
merged against the same season. An overlay made at another commit reads that commit's bytes; the commit rule and the
migrations judge it as they judge a local one.

A stop during a rebuild leaves the old overlay in place (it stays foreign and the next update rebuilds it again) or,
between the two renames of the swap, `<name>.old` and a whole `<name>.next`. The update puts such a pair back first:
a `.next` with its `metadata.yml` takes the name, else the `.old` does. Folders whose name holds a dot are not
overlays for the catalog and the migrations, as they are not for the balance.

On a Mac with the Metal compiler each overlay with `metal: false` gets its Metal libraries: each Metal bundle's sources
are compiled through the shader cache (`$MCSM_DATA/cache/shaders`) with the flags of the slicer's bundles, the bundle
is put together again with them and `cooked.zip` takes the new bundles.

## Import

`mcsm game import <folder>… [--replace]` takes a whole game folder or single overlays from another computer. Each
overlay is copied into the game folder as `<name>.import` (an APFS clone on macOS, its `metadata.yml` last), then
rebuilt into `<name>`. A whole game folder whose season this folder lacks is copied as it is. Otherwise its season
serves as a source of files: every path of an imported overlay's view is found there, so the rebuild never needs the
install, also for an overlay of format 2 without records. An overlay of the same name stays unless `--replace`. An
overlay of a newer format is refused; an older one is migrated by the next update.

An Import row in Settings, Game that picks the folder and runs the command is offered as a mockup for the owner's
choice; it is not built in this round.

## Format and migration

The game folder's format goes from 2 to 3 with a mark that does not break the players before it (`compatible:` stays
2): a 0.2.x player reads a migrated folder. The migration writes no game file and remakes nothing. After each season's
step the runner writes the season's id and its episodes' records, trusting the folder as it stands. An overlay copied
from another computer before this format carries no record, and the migration takes it as made over the season beside
it; `mcsm game import` from its whole game folder handles that case correctly.

## Costs

- Player start: none beyond today's `metadata.yml` reads.
- `mcsm game update --check`: the two seasons' ids from their indexes, about 1.2 s on the Mac.
- Records of one S2 episode: its view (0.25–0.5 s) and an index lookup per path, about 1 s. The migration of a clone
  of the Mac's live folder, all 28 overlays, took 28 s.
- Rebase: the merge reads the indexes and writes the overlay's archives; no install and no slicer run.

## Rulings

- The Metal record is not part of the fit, where the first brief counted an overlay without Metal libraries as
  foreign. Such an overlay plays the same picture on a Mac, and a Mac without Apple's compiler makes the same bundles
  itself. The player lists it under Update Game Folder only where the compiler is found.
- A rebuild needs no new format of the female overlays: an overlay records every overlay beneath it, so a female
  overlay made over its episode records the episode's id as well, and an episode that others depend on gets its own
  `contents:` from its files that they can read.

## Open

- An Import row in the player, after the owner's choice of its place and look.
- A partial remake of a foreign overlay that misses a few files, in place of a whole remake.
