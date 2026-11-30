#!/bin/zsh
# Captures the exe's frames of S2's cards, the end of episode and the credits into $MCSM_DATA/evidence/ui5/exe
# (cards-exe.txt, cards-exe-after.txt). Run from the root of a checkout that holds private/ under the S2 Wine lock.
set -u
O=${MCSM_DATA:?}/evidence/ui5/exe
H=(dart private/oracle/harness.dart)
S=${0:A:h}
mkdir -p $O
OUT=$O/prev203 VMD=ui5prev203 PROJECT=Minecraft203 BUTTON="Previously On" \
  WAIT="SceneIsActive('ui_previouslyOn.scene')" EVERY=3 COUNT=80 FRAMES=250 $H run $S/cards-exe.txt
OUT=$O/end202 VMD=ui5end202 PROJECT=Minecraft202 BUTTON="Next Time On" \
  WAIT="SceneIsActive('ui_menuEndOfEpisode.scene')" EVERY=6 COUNT=60 FRAMES=370 $H run $S/cards-exe.txt
OUT=$O/credits202 VMD=ui5cred202 PROJECT=Minecraft202 BUTTON="Next Time On" \
  WAIT="SceneIsActive('ui_menuEndOfEpisode.scene')" EVERY=300 COUNT=8 FRAMES=2410 $H run $S/cards-exe.txt
OUT=$O/next203 VMD=ui5next203 PROJECT=Minecraft203 BUTTON="Next Time On" \
  WAIT="SceneIsActive('ui_stats.scene')" THEN="Menu_Stats_EndEpisodeContinue()" \
  WAIT2="SceneIsActive('ui_nextTimeOn.scene') and not SceneIsHidden('ui_nextTimeOn.scene')" \
  EVERY=6 COUNT=60 FRAMES=370 $H run $S/cards-exe-after.txt
