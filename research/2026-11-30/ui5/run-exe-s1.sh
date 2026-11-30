#!/bin/zsh
# Captures GameApp.exe's frames of S1's next time on card and its end of episode into $MCSM_DATA/evidence/ui5/exe
# (cards-exe.txt). Run from the root of a checkout that holds private/ under an S1 Wine lock.
set -u
O=${MCSM_DATA:?}/evidence/ui5/exe
H=(dart private/oracle/harness.dart)
S=${0:A:h}
mkdir -p $O
OUT=$O/next101 VMD=ui5next101 PROJECT=Minecraft101 BUTTON="Next Time On" \
  WAIT="SceneIsActive('ui_nextTimeOn.scene')" EVERY=6 COUNT=40 FRAMES=250 $H run $S/cards-exe.txt
OUT=$O/end101 VMD=ui5end101 PROJECT=Minecraft101 BUTTON="Next Time On" \
  WAIT="SceneIsActive('ui_menuEndOfEpisode.scene')" EVERY=15 COUNT=40 FRAMES=610 $H run $S/cards-exe.txt
