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
