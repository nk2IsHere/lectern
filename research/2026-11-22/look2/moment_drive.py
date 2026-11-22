#!/usr/bin/env python3
"""moment_drive.py <ready Lua> <settle frames> <play Lua>: the port's drive (mcsm_game input/drive_script.dart)
for moment.txt's exe run: once READY holds, SETTLE more frames, then PLAY, as the harness script does."""
import json, sys
ready, settle, play = sys.argv[1], int(sys.argv[2]), sys.argv[3]
print(json.dumps([
    {"at": ready, "do": "S2LK_N = 0"},
    {"at": "(function() S2LK_N = S2LK_N + 1 return S2LK_N > %d end)()" % settle, "do": play},
]))
