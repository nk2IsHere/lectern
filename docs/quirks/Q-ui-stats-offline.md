---
id: Q-ui-stats-offline
title: The port always answers offline to the episode-end internet check
where: Episode ends (Menu_EndEpisode, every episode), PlatformIsConnectedToInternet
kind: deviation
added: 2026-10-27
evidence: [EXE 0x719800]
---

**Shipped behaviour.**
The PC exe checks for internet with WSAStartup and gethostbyname("www.google.com") (0x719800 → Platform_PC +4, 0x5a6100).
Online, it shows the stats cube ("See more of your choices online! / Refresh to download the latest choices.", Continue/Refresh) before the credits; offline, the popupSplash_statsOffline popup (OK).
Telltale's stats servers are gone.
The port deliberately always answers offline.

**Evidence.**
Traced at 0x719800 and 0x5a6100; the online stats cube seen in the exe at an Ep108 episode end.

**Patch idea.**
Much later: our own stats (and cross-play) servers; the online check pings those instead, and the stats cube and Refresh work against them.
