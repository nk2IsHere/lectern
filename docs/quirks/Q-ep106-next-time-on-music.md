---
id: Q-ep106-next-time-on-music
title: The Ep106 Next Time On names a music event from banks the episode doesn't load
where: Ep106 adv_nextTimeOn MC106
kind: faithful
added: 2026-10-27
evidence: [ORACLE ep106 adv_nextTimeOn]
---

**Shipped behaviour.**
Its chore names `event:/Music/mus_fourHeroesC`, defined only in Ep102's and Ep105's Music banks, which Ep106 doesn't load.
The exe never asks FMOD for the event; the scene's `mus_sorenTheme3section` track does play.

**Evidence.**
Exe harness: no request for the event during the scene.

The chore's sound resource is switched off (`mbEnabled` false), and the scene keys Soren's theme on its music interface instead [LOCAL].

**Patch idea.**
None. The authors replaced this music, and both together would overlap.
