# Updates of our mods without a new Lectern

Status: design (2026-12-30), nothing is built. Its recommendations count until the owner says otherwise (2026-12-31).
The next release, 0.6.0, goes out without it. It is the last part of step 8 of the [design of compiled
mods](2026-12-30-compiled-mods-design.md). Keys and publishing are the owner's.

## Goal

A newer HDR, Vibrant Visuals or Free Combat reaches a player who keeps the Lectern that he has. It works for all mods
that come with Lectern, those with Lua alone too: Dialog Log, Flowchart, Original Game Fixes and Story Mode Extras.
`mods/base` and `mods/ui` are parts of Lectern and not of this.

Mods by others get no updates this way. Lectern would have to vouch for them.

## In short

- We publish one signed file with a list, `mods.json`, and a zip for each version of a mod.
- Lectern reads the list once a day with its own check for updates and shows "Update" on the mod's row. It downloads
  nothing until the player says yes.
- The new version is compiled at once and used from the next start of Lectern.
- The version before it stays on the disk, and so does the one inside Lectern. Go Back is a row on the mod's page.
- The signature takes the place of the warning. Whoever can sign can run code on the computer of every player who takes
  the update. The key of the mods needs the same care as the key of Lectern.

Most of it exists. Lectern updates itself with a signed `release.json`, a check once a day, a download with a size and a
SHA-256 and a version kept to go back to (`packages/mcsm_update`, 909 lines).

## The list

```json
{
  "kind": "mods",
  "number": 14,
  "date": "2027-02-03",
  "mods": {
    "combat": [
      {
        "version": "1.3.0",
        "api": 1, "dart": "3.13.5", "lectern": "0.7.0",
        "file": "combat-1.3.0-dart3.13.5.zip", "size": 1830211, "sha256": "…", "url": "…",
        "program": "…",
        "changes": "Swings are easier to read. Friends need help to get up."
      }
    ]
  },
  "withdrawn": [{"mod": "combat", "version": "1.2.0", "why": "It ends Lectern in Episode 5."}],
  "signature": "…"
}
```

| Key | Meaning |
|---|---|
| `kind` | Always `mods`. A list of mods can never pass for a `release.json` or the other way round, whatever key signed it |
| `number` | Goes up with each list. Lectern keeps the highest one it saw and takes no lower one, thus nobody can offer an old list again |
| `mods` | For each mod its versions, one for each pair of `api` and `dart` that still gets builds |
| `lectern` | The lowest Lectern that has all that the mod calls. The interface can grow without a new `api` |
| `sha256` | The hash of the zip, with its scripts, shaders and screens |
| `program` | The hash of `program.dill`, checked again at each start. A mod without a program has no such key |
| `changes` | One or two sentences for the player |
| `withdrawn` | Versions that nobody should use any more |

The signature covers the list without its `signature` key, in the same form as that of `release.json`: JSON with sorted
keys and no white space, Ed25519. The hashes in it cover the files.

### The key

Two ways, both safe against changed files and false servers:

| | The release key signs both | A key of its own for mods |
|---|---|---|
| Keys to keep | One | Two |
| A mod is published | Takes out the key of Lectern each time | Leaves it alone |
| The key is lost to somebody | Both have to be replaced, and a Lectern in use trusts the wrong key until a new version is installed by hand | A new Lectern, signed with the other key, drops it |

Recommended: a key of its own. Mods are published more often, and the release key then stays the one that can repair
everything. `mcsm_update` has a list of the keys that count, as it has for releases. The new key is a line there and in
the private repository beside the other one.

### The place

The GitHub releases of the same repository, with one release under the tag `mods` that is never the latest one. It holds
`mods.json` and the zips. Lectern reads `releases/download/mods/mods.json`. A zip has its version in the name and is
never replaced. `MCSM_MODS_URL` gives another address for a test, as `MCSM_UPDATE_URL` does.

The list goes up last. A player who asks in the middle of an upload then sees the old list with files that exist.

## What the player sees

| Where | What |
|---|---|
| Settings, Game, Check for Updates | Covers Lectern and its mods. Off means no request at all |
| Main page | "Free Combat 1.3.0 is available", in the line that a new Lectern uses. A new Lectern comes first, since it brings newer mods with it |
| Mods page, the mod's row | Status Update |
| The mod's page | A row "Version 1.3.0" with Update. Its panel has the changes, the size and today's version |
| While it works | Downloading with the share, Compiling, then "Used from the next start" with Restart |
| After that | A row "Version 1.2.1" with Go Back |

- A mod that is off shows its update on its own page alone and not on the main page.
- Not Now is just to do nothing. The row stays, and the main page does not show the same version a second time.
- No version is taken without a yes, not even a repair. There is no switch for updates by themselves.
- There is no page "This mod is a program" for them. The first install of Lectern had the same trust.

## What Lectern does

1. It checks the signature, the `kind` and the `number`. It takes the highest version with its own `api` and `dart` and
   a `lectern` that is not above its own, when it is higher than the version in use.
2. After the yes it downloads the zip and checks size and hash.
3. It unpacks into a folder of its own beside the final one, with the same checks of paths and kinds of files as for a
   mod that a player adds. It compares `program.dill` with `program` and the `metadata.yml` with the id and the version
   of the list.
4. It compiles the program. A mod that does not compile here is not taken, and the row says so.
5. It renames the folder and writes down the version. Before this step nothing has changed for the player.
6. The next start uses the new folder. The library of the old version may be in use until then, and Windows cannot
   replace it.

The folders are `updates/mods/<id>/<version>/` in the data folder and not in the player's mods folder. Today a folder
there with the name of one of our mods counts for nothing, and that stays: nobody can put a false Free Combat into a
folder and have it taken for ours.

Each folder keeps the list that brought it. At each start Lectern checks its signature and the hash of `program.dill`
again. When one is wrong, the version inside Lectern runs and the row has the reason.

### Which version runs

The highest one that fits, of the version inside Lectern and the newest one in `updates/mods`, unless the player went
back. A new Lectern usually brings the newer one. It deletes what is older than its own.

A check in the release job makes sure that a Lectern never brings an older version than the list has. A player would
otherwise lose a repair by an update.

## Another Dart version

`program.dill` belongs to one version of Dart, thus a mod for Lectern 0.7 does not run in a Lectern with a newer Dart.

| Case | What happens |
|---|---|
| A new Lectern with a new Dart is installed | It has its mods built for its own Dart. A version in `updates/mods` for the old one no longer fits and is deleted. Options and edits stay |
| An older Lectern, and we still build for it | The list has an entry for its Dart. It gets the update |
| An older Lectern, and we do not build for it any more | The row says "Version 1.4.0 needs Lectern 0.9.0" and leads to the update of Lectern. The mod in use goes on |
| Going back to an older Lectern | That Lectern has its own mods inside and takes the newest entry that fits |

How long we build for an older Dart is a choice at each release. The proposal is only the Dart of the last published
Lectern, since Lectern's own update is one press as well. The list can hold more.

## The way back

- **By the player.** Go Back on the mod's page, used from the next start. One earlier version is kept beside the one
  inside Lectern. The version that he left is not offered again. The next higher one is.
- **After a crash.** The question at the start after an early end gets a third answer when a mod was updated since the
  last clean end: "Go Back to Free Combat 1.2.1". It is the first one and chosen.
- **By us.** We add the version to `withdrawn` and publish the older code again under a higher number. The row and the
  main page say why. The player is asked here too.

What the player made has to survive both directions. This is a rule for the mods and not for Lectern:

- An option that a version does not know stays in the file, as today.
- A file such as `vibrant/edits.yml` keeps its form. A mod that needs a new form writes another file and leaves the old
  one.
- The saves are the normal ones in all versions. A snapshot in the middle of a fight belongs to one version. Another one
  goes on from the last checkpoint instead.
- Recordings name the version and the hash. A replay with another one says so, as today.

## Publishing

1. The version in `metadata.yml` goes up. All our mods get the form 1.2.3.
2. `mcsm mods build` with the tools of the published Lectern and not with those of a checkout. Then a new command, `mcsm
   mods pack`, which makes the zip and runs the checks of an install on it.
3. The mod's own checks: the recordings of the fights for Free Combat, the frames of the capture lists for the other
   two, in the published Lectern on macOS, Linux and Windows.
4. A script beside `release_json.dart` writes the next list from the last one and the new zips and signs it with the key
   from the environment.
5. A try with `MCSM_MODS_URL` against a folder on this computer: update, restart, go back.
6. The zips go up, then the list.

Steps 4 and 6 are the owner's or done at his word.

## Dangers

| Danger | What stands against it |
|---|---|
| A false server or a changed file on the way | The signature and the hashes |
| An old list with a known fault is offered again | `number` |
| A list of releases is passed off as one of mods | `kind`, and a key for each |
| Another program changes a file on the disk | The hash of the program at each start. A program that can do that can also replace Lectern itself |
| The key is stolen | A new Lectern without it. Until then nothing protects those who say yes. The list of keys in Lectern can hold a second key that is kept elsewhere, for that day |
| A bad version of ours | The question before, the version kept, the answer after a crash, `withdrawn` |
| GitHub learns who has which mod | One file for all is asked once a day. A zip is asked only after a yes |

## The work

| Part | Change |
|---|---|
| `mcsm_update` | `ModsInfo` beside `ReleaseInfo`, the check with a second address, the keys. Download and signature as they are |
| `mcsm_paths` | The folder of a mod of ours is chosen by version in one place. Today `PlayerMods`, `ModPrograms.folderOf` and `ShippedPrograms` each take Lectern's own folder, and HDR and Vibrant Visuals are found by a pointer in the game folder |
| Player | The rows, the line on the main page, the third answer after a crash |
| `mcsm` | `mods pack` |
| Release job | The version check. Mods without a compiled library compile on the player's computer, as those of others do |
| Tests | A server on this computer: a good update, a wrong signature, a lower number, a wrong hash, a full disk, no connection, a mod for another Dart, going back, a new Lectern over a kept version |

It starts when HDR, Vibrant Visuals and Free Combat are files in a published Lectern. Before that there is nothing to
replace.

## For the owner to decide

1. A key of its own for the mods, or the release key for both. Recommended: its own.
2. The releases of the same repository under the tag `mods`. Recommended: yes. They need a public repository, as
   Lectern's own updates do.
3. Builds for the Dart of the last published Lectern alone, or for one more. Recommended: the last one.
4. No update without a yes, not even for a withdrawn version. Recommended: yes.

## Not checked

Nothing here was tried. Read from the code: the updater, its signature, the choice of the folders of our mods. The size
in the example is made up.