# The script views without Java

**Question.** The Dart decompiler in `packages/telltale` (`decompileLua`) replaces unluac 1.2.2 (Java, the fork
HansWessels/unluac at `1b2bfed`) for the slices' script views. Does it give unluac's text for every script that the
games ship?

**Answer.** Yes. The installs hold 1,256 distinct Lua 5.2 chunks (S1 750, S2 506, every copy of every archive), and
the port's text of each is byte-identical to unluac's: 1,256 identical, 0 different, 0 failed. No view needed a
listed difference or the compile-back check. The fixture of the install test `decompile_gamedata_test` holds the
hashes of unluac's views.

**Files.**
- `extract_scripts.dart`: every distinct decrypted chunk of an install into `<out>/<sha256>.luac`.
- `differential.dart`: the port's text of each chunk against unluac's `<dir>/view/<sha256>.lua`, with the counts.
- `view_hashes.dart`: the fixture `packages/telltale/test/fixtures/decompile/unluac_views.txt`.

**Run.** From the repository root, with a JDK and unluac built at `1b2bfed` into `unluac.jar`:
```sh
R=$MCSM_DATA/work/unluac-ref
dart run research/2026-12-03/unluac/extract_scripts.dart s1 $R/s1/luac
dart run research/2026-12-03/unluac/extract_scripts.dart s2 $R/s2/luac
for s in s1 s2; do mkdir -p $R/$s/view; for f in $R/$s/luac/*.luac; do
  java -jar unluac.jar "$f" > "$R/$s/view/$(basename "$f" .luac).lua"; done; done
dart run research/2026-12-03/unluac/differential.dart $R/s1 $R/s2
dart run research/2026-12-03/unluac/view_hashes.dart packages/telltale/test/fixtures/decompile/unluac_views.txt $R/s1 $R/s2
```
