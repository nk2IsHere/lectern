#!/bin/zsh
# jump.sh <n>: Lua for a debug start command that makes the montage and Control Center "Debug ID" jumps work: the key
# is created on logic_game with <n> (a LogicSet of a key the props lack stores nothing, in the exe as in the port, so
# the shipped buttons own LogicSet is lost), and set back to 0 at the first game scene start. Double quotes only: the
# exe harness passes the command inside a single-quoted lua line.
print -r -- "PropertyCreate(AgentFind(\"logic_game\").mProps, \"Debug ID\", \"int\", $1); S2B_ONCE = true; Callback_OnGameSceneStart:Add(function() if S2B_ONCE then S2B_ONCE = false; LogicSet(\"Debug ID\", 0) end end);"
