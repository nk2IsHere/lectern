# SP3f: Integration and Acceptance Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make D1 (the treehouse opening to the first choice) play in real time with audio and the S1 look the way the shipped game does, then accept it against the event log and the public footage.

**Architecture:**
- Footage research (`research/2026-10-11/sp3f/`) found five gaps between our D1 and the shipped game:
  - **REPORT-opening:** `Chore::Play` substitutes the chore's **master cut**.
  - **REPORT-camera-fov:**
    - the exe projects a **vertical FoV·scale·π/240**;
    - S1 forces a 16:9 viewport.
  - **REPORT-attachments:**
    - `ChoreAgent::Attachment` **re-parents** props (Jesse's sword) through `Scene: Location Info`;
    - skeleton-less agents' **prop clips** are dropped by the converter.
- Each gap gets a task, in the package that owns the rule:
  - `mcsm_chore`: the engine rules;
  - `mcsm_convert` / `tools/mcsm`: the slice;
  - `apps/mcsm_player`: binding and presentation;
  - `mcsm_audio_out`: the real-time fill.
- A final task adds the footage's choice path to the D1 driver, runs the acceptance and writes the report.

**Tech Stack:**
- Dart 3 pure packages (`mcsm_chore`, `mcsm_runtime`, `mcsm_convert`, `telltale`);
- Flutter macOS (`apps/mcsm_player`, `mcsm_audio_out`, `mcsm_slice_scene`) with flutter_scene 0.24.3 (pinned) and flutter_soloud 5.2.0;
- Python 3 (anaconda, for the footage registration script).

**Spec:** `docs/superpowers/specs/2026-10-10-sp3-runtime-design.md`, row 3f: "Integration: the D1 target in real time with audio and the look; acceptance against the event log and footage; report".

**Research (the authority for each rule):**
- `research/2026-10-11/sp3f/REPORT-opening.md` (OPN): master cuts, the opening timeline, footage t0 = 253.62.
- `research/2026-10-11/sp3f/REPORT-camera-fov.md` (FOV): projection axis, 16:9, the lens table and test values.
- `research/2026-10-11/sp3f/REPORT-attachments.md` (ATT): the attach mechanism, re-parenting, prop clips, look-at targets.

## Global Constraints

- **Data output only under `/Volumes/external/mcsm-data/`.** Never touch other files on that drive.
- **Never commit game files or anything extracted or converted from them.** That covers renders, captures, footage frames and WAVs. Stage files by explicit path.
- **Builds and Flutter tests run only on the APFS toolchain image.** `apps/mcsm_player/tool/sync.sh` mirrors the repo there; `export PATH=/Volumes/mcsm-toolchain/flutter/bin:$PATH PUB_CACHE=/Volumes/mcsm-toolchain/pub-cache`. GPU tests are integration tests: `flutter test integration_test/<f>.dart -d macos`.
- **Package boundaries:**
  - `telltale`, `mcsm_chore`, `mcsm_runtime`, `mcsm_audio` and `mcsm_look` are pure Dart (no Flutter, no FFI).
  - Flutter lives only in `mcsm_audio_out`, `mcsm_look_scene`, `mcsm_slice_scene` and the apps.
- **Pins:** flutter_scene 0.24.3; flutter_soloud 5.2.0.
- **Errors:** unsupported or missing data is a named warning or engine problem, never silent and never a crash.
- **Docs:**
  - Format facts go in `docs/formats/` with [LOCAL]/[SRC]/[EXE] tags.
  - Project memory goes in `docs/memory/` and the CLAUDE.md index.
- **Commits:**
  - No pushes, no PRs.
  - Commit messages end with `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`.
  - Test gates run from script files in the plan workspace with `set -e -o pipefail`, never `bash -c`.
- **Converter tag:** bump the tag in `tools/mcsm/lib/src/slice_job.dart` (`'converter': …`) whenever the slice output changes: `3f-r1` (Task 3), `3f-r2` (Task 5). Re-slice the treehouse after each:
  ```
  cd /Users/nk2/Desktop/mcsm/tools/mcsm && dart run bin/mcsm.dart slice --install=/Users/nk2/Desktop/mcsm/s1 --scene=adv_forestTreehouse.scene --out=/Volumes/external/mcsm-data/converted/s1
  ```
  Check the exact flags with `dart run bin/mcsm.dart slice --help` first.

## Review Focus

1. **A chore whose master-cut resource is disabled, or whose embedded chore is absent from the JSON.** The engine must play the file's top level and report a named problem, not crash or play nothing. → Task 2, test "a master-cut resource without an embedded chore falls back to the top level with a problem".
2. **An attachment whose target bone doesn't exist on the target agent** (wrong Symbol, or a skeleton-less target). The binding must leave the node where it is and log once, not throw or orphan the node. → Task 4, test "an unknown bone leaves the node in place and logs once".
3. **A real-time window that is not 16:9, or is resized mid-run.** The scene must stay centred in a 16:9 viewport with black bars, and the receivers' screen size must be the viewport's. → Task 1, test "letterbox and pillarbox rects".
4. **Shutdown while the render isolate is pushing audio.** Disposing the output must stop the isolate's fill loop before the stream is stopped, with no crash and no push after dispose. → Task 6, test "the fill loop stops on dispose and never pushes after".
5. **Colour property tracks mixed at equal priority, or with an additive layer.** The result must lerp per component and clamp alpha to [0, 1] when drawn. → Task 3, test "colour values blend per component; the overlay clamps alpha".

---

## File Structure

| File | Task | Responsibility |
|---|---|---|
| `apps/mcsm_player/lib/src/binding/camera.dart` (modify) | 1 | flutter_scene camera from a `CameraView`: vertical FoV·π/240 |
| `apps/mcsm_player/lib/src/app/viewport.dart` (create) | 1 | `viewport169(Size)`: the forced 16:9 rect (FOV §1.3) |
| `apps/mcsm_player/lib/src/app/realtime_mode.dart` (modify) | 1, 3 | the painter draws into the 16:9 rect with bars, plus the overlay |
| `packages/mcsm_chore/lib/src/model.dart` (modify) | 2, 3 | `ChoreData.masterCut`; Color values |
| `packages/mcsm_chore/lib/src/engine.dart` (modify) | 2, 4, 5 | play substitutes the master cut; attach events; prop clips |
| `packages/mcsm_runtime/lib/src/runtime.dart` (modify) | 2, 4 | `chore_start` logs the cut; attachment → `Scene: Location Info` |
| `packages/mcsm_chore/lib/src/mixer.dart` (modify) | 3 | Color lerp in property mixing |
| `packages/mcsm_convert/lib/src/slice/slice_walk.dart` (modify) | 3, 5 | overlay scenes' agents; skeleton-less animation bindings |
| `tools/mcsm/lib/src/slice_job.dart` (modify) | 3, 5 | overlay scene list; prop-clip sidecars; converter tag |
| `apps/mcsm_player/lib/src/binding/overlay.dart` (create) | 3 | `overlayColor(props)`: the `ui_overlay` fade colour |
| `packages/mcsm_slice_scene/lib/src/capture.dart` (modify) | 3 | `renderOffscreen(…, afterRender)` |
| `packages/mcsm_chore/lib/src/chore_inst.dart` (modify) | 4 | attachment resolution per agent instance |
| `apps/mcsm_player/lib/src/binding/scene_binding.dart` (modify) | 4 | re-parenting on `Scene: Location Info` |
| `packages/mcsm_chore/lib/src/location_info.dart` (create) | 4 | `LocationInfo` parse/encode |
| `packages/mcsm_convert/lib/src/anim/anim_convert.dart` (modify) | 5 | `convertPropAnimationS1` (sidecar only) |
| `packages/mcsm_chore/lib/src/clip.dart`, `slice_index.dart` (modify) | 5 | sidecar-only clips; `SliceIndex.propClip` |
| `packages/mcsm_audio_out/lib/src/fill_loop.dart` (create) | 6 | `FillLoop`: keeps rendered − consumed ≥ lead |
| `packages/mcsm_audio_out/lib/src/render_isolate.dart`, `output.dart` (modify) | 6 | the fill loop runs in the render isolate and pushes through `SoLoudIsolate` |
| `packages/mcsm_runtime/lib/src/d1/driver.dart` (modify) | 7 | `D1Pick`: the footage's choice path |
| `apps/mcsm_player/lib/src/app/args.dart` (modify) | 7 | `--choice=<i>@<t>` |
| `research/2026-10-11/sp3f/accept.py` (create) | 7 | footage/capture frame pairs and registration at matched times |
| `docs/reports/2026-10-11-sp3f-integration.md` (create) | 7 | the report |

---

### Task 1: Camera projection and the 16:9 viewport

**Files:**
- Modify: `apps/mcsm_player/lib/src/binding/camera.dart`
- Create: `apps/mcsm_player/lib/src/app/viewport.dart`
- Modify: `apps/mcsm_player/lib/src/app/realtime_mode.dart` (`_ScenePainter.paint`)
- Modify: `apps/mcsm_player/lib/src/app/session.dart` (only if `setScreen` needs the viewport size)
- Test: `apps/mcsm_player/test/binding/camera_test.dart`, `apps/mcsm_player/test/app/viewport_test.dart`
- Docs: `docs/formats/visual.md` ("Cameras"); `docs/formats/narrative.md` (KeyframedValue hold for Handle<PropertySet>, 0x8ad840)

**Interfaces:**
- Consumes: `CameraView(agent, fovDegrees)`. `fovDegrees` keeps its CameraGetFOV meaning, FoV × scale; the composer uses it.
- Produces:
  - `const fovRadiansPerDegree = math.pi / 240` (camera.dart);
  - `Rect viewport169(Size size)` (viewport.dart).

- [ ] **Step 1: Write the failing tests**

In `camera_test.dart`, replace the FOV expectation and add the lens-table values (FOV §5):

```dart
    expect(c.fovRadiansY, closeTo(30 * math.pi / 240, 1e-9));
```

and a new test:

```dart
  test('vertical FoV = Field of View × π/240 (0x5f4320): the 70 mm lens '
      '(34.3472°) renders 25.7604° vertical, 85 mm 21.4187°', () {
    final cam = Node(name: 'cam_A');
    final b = SceneBinding(Node(name: 's')..add(cam), agents: {'cam_A'},
        log: (_) {});
    for (final (fov, v) in [(34.3472, 25.7604), (28.5583, 21.4187),
        (50.0, 37.5)]) {
      final c = sceneCamera(b, CameraView('cam_A', fov))!;
      expect(c.fovRadiansY * 180 / math.pi, closeTo(v, 1e-3));
    }
  });
```

Create `apps/mcsm_player/test/app/viewport_test.dart`:

```dart
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/app/viewport.dart';

void main() {
  test('16:9 within 0.01 fills the window (0x489720)', () {
    expect(viewport169(const Size(1280, 720)), const Rect.fromLTWH(0, 0, 1280, 720));
    expect(viewport169(const Size(1283, 720)), const Rect.fromLTWH(0, 0, 1283, 720));
  });
  test('letterbox and pillarbox rects: centred, 16:9', () {
    // Taller than 16:9 → letterbox (bars top and bottom).
    final l = viewport169(const Size(1000, 1000));
    expect(l.width, 1000);
    expect(l.height, closeTo(562.5, 1e-9));
    expect(l.top, closeTo((1000 - 562.5) / 2, 1e-9));
    // Wider → pillarbox.
    final p = viewport169(const Size(2000, 720));
    expect(p.height, 720);
    expect(p.width, closeTo(1280, 1e-9));
    expect(p.left, closeTo(360, 1e-9));
  });
}
```

- [ ] **Step 2: Run them to watch them fail**

Create the gate script `<workspace>/t1-red.sh`:

```zsh
#!/bin/zsh
set -o pipefail
export PATH=/Volumes/mcsm-toolchain/flutter/bin:$PATH PUB_CACHE=/Volumes/mcsm-toolchain/pub-cache
cd /Users/nk2/Desktop/mcsm && A=$(apps/mcsm_player/tool/sync.sh)
cd $A && flutter test test/binding/camera_test.dart test/app/viewport_test.dart
```

Run it.
Expected: FAIL. The camera test expects `30·π/240` and gets `30·π/180`. The viewport test fails to load (`viewport169` is undefined).

- [ ] **Step 3: Implement**

In `camera.dart`:

```dart
import 'dart:math' as math;
…
/// The exe's projection angle per degree of `Field of View × Field of View
/// Scale` (0x5f4320: × π/240 = 0.0130899698, a vertical angle; FOV §1.2).
const fovRadiansPerDegree = math.pi / 240;
…
    fovRadiansY: view.fovDegrees * fovRadiansPerDegree,
```

Keep `telltaleCamera(…)` for eye, target and up, and stop using its `fovDegrees` for the angle. Update the doc comment: "the director's FoV × scale, rendered as the exe does: vertical, × π/240".

Create `viewport.dart`:

```dart
import 'dart:ui';

/// S1 forces a 16:9 viewport (`RenderForce_16_by_9_AspectRatio(true)`,
/// 0x489720): within 0.01 of 16:9 the window is the viewport; else it is
/// pillarboxed (wider) or letterboxed (taller), centred (FOV §1.3).
Rect viewport169(Size size) {
  const a = 16 / 9;
  final r = size.width / size.height;
  if ((r - a).abs() <= 0.01) return Offset.zero & size;
  if (r > a) {
    final w = size.height * a;
    return Rect.fromLTWH((size.width - w) / 2, 0, w, size.height);
  }
  final h = size.width / a;
  return Rect.fromLTWH(0, (size.height - h) / 2, size.width, h);
}
```

In `_ScenePainter.paint`:
- compute `final vp = viewport169(size)`;
- fill the whole canvas black (`canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF000000))`);
- call `onSize?.call(vp.width * ratio, vp.height * ratio)`;
- render with `scene.render(c, canvas, viewport: vp)`.

- [ ] **Step 4: Run them to watch them pass**

Run `<workspace>/t1-red.sh`.
Expected: PASS (the camera tests and the 2 viewport tests).

- [ ] **Step 5: Docs**

Replace the axis sentence in `docs/formats/visual.md` "Cameras" with FOV §6 item 3's text:

> `Field of View` × `Field of View Scale` (degrees) is applied as a vertical angle of FoV·scale·π/240 rad (0.75×), with aspect = `Aspect Ratio` if > 0, else the viewport, which S1 forces to 16:9 [EXE 0x5f4320, 0x672740, 0x489720; footage 25.75° vs 25.76° at 70 mm].

Add the lens note: "CameraLens.lua writes the full-frame diagonal angle `fToFov(f)` into `Field of View` every frame on the current camera" [LOCAL CameraLens.lua]. Add to the KeyframedValue notes in `docs/formats/narrative.md`: "Handle<PropertySet> also holds its first key before it (0x8ad840), and an empty track outputs weight 0 (0x8ad872)" [EXE].

- [ ] **Step 6: Commit**

```bash
git add apps/mcsm_player/lib/src/binding/camera.dart apps/mcsm_player/lib/src/app/viewport.dart apps/mcsm_player/lib/src/app/realtime_mode.dart apps/mcsm_player/test/binding/camera_test.dart apps/mcsm_player/test/app/viewport_test.dart docs/formats/visual.md docs/formats/narrative.md
git commit -m "3f: the exe's projection — vertical FoV·scale·π/240 (FOV §1.2) and the forced 16:9 viewport with bars (§1.3)

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 2: Master-cut substitution

**Files:**
- Modify: `packages/mcsm_chore/lib/src/model.dart` (`ChoreData`)
- Modify: `packages/mcsm_chore/lib/src/engine.dart` (`ChoreEngine.play`)
- Modify: `packages/mcsm_runtime/lib/src/runtime.dart` (`playChore` logs the cut)
- Test: `packages/mcsm_chore/test/engine_test.dart`, `packages/mcsm_chore/test/engine_data_test.dart`, `packages/mcsm_runtime/test/d1_data_test.dart`
- Also update every other data test that asserts `cs_treeHouse_1` times. Find them with `grep -rln "cs_treeHouse_1" packages/*/test apps/*/test apps/*/integration_test`. Each such time moves by +4.5 s (OPN §7.5).
- Docs: `docs/formats/narrative.md` line ~154 (OPN §3, the suggested replacement text, verbatim)

**Interfaces:**
- Produces:
  - `(ChoreData, String?) get masterCut`: the chore `Chore::Play` runs (OPN §3), i.e. the first resource with `flags & 0x4000` that has an `embeddedChore`, else `this`; the String is a problem when a 0x4000 resource has no embedded chore;
  - `ChoreEngine.play` plays `d.masterCut`;
  - `Controller` is unchanged;
  - `ChoreEngine.lastCut`: `String?`, the master cut's name for the last `play` (null when none);
  - the runtime's `chore_start` event gains `'cut': <name>` when substituted.
- Nested instancing (`ChoreInst._nest`) does NOT substitute (OPN §3, 0x6ede50).

- [ ] **Step 1: Write the failing tests** (`engine_test.dart`)

```dart
  group('master cuts (Chore::Play 0x6eda60 → GetMasterCut 0x6ec000)', () {
    // The file's own top level: Reuben visible true. The embedded master cut
    // (flags 0x5000): Reuben visible false, and 3 s long.
    Map<String, Object?> top({bool enabled = true, bool embed = true}) =>
        chore('c.chore', 2, [
          resource(resName: '3333333333333333', agentResource: true,
              flags: 0x8, priority: 100000, values: [
            kv('bool', 'Runtime: Visible', [sample(0, true, 1)]),
          ]),
          resource(resName: '4444444444444444', flags: 0x5000,
              enabled: enabled, embedded: true,
              embeddedChore: embed ? chore('(Post Ratings) c.chore', 3, [
                resource(resName: '5555555555555555', agentResource: true,
                    flags: 0x8, priority: 100000, values: [
                  kv('bool', 'Runtime: Visible', [sample(0, false, 1)]),
                ]),
              ], [('Reuben', [0])]) : null),
        ], [('Reuben', [0])]);

    test('play runs the first 0x4000 resource\'s embedded chore: its '
        'length, agents and keys', () {
      fx.chore('c.chore', top());
      final e = engine();
      final c = e.play('c.chore');
      expect(c.length, 3);
      expect(e.lastCut, '(Post Ratings) c.chore');
      e.advance(0);
      expect(e.evaluate()['Reuben']!.properties['Runtime: Visible'], false);
    });

    test('a disabled master-cut resource still substitutes (mbEnabled is '
        'not tested, 0x6ec000)', () {
      fx.chore('c.chore', top(enabled: false));
      expect(engine().play('c.chore').length, 3);
    });

    test('a master-cut resource without an embedded chore falls back to the '
        'top level with a problem', () {
      fx.chore('c.chore', top(embed: false));
      final e = engine();
      expect(e.play('c.chore').length, 2);
      expect(e.lastCut, isNull);
      expect(e.problems.where((p) => p.contains('master cut')), isNotEmpty);
    });

    test('a nested chore plays its own top level, not its master cut '
        '(0x6ede50)', () {
      fx.chore('c.chore', top());
      fx.chore('outer.chore', chore('outer.chore', 2, [
        resource(file: 'c.chore', typeCrc: TypeCrc.chore, resLength: 2,
            values: [kv('float', 'Time', [sample(0, 0.0), sample(2, 1.0)])]),
      ], [('Reuben', [0])]));
      final e = engine()..play('outer.chore');
      e.advance(0);
      expect(e.evaluate()['Reuben']!.properties['Runtime: Visible'], true);
    });
  });
```

Check how the fixture's `chore(…)` serialises an agent list for an embedded chore. If `resource(embeddedChore:)` needs the root map rather than a `file()` wrapper, pass `chore(…)` as is; that is what the helper's `$extra.embedded` expects.

Add the data assertion to `engine_data_test.dart`:

```dart
  test('cs_treeHouse_1 plays its (Post Ratings) master cut: 17.95 s, the '
      'crane on cam_cutsceneChore at (7.616, 2.283, 36.716) at t = 0 '
      '(OPN §2.1)', () {
    final e = ChoreEngine(SliceIndex(slicePath));
    final c = e.play('env_forestTreehouse_cs_treeHouse_1.chore', priority: 9900);
    expect(c.length, closeTo(17.95, 1e-3));
    expect(e.lastCut, '(Post Ratings) env_forestTreehouse_cs_treeHouse_1.chore');
    e.advance(0);
    final m = e.evaluate()['cam_cutsceneChore']!.mover!;
    expect(m.translation.x, closeTo(7.616, 1e-3));
    expect(m.translation.y, closeTo(2.2828, 1e-3));
    expect(m.translation.z, closeTo(36.7163, 1e-3));
  }, skip: sliceSkip);
```

Use the file's existing slice support names: `slicePath`/`sliceSkip`, or whatever `test/support/slice.dart` exports.

Update `packages/mcsm_runtime/test/d1_data_test.dart` to OPN §7.5/§7.6. Times are runtime seconds from the Exchange start; keep the existing `2 * frame + 1e-9` tolerance.
- `line_start` 367346032 (speaker NARRATOR) at 2.355.
- No `line_start` for 367346012 (the cut narrator line, OPN §1).
- `line_start` 367345665 at 10.53.
- `camera` cam_olivia_OTS at 12.766.
- `choices` at 17.95.
- The `chore_start` for `env_forestTreehouse_cs_treeHouse_1.chore` carries `cut` = `(Post Ratings) env_forestTreehouse_cs_treeHouse_1.chore`.
- The timer stays at about 7.0.

- [ ] **Step 2: Run them to watch them fail**

`<workspace>/t2-red.sh`:

```zsh
#!/bin/zsh
set -o pipefail
cd /Users/nk2/Desktop/mcsm/packages/mcsm_chore && dart test test/engine_test.dart test/engine_data_test.dart
cd /Users/nk2/Desktop/mcsm/packages/mcsm_runtime && dart test test/d1_data_test.dart
```

Expected: FAIL. `lastCut` is undefined, so the test file fails to compile. Once it compiles, the data test fails with length 13.45.

- [ ] **Step 3: Implement**

In `model.dart`, on `ChoreData`:

```dart
  /// `Chore::GetMasterCut` (0x6ec000): the first resource with mFlags &
  /// 0x4000 (master cut; mbEnabled not tested) — its embedded chore — else
  /// this chore. A cut chore (mFlags & 0x40) would redirect to its owner; the
  /// slice holds no owner links, so it plays as itself (OPN §3).
  (ChoreData, String?) get masterCut {
    for (final r in resources) {
      if (r.flags & 0x4000 == 0) continue;
      final e = r.embeddedChore;
      return e == null ? (this, 'master cut ${r.nameCrc} has no embedded chore') : (e, null);
    }
    return (this, null);
  }
```

In `ChoreEngine`:

```dart
  /// The master cut the last [play] substituted, by name (null: none).
  String? lastCut;
```

In `play`, after the null check:

```dart
    final (cut, problem) = d.masterCut;
    if (problem != null) problems.add('$chore: $problem');
    lastCut = identical(cut, d) ? null : cut.name;
    final c = Controller(length: cut.length, endPause: cut.endPause, priority: priority);
    final inst = ChoreInst(cut, controller: c, remap: remap, sceneAgent: …, loader: slice.chore);
```

`ChoreInst._nest` keeps loading by file (`_loader`), so nested chores never substitute.

In `Runtime.playChore`, add the cut to the log entry:

```dart
    final c = engine.play(file, priority: priority)…;
    log.add(time, 'chore_start', {'file': file, 'priority': priority,
        if (engine.lastCut case final cut?) 'cut': cut});
```

- [ ] **Step 4: Run them to watch them pass, then the packages' suites**

Run `<workspace>/t2-red.sh`, then `cd packages/mcsm_chore && dart test` and `cd packages/mcsm_runtime && dart test`.
Expected: PASS. Fix any other data test that encodes `cs_treeHouse_1`'s top-level times: shift its times by +4.5 and keep its meaning. Ledger each.

- [ ] **Step 5: Docs and commit**

Replace narrative.md's "editor-only" sentence with OPN §3's suggested text, verbatim.

```bash
git add packages/mcsm_chore/lib/src/model.dart packages/mcsm_chore/lib/src/engine.dart packages/mcsm_runtime/lib/src/runtime.dart packages/mcsm_chore/test/engine_test.dart packages/mcsm_chore/test/engine_data_test.dart packages/mcsm_runtime/test/d1_data_test.dart docs/formats/narrative.md
git commit -m "3f: Chore::Play substitutes the master cut (GetMasterCut 0x6ec000); nested chores don't; D1 data at master time (OPN)

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 3: Colour property values and the `ui_overlay` fade

**Files:**
- Modify: `packages/mcsm_chore/lib/src/model.dart` (`_value`: `Color` → `List<double>` rgba; `Control.floats`-style per-component curves for Color)
- Modify: `packages/mcsm_chore/lib/src/engine.dart` (`_FloatValues`/prop mixing: lerp Color lists per component)
- Modify: `packages/mcsm_convert/lib/src/slice/slice_walk.dart` (`walk(sceneName, {overlayScenes})`)
- Modify: `tools/mcsm/lib/src/slice_job.dart` (pass `overlayScenes: ['ui_overlay.scene']` when the boot resolves it; manifest agents carry `'scene'`; tag `3f-r1`)
- Create: `apps/mcsm_player/lib/src/binding/overlay.dart`
- Modify: `packages/mcsm_slice_scene/lib/src/capture.dart` (`afterRender`)
- Modify: `apps/mcsm_player/lib/src/app/realtime_mode.dart`, `capture_mode.dart`, `session.dart` (draw the overlay)
- Test: `packages/mcsm_chore/test/engine_test.dart`, `packages/mcsm_convert/test/slice/slice_walk_test.dart` (or the existing slice-walk test file; find it with `ls packages/mcsm_convert/test`), `apps/mcsm_player/test/binding/overlay_test.dart`

**Interfaces:**
- Consumes:
  - Task 2's master cut. It plays `ui_overlay_fadeIn.chore`, nested and stretched over 0–3.679, on agent `ui_overlay` (OPN §1, §7.4).
- Produces:
  - Color property values are `List<double>` [r, g, b, a] in the chore output.
  - `SliceIndex.agent('ui_overlay')` resolves; the manifest entry carries `'scene': 'ui_overlay.scene'`.
  - `Color? overlayColor(Object? Function(String key) props)`.
  - `renderOffscreen(…, {void Function(Canvas, Rect)? afterRender})`.
  - `Session.drawOverlay(Canvas, Rect)`.

- [ ] **Step 1: Write the failing tests**

`engine_test.dart`:

```dart
  test('colour values blend per component; the overlay clamps alpha', () {
    fx.chore('c.chore', chore('c.chore', 1, [
      resource(resName: '3333333333333333', agentResource: true, flags: 0x8,
          priority: 100, values: [
        kv('Color', 'Text Background Color', [
          sample(0, {'r': 0.0, 'g': 0.0, 'b': 0.0, 'alpha': 1.0}, 2),
          sample(1, {'r': 1.0, 'g': 0.5, 'b': 0.0, 'alpha': 0.0}, 2),
        ]),
      ]),
    ], [('Reuben', [0])]));
    final e = engine()..play('c.chore');
    e.advance(0);
    e.evaluate();
    e.advance(0.5);
    final c = e.evaluate()['Reuben']!.properties['Text Background Color'] as List;
    expect(c, [closeTo(0.5, 1e-6), closeTo(0.25, 1e-6), 0.0, closeTo(0.5, 1e-6)]);
  });
```

Check the slice's Color JSON shape before fixing the sample map's keys. Find it in a chore with `Text Background Color` or `Light Color`:

```
grep -o '"KeyframedValue<Color>"' -m1 /Volumes/external/mcsm-data/converted/s1/slices/adv_forestTreehouse/json/chore/ui_overlay_fadeIn.chore.json
```

Then look at one `mValue`, and match the parser to it: keys `r`, `g`, `b`, `alpha`, or a list. Ledger the shape.

Write `overlay_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_player/src/binding/overlay.dart';

void main() {
  test('the overlay is Text Background Color while Runtime: Visible; alpha '
      'clamped to [0, 1]; hidden or absent → null', () {
    expect(overlayColor((k) => switch (k) {
      'Runtime: Visible' => true,
      'Text Background Color' => [0.0, 0.0, 0.0, 1.0],
      _ => null,
    })!.a, 1.0);
    expect(overlayColor((k) => switch (k) {
      'Runtime: Visible' => true,
      'Text Background Color' => [0.0, 0.0, 0.0, 1.4],
      _ => null,
    })!.a, 1.0);
    expect(overlayColor((k) => k == 'Runtime: Visible' ? false : null), isNull);
    expect(overlayColor((_) => null), isNull);
  });
}
```

Slice-walk test: walking a synthetic scene with `overlayScenes: ['ui_x.scene']` lists `ui_x.scene`'s non-scene agents after the main scene's, each with `scene == 'ui_x.scene'`. The overlay scene's own scene agent is not listed. Mirror the existing slice-walk test's fixture style; find it with `grep -rln "SliceWalk(" packages/mcsm_convert/test`.

- [ ] **Step 2: Run them to watch them fail**

`<workspace>/t3-red.sh` runs the three test files: `dart test` for the pure packages, and the synced `flutter test` for the app.
Expected: FAIL. The Color value comes out as the raw map or a step value; `overlayColor` is undefined; `overlayScenes` is an unknown parameter.

- [ ] **Step 3: Implement**

- **`model.dart` `_value`:** map `type == 'Color'` to `[r, g, b, a]` doubles from the JSON shape found in Step 1.
- **Color curves:** give `Control` a `List<Curve<double>>? colors` built per component (`r, g, b, a`) the way Transform translation curves are built (`model.dart` lines ~98–110). Evaluating a Color control samples the four.
- **The mixer** (`engine.dart` `_FloatValues.lerp` and the property mix): when both values are `List<double>` of length 4, lerp per component; otherwise keep today's behaviour.
- **`slice_walk.dart`:** add `List<String> overlayScenes = const []` to `walk`.
  - `add(each, null)` after the main scene, so its props and chores are walked.
  - After building `agents`, append each overlay scene's raw agents through the same `_agent(...)`, skipping the agent named like the overlay scene file.
  - Give `SliceAgent` a `final String? scene` (null for the main scene's agents).
- **`slice_job.dart`:**
  - pass `overlayScenes: ['ui_overlay.scene']` when `vfs.resolve('ui_overlay.scene') != null`;
  - write `'scene': a.scene` into each manifest agent that has one;
  - make sure the fscene writer skips overlay agents: they have no transform in the 3D scene, so check `slice_scene.dart`'s agent loop and filter `a.scene != null`;
  - set the tag to `3f-r1`.
- **`overlay.dart`:**

```dart
import 'dart:ui';

/// `ui_overlay` (ui_overlay.scene, render priority 150): a full-screen quad of
/// `Text Background Color` while `Runtime: Visible` (OPN §7.4); drawn over
/// the scene in display space, as the exe blends in gamma space.
Color? overlayColor(Object? Function(String key) props) {
  if (props('Runtime: Visible') != true) return null;
  final c = props('Text Background Color');
  if (c is! List || c.length < 4) return null;
  double ch(int i) => (c[i] as num).toDouble().clamp(0.0, 1.0);
  return Color.from(alpha: ch(3), red: ch(0), green: ch(1), blue: ch(2));
}
```

- **`Session.drawOverlay(Canvas canvas, Rect rect)`:** take the props from `runtime.properties('ui_overlay')`. If `overlayColor(…)` isn't null, `canvas.drawRect(rect, Paint()..color = it)`.
- **Call it from:**
  - the painter, after `scene.render`, with the 16:9 rect;
  - capture, through the new `afterRender` callback that `renderOffscreen` calls after `scene.render`.

- [ ] **Step 4: Re-slice, run them to watch them pass**

Bump the tag and re-slice the treehouse (Global Constraints). Then run `<workspace>/t3-red.sh` plus the package suites.
Expected: PASS. `manifest.json` lists `ui_overlay` with `scene: ui_overlay.scene`.

Run a D1 capture at t = 0.5, 2.0, 3.5 and 5.0:

```
apps/mcsm_player/tool/run.sh 300 --slice=… --capture=/Volumes/external/mcsm-data/reports/3f/t3 --at=0.5,2,3.5,5 --audio=off
```

Build the release app first with `flutter build macos --release` on the image. Mean luma should rise monotonically, and frame 5.0 should not be black. Record the luma values in the ledger.

- [ ] **Step 5: Commit**

```bash
git add packages/mcsm_chore/lib/src/model.dart packages/mcsm_chore/lib/src/engine.dart packages/mcsm_chore/test/engine_test.dart packages/mcsm_convert/lib/src/slice/slice_walk.dart packages/mcsm_convert/test tools/mcsm/lib/src/slice_job.dart apps/mcsm_player/lib/src/binding/overlay.dart apps/mcsm_player/test/binding/overlay_test.dart packages/mcsm_slice_scene/lib/src/capture.dart apps/mcsm_player/lib/src/app/realtime_mode.dart apps/mcsm_player/lib/src/app/capture_mode.dart apps/mcsm_player/lib/src/app/session.dart
git commit -m "3f: Color property values (per-component lerp); ui_overlay.scene agents in the slice (converter 3f-r1); the overlay fade drawn over the scene

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

Stage only the test files you changed under `packages/mcsm_convert/test`.

---

### Task 4: Attachments and re-parenting

**Files:**
- Create: `packages/mcsm_chore/lib/src/location_info.dart`, exported from `mcsm_chore.dart`
- Modify: `packages/mcsm_chore/lib/src/chore_inst.dart` (resolve each agent instance's attachment)
- Modify: `packages/mcsm_chore/lib/src/engine.dart` (emit `AttachmentEvent` on play; detach on stop when `!leaveAttached`)
- Modify: `packages/mcsm_runtime/lib/src/runtime.dart` (`AttachmentEvent` → `properties(agent).set('Scene: Location Info', …)`)
- Modify: `apps/mcsm_player/lib/src/binding/scene_binding.dart` (re-parent on change)
- Test: `packages/mcsm_chore/test/chore_inst_test.dart`, `packages/mcsm_chore/test/engine_data_test.dart`, `apps/mcsm_player/test/binding/binding_test.dart`
- Docs: `docs/formats/narrative.md` (ATT §7 Docs bullets)

**Interfaces:**
- Produces:

```dart
/// `Scene: Location Info` (0x6d8ce0): attachment agent, node Symbol (16-hex,
/// '0000000000000000' = the agent root), local transform (Telltale frame).
class LocationInfo {
  const LocationInfo(this.agent, this.node, this.rotation, this.translation);
  final String agent, node;
  final List<double> rotation, translation; // x y z w; x y z
  static LocationInfo? parse(Object? json);   // the slice/manifest shape
  Map<String, Object?> toJson();               // the same shape
  bool get attached => agent.isNotEmpty;
}
```

- `ChoreAgentInst.attach`: a `LocationInfo?` resolved at instancing (ATT §3.1), or null.
- `ChoreEngine` emits `AttachmentEvent(String agent, LocationInfo info)` on its `events` stream when a root chore plays, for every agent instance in its tree that has an attach. On root stop it emits a detach for those with `!leaveAttached`.
- The runtime writes the info's `toJson()` into the agent's `Scene: Location Info` property.
- `SceneBinding` re-parents an agent node when its `Scene: Location Info` differs from the one last applied.

- [ ] **Step 1: Write the failing tests**

`chore_inst_test.dart`. The remap fixture mirrors ATT §4: the nested sword chore names the target `MinecraftGM`, which the remap turns into `Jesse`.

```dart
  test('Attachment resolves mAttachTo through the remap chain to a scene '
      'agent (0x7deb10 → Resolve 0x7dce00); not found → no attach; '
      '"nothing" → detached', () {
    final nested = ChoreData.fromJson(chore('n.chore', 1, [
      resource(resName: '3333333333333333', agentResource: true, flags: 0x8,
          values: [kv('bool', 'Runtime: Visible', [sample(0, true, 1)])]),
    ], [('prop_mgm', [0]), ('MinecraftGM', [])], attachments: {
      'prop_mgm': attachment(to: 'MinecraftGM', node: 'wrist_R'),
    }));
    final top = ChoreData.fromJson(chore('top.chore', 1, [
      resource(file: 'n.chore', typeCrc: TypeCrc.chore, props: [
        // Chore- Agent Name Remap {Jesse → MinecraftGM, sword → prop_mgm}
        remapProp({'Jesse': 'MinecraftGM', 'sword': 'prop_mgm'}),
      ]),
    ], [('sword', [0]), ('Jesse', [0])]));
    final inst = ChoreInst(top, sceneAgent: (n) =>
        {'sword': 'sword', 'jesse': 'Jesse'}[n.toLowerCase()],
        loader: (f) => f == 'n.chore' ? nested : null);
    final a = inst.bindings.expand((b) => b.nested?.agents ?? const <ChoreAgentInst>[])
        .firstWhere((ai) => ai.agent.name == 'prop_mgm');
    expect(a.sceneAgent, 'sword');
    expect(a.attach!.agent, 'Jesse');
    expect(a.attach!.node, symbolOf('wrist_R'));
  });
```

The remap resource property `Chore- Agent Name Remap` (d3f307f7bc0feea8) needs a fixture helper. Add `remapProp(Map<String, String>)` to `testing/chore_json.dart` in the shape `ResourceData.remap` parses; read `model.dart` `remap` to match it. Add two more cases in the same test:
- `to: 'Nobody'` gives `attach == null`;
- `to: 'nothing'` gives `attach!.agent == ''`.

`binding_test.dart`:

```dart
    test('Scene: Location Info re-parents the agent node under the target '
        'joint (0x4ebfa0) with the mirrored local transform; the mover '
        'anchor restarts there', () {
      final sword = Node(name: 'sword');
      root.add(sword);
      final s = SceneBinding(root, agents: {'Jesse', 'sword', 'cam_x'},
          log: (_) {});
      final info = LocationInfo('Jesse', symbolOf('b'),
          [0, 0, 0, 1], [1, 2, 3]).toJson();
      s.apply({}, (agent, key) => agent == 'sword' &&
          key == 'Scene: Location Info' ? info : null,
          propertyAgents: ['sword']);
      expect(sword.parent, same(b));
      expect(sword.localTransform.getTranslation().storage, [1.0, 2.0, -3.0]);
    });

    test('an unknown bone leaves the node in place and logs once', () {
      final sword = Node(name: 'sword');
      root.add(sword);
      final logs = <String>[];
      final s = SceneBinding(root, agents: {'Jesse', 'sword'}, log: logs.add);
      final info = LocationInfo('Jesse', 'ffffffffffffffff', [0, 0, 0, 1],
          [0, 0, 0]).toJson();
      for (var i = 0; i < 2; i++) {
        s.apply({}, (agent, key) => key == 'Scene: Location Info' &&
            agent == 'sword' ? info : null, propertyAgents: ['sword']);
      }
      expect(sword.parent, same(root));
      expect(logs.where((l) => l.contains('ffffffffffffffff')), hasLength(1));
    });
```

The data test in `engine_data_test.dart` is a `Runtime`-level check, so put it in `packages/mcsm_runtime/test/d1_data_test.dart`. After D1 starts, `rt.properties('obj_swordWooden')['Scene: Location Info']` parses to agent `Jesse` with node `35f49fbb806ff800` and stays so through `cs_treeHouse_7` (ATT §4).

- [ ] **Step 2: Run them to watch them fail**

`<workspace>/t4-red.sh`: the two Dart files and the synced `flutter test test/binding/binding_test.dart`.
Expected: FAIL. `LocationInfo`, `attach` and `remapProp` are undefined.

- [ ] **Step 3: Implement**

- **`location_info.dart`:**
  - `parse` accepts the manifest shape: `{"$type":"LocationInfo","mAttachmentAgent":…,"mAttachmentNode":{"$sym":…},"mInitialLocalTransform":{"mRot":[…],"mTrans":[…]}}`;
  - `toJson` writes the same shape.
- **`chore_inst.dart` `_createAgentInst`:** after the remap update, if `ca.attachment` is set:
  - `final to = ca.attachment!.to`;
  - if `to == 'nothing'`: `attach = LocationInfo('', '0000000000000000', quat, pos)`;
  - otherwise: `final name = resolveAgent(to)`, and `final scene = _root._sceneAgent?.call(name)`:
    - when `scene == null`: no attach (ATT §3.1 step 4, "written back unchanged");
    - otherwise: `attach = LocationInfo(scene, symbolOf(ca.attachment!.node), ca.attachment!.rotation, ca.attachment!.position)`.
  - When `preserveWorldPos` is set, the exe keeps the world pose. No D1 attachment sets it (ATT §4). Implement only the false path, and add the named problem `attachment with preserve-world-pos is not modelled (<chore>/<agent>)` for the true path.
  - Keep the root's `SceneAgentLookup` on the root `ChoreInst` (`_sceneAgent`) and reach it from nested instances through `parent`.
- **`engine.dart` `play`:** after creating the root instance, walk its tree (`bindings` → `nested`, recursively) and emit `AttachmentEvent(ai.sceneAgent, ai.attach!)` for each one. In `c.onStopped`, emit the detach for those whose attachment `!leaveAttached`: `LocationInfo('', '0000000000000000', current world rotation, current world translation)`. D1 never detaches (ATT §4: leaveAttached true). Use the identity there and ledger it.
- **`runtime.dart`:** handle `AttachmentEvent` in `_onChoreEvent` (or a separate listener) with `properties(e.agent).set('Scene: Location Info', e.info.toJson())`, and log `{'type': 'attach', 'agent', 'to', 'node'}`.
- **`scene_binding.dart`:**
  - Keep `_applied = <String, LocationInfo?>{}`, seeded from the first lookup of each agent. The scene's static Location Info is already grafted by the fscene, so it is never re-applied.
  - In `apply`, for each agent in `touched`:

```dart
      final li = LocationInfo.parse(props(agent, 'Scene: Location Info'));
      if (li != null && li != _applied.putIfAbsent(agent.toLowerCase(), () => li)) {
        _reparent(agent, a, li);
        _applied[agent.toLowerCase()] = li;
      }
```

  - `_reparent`:
    - the target node is `_agent(li.agent)?.node` when `li.node == '0000000000000000'`; otherwise the joint of that agent whose `symbolOf(name) == li.node` or `name == li.node`;
    - if there is no target: `_once('${agent}: attach target ${li.agent}/${li.node} not found')` and return;
    - otherwise `a.node.parent?.remove(a.node); target.add(a.node)`;
    - set `a.node.localTransform = _mirrored(JointValue(Quaternion(li.rotation…), Vector3(li.translation…)), scale)`, with the node's scale kept;
    - `_anchors.remove(agent.toLowerCase())`.
  - Give `LocationInfo` `operator ==`/`hashCode` over its fields.

- [ ] **Step 4: Run them to watch them pass; suites; a capture**

Run `<workspace>/t4-red.sh` plus the `mcsm_chore`, `mcsm_runtime` and app unit suites.
Expected: PASS.

Capture D1 at 13.5, 15 and 16.5 s (the OTS shot at master time, Task 2):

```
apps/mcsm_player/tool/run.sh 300 --slice=… --capture=/Volumes/external/mcsm-data/reports/3f/t4 --at=13.5,15,16.5 --audio=off
```

Check by eye that Jesse holds the sword in his right hand (ATT §1). Ledger the result.

- [ ] **Step 5: Docs and commit**

Add to `docs/formats/narrative.md` (ATT §7 Docs):
- the Attachment runtime semantics and ChoreAgent offsets;
- `Scene: Location Info` as the one attach channel;
- the 0x400000 name resolution;
- the look-at target generator, as an open item.

```bash
git add packages/mcsm_chore/lib/src/location_info.dart packages/mcsm_chore/lib/mcsm_chore.dart packages/mcsm_chore/lib/src/chore_inst.dart packages/mcsm_chore/lib/src/engine.dart packages/mcsm_chore/lib/src/testing/chore_json.dart packages/mcsm_chore/test/chore_inst_test.dart packages/mcsm_runtime/lib/src/runtime.dart packages/mcsm_runtime/test/d1_data_test.dart apps/mcsm_player/lib/src/binding/scene_binding.dart apps/mcsm_player/test/binding/binding_test.dart docs/formats/narrative.md
git commit -m "3f: ChoreAgent::Attachment → Scene: Location Info → re-parent (0x7deb10, 0x4ebfa0); Jesse's sword in his hand (ATT)

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 5: Prop clips for skeleton-less agents

**Files:**
- Modify: `packages/mcsm_convert/lib/src/anim/anim_convert.dart` (`convertPropAnimationS1`)
- Modify: `packages/mcsm_convert/lib/src/slice/slice_walk.dart` (`bind`: a skeleton-less agent becomes an `AnimBinding` with a null skeleton instead of an unresolved entry)
- Modify: `tools/mcsm/lib/src/slice_job.dart` (write `animations/_props/<stem>.json`; tag `3f-r2`)
- Modify: `packages/mcsm_chore/lib/src/clip.dart` (`Clip.sidecarOnly`)
- Modify: `packages/mcsm_chore/lib/src/slice_index.dart` (`propClip(anm)`)
- Modify: `packages/mcsm_chore/lib/src/engine.dart` (`_gather`: skeleton-less agents sample prop clips; properties, plus movers on attached agents; 0x400000 LocationInfo names resolved through the instance)
- Test: `packages/mcsm_convert/test/anim/…` (an existing anim test file), `packages/mcsm_chore/test/engine_test.dart`, `packages/mcsm_runtime/test/d1_data_test.dart`

**Interfaces:**
- Consumes:
  - Task 4's `LocationInfo`;
  - `ChoreAgentInst.attach`;
  - `ChoreInst.resolveAgent`.
- Produces:
  - `Map<String, Object?> convertPropAnimationS1(AnimationS1 anim, {required String name, SymbolNames? names})`, the same `{source, length, values}` sidecar as `convertAnimationS1(...).sidecar`;
  - `Clip.sidecarOnly(String name, Map<String, Object?> sidecar)`;
  - `SliceIndex.propClip(String anm)` → `Clip?`.

- [ ] **Step 1: Write the failing tests**
  - **Converter:** an `AnimationS1` with a `KeyframedValue<bool> Runtime: Visible` and a `Transform absoluteNode` gives a sidecar with both values, the same as `convertAnimationS1`'s sidecar for the same anim on a one-joint skeleton. Build the fixture as the existing anim tests do; find them with `grep -rln "convertAnimationS1" packages/mcsm_convert/test`.
  - **Engine:**
    - an animation resource on a skeleton-less agent whose prop clip keys `Runtime: Visible` false at 0.5 gives that property in the output;
    - its `absoluteNode` becomes the agent's mover only when the agent instance has an attach. Otherwise the problem `non-additive clip mover …` stays, as today.
    - Write `animations/_props/<clip>.json` into the `SliceFixture` directory with `fx.json(...)`.
  - **Data** (`d1_data_test.dart`): the sword's `Runtime: Visible` is false by `cs_treeHouse_7` t = 17.28 + 0.533 + 0.05 s, from the Petra clip at priority 300 (ATT §4 Visibility). Express it as runtime = `_7`'s `chore_start` t + 17.86.

- [ ] **Step 2: Run them to watch them fail**

`<workspace>/t5-red.sh`.
Expected: FAIL. `convertPropAnimationS1`, `Clip.sidecarOnly` and `propClip` are undefined.

- [ ] **Step 3: Implement**
  - **`anim_convert.dart`:** factor the loop that builds `sidecar` (the non-bone values) out of `convertAnimationS1` into `List<Map<String, Object?>> _sidecarValues(AnimationS1 anim, SymbolNames? names)`. Use it in both; `convertPropAnimationS1` returns `{'source': name, 'length': anim.length, 'values': _sidecarValues(…)}` with the same keys as today's sidecar.
  - **`slice_walk.dart` `bind`:** when `a.skeleton == null`, add `AnimBinding(anm, null, a.name, via)`, which makes `skeleton` nullable, and no unresolved entry. Downstream consumers that need a skeleton skip null bindings; check `g.animations` users in `slice_job.dart` and `slice_scene.dart`.
  - **`slice_job.dart`:**
    - for bindings with a null skeleton, write `animations/_props/<stem>.json` from `convertPropAnimationS1`, once per clip, with the same `asset(...)` bookkeeping;
    - set the tag to `3f-r2`.
  - **`clip.dart`:** `Clip.sidecarOnly` builds a `Clip` with no joints and no root layers, only its `props` and `movers` from the sidecar values (the parser at lines ~240–265).
  - **`slice_index.dart`:** `Clip? propClip(String anm) => … _find('animations/_props', '${_stem(anm)}.json') … Clip.sidecarOnly(...)`.
  - **`engine.dart` `_gather`** (the clip branch, around line 239, `final stem = slice.agent(ai.sceneAgent)?.skeleton`): when `stem == null` and the resource is an animation, use `slice.propClip(file)`.
    - Sample its props (kind 5) into the layer's props, as for skinned clips.
    - Kind-4 movers go to the layer's movers when `ai.attach != null` (the 0x7e06b8 exemption, ATT §3.3). Otherwise add the existing `non-additive clip mover` problem.
    - For a value with flags & 0x400000 (a LocationInfo), replace `mAttachmentAgent` with `ai.inst.resolveAgent(agent)` and then the scene lookup, per key (ATT §3.4).

- [ ] **Step 4: Re-slice, then run them to watch them pass**

Bump the tag and re-slice. Run `<workspace>/t5-red.sh` and the `mcsm_convert`, `mcsm_chore` and `mcsm_runtime` suites.
Expected: PASS. `animations/_props/` holds the 12 D1 clips ATT §7.1 names: 7 sword, 3 stand, 1 pile, 1 circuit. List them in the ledger.

- [ ] **Step 5: Commit**

```bash
git add packages/mcsm_convert/lib/src/anim/anim_convert.dart packages/mcsm_convert/lib/src/slice/slice_walk.dart tools/mcsm/lib/src/slice_job.dart packages/mcsm_chore/lib/src/clip.dart packages/mcsm_chore/lib/src/slice_index.dart packages/mcsm_chore/lib/src/engine.dart packages/mcsm_chore/test/engine_test.dart packages/mcsm_runtime/test/d1_data_test.dart
git commit -m "3f: prop clips for skeleton-less agents (sidecar-only, converter 3f-r2): properties, attached movers, 0x400000 names (ATT §7.1, §7.5–6)

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

Also stage the converter test file you changed.

---

### Task 6: The audio fill in the render isolate

**Files:**
- Create: `packages/mcsm_audio_out/lib/src/fill_loop.dart`
- Modify: `packages/mcsm_audio_out/lib/src/render_isolate.dart`, `output.dart`
- Test: `packages/mcsm_audio_out/test/fill_loop_test.dart`

**Interfaces:**
- Produces:

```dart
/// Keeps rendered − consumed ≥ [lead] seconds by rendering [block]-frame
/// blocks into [push], polled every [period] (on whichever isolate owns it).
class FillLoop {
  FillLoop({required double Function() consumed, required Float32List Function(int frames) render,
      required void Function(Float32List block) push, required this.lead, required this.block,
      Duration period = const Duration(milliseconds: 5)});
  final double lead;
  final int block;
  int get requestedFrames;
  void fill();        // one poll
  void start();       // Timer.periodic(period, (_) => fill())
  void stop();        // cancels; fill() is a no-op afterwards
}
```

- `RenderIsolate.spawn(slice, {seed, required SoundHash stream, required double lead, required int block})`: the isolate runs a `FillLoop` with:
  - `consumed`: `SoLoudIsolate.instance.bindings.getStreamTimeConsumed(stream).value`;
  - `push`: `bindings.addAudioDataStream(stream.hash, bytes)`.
- `AudioOutput` no longer requests blocks on the UI isolate. `command` and `clock` are unchanged.

- [ ] **Step 1: Write the failing tests** (`fill_loop_test.dart`, pure Dart via `flutter test`, no GPU)

```dart
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:mcsm_audio_out/src/fill_loop.dart';

void main() {
  test('fills to the lead, then only as the consumer advances', () {
    var consumed = 0.0;
    final pushed = <int>[];
    final f = FillLoop(consumed: () => consumed,
        render: (n) => Float32List(n * 2), push: (b) => pushed.add(b.length ~/ 2),
        lead: 0.05, block: 960);
    f.fill();
    expect(f.requestedFrames, 2880); // 3 × 960 ≥ 0.05 × 48000 = 2400
    f.fill();
    expect(pushed.length, 3);
    consumed = 0.04;
    f.fill();
    expect(f.requestedFrames / 48000 - consumed, greaterThanOrEqualTo(0.05));
  });

  test('a stalled caller does not starve the stream once fill resumes on its '
      'own timer; the fill loop stops on dispose and never pushes after', () async {
    var consumed = 0.0;
    var pushes = 0;
    final f = FillLoop(consumed: () => consumed, render: (n) => Float32List(n * 2),
        push: (_) => pushes++, lead: 0.05, block: 960,
        period: const Duration(milliseconds: 1))..start();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    final before = pushes;
    f.stop();
    consumed = 10;
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(pushes, before);
    f.fill();
    expect(pushes, before);
  });
}
```

- [ ] **Step 2: Run them to watch them fail**

`<workspace>/t6-red.sh` syncs and runs `cd <image>/packages/mcsm_audio_out && flutter test test/fill_loop_test.dart`.
Expected: FAIL to load: `fill_loop.dart` doesn't exist.

- [ ] **Step 3: Implement**
  - **`fill_loop.dart`:** write the class above. `fill` loops `while (_requested / 48000 - consumed() < lead) { push(render(block)); _requested += block; }` unless stopped.
  - **`render_isolate.dart` `_main`:**
    - receive `(slice, seed, reply, streamHash, lead, block)`;
    - create the engine as today;
    - build `FillLoop(consumed: () => SoLoudIsolate.instance.bindings.getStreamTimeConsumed(stream).value, render: engine.render, push: (b) => SoLoudIsolate.instance.bindings.addAudioDataStream(streamHash, b.buffer.asUint8List(b.offsetInBytes, b.lengthInBytes)), …)..start()`;
    - pass the `SoundHash` across as its int (`soundHash.hash`), and rebuild it with `streamHash as SoundHash`. It is an extension type over int, so the cast is a no-op; avoid the `@internal` constructors;
    - on `'stop'`: call `fill.stop()` before closing the port.
    - Commands keep their `(cmd, c, at)` path.
    - Remove the `'render'` and `'block'` messages.
  - **`output.dart`:**
    - spawn after `setBufferStream` with `stream: src.soundHash`, lead and block;
    - drop `_timer`, `_fill`, `_push` and `_requested`;
    - `dispose`: `_renderer.dispose()` first (the stop message), then `_so.stop(h)`.
    - Keep `onBuffering` underrun logging on the main isolate.
  - **Before relying on it,** confirm the binding from a spawned isolate with one real-time run (Step 4). `SoLoudIsolate` documents `bindings` as safe off the main isolate once `SoLoud.instance.init` has run on the main one. If `addAudioDataStream` misbehaves there, rule and stop: keep the main-isolate fill and raise the lead to cover 100 ms hitches, with commands at `ring + lead`. That deviates from ring timing; ledger it.

- [ ] **Step 4: Run them to watch them pass; a real-time run**

Run `<workspace>/t6-red.sh` and the `mcsm_audio_out` suite.
Expected: PASS.

Then build release and run real time for 55 s with audio and the Telltale look:

```
apps/mcsm_player/tool/run.sh 70 --slice=… --until=55
```

Count the `audio underrun at` warnings in the log. Expected: at most the start-up ones (≤ 4 within the first 2 s), against about 24 per 50 s before. Ledger the count, the frame-gap stats the app already logs, and the A/V clock (runtime vs consumed at the end).

- [ ] **Step 5: Commit**

```bash
git add packages/mcsm_audio_out/lib/src/fill_loop.dart packages/mcsm_audio_out/lib/src/render_isolate.dart packages/mcsm_audio_out/lib/src/output.dart packages/mcsm_audio_out/test/fill_loop_test.dart
git commit -m "3f: the audio fill runs in the render isolate and pushes through SoLoudIsolate (UI hitches no longer starve the stream)

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

---

### Task 7: The footage's choice path, acceptance, report

**Files:**
- Modify: `packages/mcsm_runtime/lib/src/d1/driver.dart` (`D1Pick`), `packages/mcsm_runtime/lib/d1.dart` (export)
- Modify: `apps/mcsm_player/lib/src/app/args.dart` (`--choice=<i>@<t>`), `session.dart` (passes it to `runD1`)
- Create: `research/2026-10-11/sp3f/accept.py`
- Test: `packages/mcsm_runtime/test/d1_data_test.dart`, `apps/mcsm_player/test/app/args_test.dart` (if it exists; else add one)
- Create: `docs/reports/2026-10-11-sp3f-integration.md`, `docs/memory/status-sp3f.md`
- Modify: `CLAUDE.md` (index line), `docs/superpowers/specs/2026-10-10-sp3-runtime-design.md` (mark 3f done in the plans table if the table carries status; else leave it)

**Interfaces:**
- Consumes: Tasks 1–6.
- Produces:
  - `class D1Pick { const D1Pick(this.index, this.at); final int index; final double at; }`;
  - `runD1(Runtime rt, {D1Pick? pick})`.
  - With a pick: when runtime time reaches `pick.at` (after the choices), the timer is killed. If a line is active, it waits for it to end (`ActivateChoice` without `Choice - Interrupt`, REPORT-scenario). Then it stops the idle exchange and plays `cs_treeHouse_{4,2,3}` for index {0,1,2}, then clears slot 1, then plays `cs_treeHouse_7`.
  - It logs `choice` with `{'index': i}`.

- [ ] **Step 1: Write the failing tests**

`d1_data_test.dart`:

```dart
  test('D1 with the footage\'s pick (choice 1 "Chicken-sized zombies"): '
      'cs_treeHouse_2 after the current line, then slot 1 cleared, then '
      'cs_treeHouse_7', () async {
    final rt = Runtime(SliceIndex(slicePath));
    final task = rt.scheduler.start(() => runD1(rt, pick: const D1Pick(1, 19.0)));
    while (!task.isDone && rt.time < 120) {
      await rt.tick(1 / 60);
    }
    final log = rt.log.lines;
    final pick = log.firstWhere((l) => l['type'] == 'choice');
    expect(pick['index'], 1);
    final starts = [for (final l in log) if (l['type'] == 'chore_start') l['file']];
    expect(starts, containsAllInOrder([
      'env_forestTreehouse_cs_treeHouse_6.chore',
      'env_forestTreehouse_cs_treeHouse_2.chore',
      'env_forestTreehouse_cs_treeHouse_7.chore',
    ]));
    expect(starts, isNot(contains('env_forestTreehouse_cs_treeHouse_5.chore')));
  }, skip: skip);
```

Parse the args with `--choice=1@19` → `D1Pick(1, 19.0)`; reject `--choice=7@1` with a `UsageError`.

- [ ] **Step 2: Run them to watch them fail**

`<workspace>/t7-red.sh`.
Expected: FAIL. `D1Pick` is undefined.

- [ ] **Step 3: Implement**

Write the driver branch:
- after `rt.log.add(… 'timer' …)`, race the timer against the pick: `await s.waitUntil(() => pick != null && rt.time >= pick.at || elapsed ≥ timer)`. Use the scheduler's existing primitives; read `scheduler.dart` for `wait`/`nextFrame` and loop on `nextFrame` if there is no `waitUntil`.
- Then run the shared tail: wait for lines → `idle.kill()` → play the picked chore → `rt.idle.set(1, null)` → `cs_treeHouse_7`.
- The picked chore is `d1Choices[index].$3`.

Then add the arg.

- [ ] **Step 4: Run them to watch them pass**

Run `<workspace>/t7-red.sh` and the `mcsm_runtime` and app suites.
Expected: PASS.

- [ ] **Step 5: Find the footage's pick time**

Find the first voice line in `env_forestTreehouse_cs_treeHouse_2.chore` and its chore time (`mastercuts.py --detail` style listing, or the chore JSON's LanguageRes blocks). Cross-correlate its voice against the footage with `research/2026-10-11/sp3f/footsync.py voice` (see its `--help`).
- Footage onset F gives cs_treeHouse_2's start S_f = F − line time.
- The runtime pick time is `S_f − 253.62`: runtime t ≈ master t, and master t0 = footage 253.62 (OPN §4).
- Ledger F, S_f and the pick time.

- [ ] **Step 6: The acceptance runs**

Build release on the image. Then:
1. **Capture with the footage's pick and audio** to `reports/3f/accept`. Pick these frames:
   - master-cut crane: 1.0, 2.5, 4.0, 5.5, 7.0, 8.5, 10.0, 11.5;
   - OTS shot: 13.0, 14.5, 16.0, 17.5;
   - `cs_treeHouse_6`: 19.0, 21.0;
   - after the pick: four frames spread over `cs_treeHouse_2`, and four over `cs_treeHouse_7` (times from the event log of a dry run).
2. **Write `accept.py`.** For each capture time t, it grabs the footage frame at `253.62 + t` with a per-frame seek: `ffmpeg -ss <T> -i <mp4> -frames:v 1`, never `fps=` contact sheets (OPN §4 note). It writes side-by-side pairs to `/Volumes/external/mcsm-data/reports/3f/accept/pairs/`. Then it runs `fov_register.py`'s registration on each pair; import its functions, and read its header for the API.
   - Expected for the static OTS frames: `s = 1.000 ± 0.005` and `|t| < 0.01` heights, after Task 1.
   - For the crane frames, report the same numbers. A pure-zoom fit is only valid where the pose matches, so treat NCC < 0.5 as "pose differs", not as a failure.
3. **Check the event log** against OPN §7.5: the narrator at 2.355, Olivia at 10.53, the cut at 12.766, choices at 17.95, the timer ≈ 7.0, plus the pick path. Each must be within 2 frames.
4. **Real time, 55 s,** with audio and the Telltale look: underruns, frame gaps, the A/V clock (from Task 6).

Ledger every number. A mismatch is either fixed in this task, with a test, or ruled with its cost.

- [ ] **Step 7: Report, memory, index**

Write `docs/reports/2026-10-11-sp3f-integration.md` in the style of the 3e2 report:
- what was built;
- the acceptance numbers;
- the pairs directory;
- open items, at least:
  - look-at targets (ATT §6a, runtime-created by `GenerateLookAtTargets`, not implemented: no head or eye aim);
  - the stand wobble (BlockingValue, untraced);
  - glow;
  - the creeper outline;
  - water normal maps;
  - the subtitle UI and choice UI (SP5);
  - the initial-camera rule (OPN §2.3, unneeded for D1 because the hold gives `cam_cutsceneChore` from t = 0);
- the verbatim ledger rulings.

Add `docs/memory/status-sp3f.md` with frontmatter (`name: status-sp3f`, `description`, `type: project`), and add one index line to `CLAUDE.md`.

```bash
git add packages/mcsm_runtime/lib/src/d1/driver.dart packages/mcsm_runtime/lib/d1.dart packages/mcsm_runtime/test/d1_data_test.dart apps/mcsm_player/lib/src/app/args.dart apps/mcsm_player/lib/src/app/session.dart research/2026-10-11/sp3f/accept.py docs/reports/2026-10-11-sp3f-integration.md docs/memory/status-sp3f.md CLAUDE.md
git commit -m "3f: the footage's choice path (--choice), acceptance against the event log and footage, report

Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>"
```

Also stage the args test if one was added.

---

## Self-review

- **Spec coverage (3f row):**
  - "the D1 target in real time with audio and the look": Tasks 1–6 make it faithful, and Task 6 makes real time clean.
  - "acceptance against the event log and footage": Task 7, Steps 5–6.
  - "report": Task 7, Step 7.
  - The spec's success line ("offscreen frames at chosen times, compared by eye against public playthrough footage") is met by pairs plus a measured registration.
- **Out of scope, recorded in the report as open:**
  - look-at targets (needs its own RE: the procedural look-at solver);
  - glow;
  - the outline;
  - normal maps;
  - SP4/SP5 UI.
- **Interfaces:**
  - `LocationInfo` (Task 4) is used by Task 5.
  - `ChoreData.masterCut` (Task 2) is relied on by Task 3's overlay fade (the fade lives in the master cut).
  - `D1Pick` is used only in Task 7.
  - `viewport169` (Task 1) is used by Task 3's painter overlay.
  - Names match across tasks.
- **Review Focus:** items 1–5 each have a test in Tasks 2, 4, 1, 6 and 3 respectively.
