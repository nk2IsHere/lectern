---
id: KD-lua-pcall-yield
title: A thread cannot yield inside the port's pcall, where Lua 5.2's lets it
where: mcsm_lua (base library pcall and xpcall); no shipped script reaches it
size: none in play: no shipped S1 or S2 script calls pcall or xpcall
added: 2026-11-18
evidence: [LOCAL script views of every S1 episode slice, Ep201's and Ep202's]
---

**Difference.**
Lua 5.2 runs `pcall` through `lua_pcallk`, so a coroutine may yield inside the protected call (a `WaitForNextFrame` or `Sleep` in it) and resume there.
The port's `pcall` counts as a C call: a yield inside it raises "attempt to yield across a C-call boundary" (`LuaThread.yield`, `nny`).

**Evidence.**
None of the decompiled script views of the S1 episode slices, Ep201's or Ep202's names `pcall` or `xpcall`, nor does any dialog's Lua (the flows' scripts and conditions), so no shipped code yields inside one.
It showed only in a test driver's Lua that wrapped a frame-waiting builder in `pcall`.

**Status.**
Not chased: make `pcall` yieldable (a continuation, as `lua_pcallk`) if a mod or a later script needs it.
