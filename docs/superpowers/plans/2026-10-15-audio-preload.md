# Audio preload (and scene-scoped preloading): plan

Spec: `docs/superpowers/specs/2026-10-15-audio-preload-design.md`. Branch `fix-preload` (base `c2`).

## Tasks

1. **Measure first.** `--profile` gets the render isolate's `audio.jsonl` (blocks with their lead, loads, cache state) and a wall-clock stamp per frame; `--audio=mute` runs the real-time audio path at volume 0 so unattended runs stay silent. Windows (real time, unattended): the treehouse 0–60 s (`adv_forestTreehouse`), and along the user's run `20261015-185315`: TownFair 60–120 s, the TownFairHall change 770–830 s, the Wilderness change 1445–1505 s. Figures: audio block ms (p50/p99/max, > 20 ms), the minimum lead (< 0 is an audible underrun), loads on the render isolate (kind, ms, preload hits), late starts (request → ready), frame gaps > 33/50 ms, `load.*`, RSS.
2. **Native cache** `src/mcsm_pcm_cache.c` + `PcmCache`/`CachedPcmSource` (`lib/src/decode/cache.dart`): want/acquire/wait/release, two utility-QoS decode threads, front-of-queue on acquire, scene generations, 512 MB budget (LRU over unheld entries), stats. Test `test/pcm_cache_test.dart`: bit-identical to `decodeAudioFile`, preload hit, loading silence with the bank format, scene drop vs held, budget drop.
3. **Render isolate** plays from the cache (`SliceSamples.cached`, `RenderIsolate.spawn(cached:)`, `AudioOutput.start(cached:)`); a `('scene',)` message forgets the cached sources (`SliceSamples.forgetCached`, `EventPlayer.forgetSamples`).
4. **Signals:** `Preloader.onAudio` (mcsm_game; also for chores reached again or parsed already: `SliceIndex.cachedChore`), `AudioPrefetch` (mcsm_audio: event → mode-0 waveform files; voice → file), `SimAudioPreload` (player sim: resolution as the bridge's `_startChore`, ScenePreload's and the shown scene's sound modules, the scene change, nothing during a fast-forward). `--preload=on|off`.
5. **Measure after** on the same windows, `--preload=off` vs `on` in one build and session. Keep captures byte-identical (the treehouse D1 capture with events and audio, `--preload` has no effect there: captures never preload).
6. **Other resources:** measure what a scene change and play still load on the UI isolate (`load.*`, the host show wait); preload where it helps, with a stated budget.
7. **Docs:** status memory (perf), `docs/formats/` if a format/engine fact is confirmed, this plan's results.

## Results (2026-10-16, release, unattended, `--audio=mute`; `--preload=off` vs `on` in one build)

Windows: treehouse 0–60 s; the user's run 20261015-185315: TownFair 60–120 s, the Wilderness change 1445–1505 s (the `on` row from the rerun after the generation fix), TownFairHall 1120–1220 s (`on` only).

| Window | In-memory waveforms ready at start | Late start (off: request → ready) | Voice lines: decode on the render isolate | Cache (on) |
|---|---|---|---|---|
| Treehouse | 0/44 → 44/44 | p50 18.6, max 35.8 ms | 15 decodes, max 3.0 ms → 15/15 preloaded, ≤ 0.05 ms p50 | 103 files, 32.5 MB, 132 ms of decode |
| TownFair | 0/3 → 3/3 | p50 18.6, max 19.8 ms | 14, max 3.6 ms → 14/14 | 107, 75.6 MB |
| Wilderness | 0/70 → 72/72 | p50 18.0, max 36.8 ms | 4, max 8.0 ms → 4/4 | 328, 180 MB, 0 dropped |
| TownFairHall | — → 111/111 | — | — → 15/15 | 338, 213 MB |

- Every sound and line the windows played was decoded before it was asked for (0 misses, 0 waits). Render-thread time per load is now a lookup (p50 0.04–0.2 ms; it was 0.05–6.4 ms per start plus 1–8 ms per voice decode).
- RSS: treehouse 680 → 672 MB, TownFair 1,141 → 1,211 MB, Wilderness 1,787 → 2,037 MB max (the cache holds ≤ 213 MB in these windows; budget 512 MB).
- Frame gaps > 33 ms: treehouse 0 → 1, TownFair 42 → 37, Wilderness 604 → 579. No measurable change: the PCM moved off the Dart heap, but it was a small part of the heap's traffic.
- **Audio underruns are not a loading problem.** They remain with and without preloading (Wilderness 59 off / 23–70 on, TownFairHall 37). 85–98 % of the render blocks over 20 ms overlap a long UI frame with a large `loop.lag`: the whole isolate group stalls (shared-heap GC or CPU), and the render isolate's lead at a block's start is only ~23 ms (FMOD's ring minus the device buffer and a block). Fixing that needs the mix off the Dart heap or a different lead; it is out of this plan's scope.
- Chores and clips (Task 6): the dialog walk now follows jumps by name. In TownFairHall 1120–1220 s the chore hitches went from 32 (130 ms, max 36 ms: the `witherUnleashed_4` parts) in the user's run to 5 (22 ms, max 17 ms). Scene hosts already load on ScenePreload; the fade covers them, so nothing more was built.
