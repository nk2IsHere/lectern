"""ep202_drive.py <steps.json>…: rest/rest_drive.py's scene-free drive with
Ep202's additions, on stdout (EXPLORE=1 as there):
- crafting also tries Ep202's recipes, which its ride scripts keep in local
  tables (WonderlandRideA.lua's kRecipeSensor, WonderlandRideB.lua's and
  WonderlandRideC.lua's kRecipes, copied here), skipping one whose item the
  inventory already holds (Ride B's bow, then its rod);
- a choice takes the first shown button whose text it has taken least often
  (so a question asked again, Beacon Town Rebuilt's memorial's "done?",
  gets its next answer: there "I'm not quite done.", then "It's perfect!");
- an agent prompt whose success runs ShootingGallery_Failure (a friendly
  target of the shooting gallery) or whose agent is not selectable (a downed
  target) is left alone, as a player leaves it (mcsm_game's autopilot does
  the same);
- each agent prompt shown waits its own 8 frames (a table by prompt), so
  the gallery's overlapping targets are each shot in turn, 15 frames apart;
  one shared wait was reset by every other target shown at the time."""
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
REST = os.path.join(HERE, '..', '..', '2026-11-10', 'rest', 'rest_drive.py')

# {item, recipe}: the recipe as the script's own table, laid out as rest_drive.py lays Ep201's.
RX = ('S2R_RX = {'
      '{"inventory - diamond pickaxe", {{nil, "stick", nil}, {nil, "stick", nil}, {"diamond", "diamond", "diamond"}}}, '
      '{"inventory - daylight sensor", {{"woodslab", "woodslab", "woodslab"}, {"netherquartz", "netherquartz", "netherquartz"}, {"blockglass", "blockglass", "blockglass"}}}, '
      '{"inventory - bow", {{nil, "stick", "string"}, {"stick", nil, "string"}, {nil, "stick", "string"}}}, '
      '{"inventory - fishing rod", {{"stick", nil, "string"}, {nil, "stick", "string"}, {nil, nil, "stick"}}}} ')
OLD_RPICK_END = 'S2R_P("RECIPE none") return nil end '
NEW_RPICK_END = (RX + 'for _, x in ipairs(S2R_RX) do local r = x[2] local have = Inventory_GetItemFromName(x[1]) '
                 'if not (have and (have.propValue or 0) > 0) then local need, ok = {}, true for y = 1, 3 do for c = 1, 3 do local w = r[y] and r[y][c] if w then need[w] = (need[w] or 0) + 1 end end end '
                 'for w, n in pairs(need) do local it = Inventory_GetItemFromName("inventory - " .. w) if not it or (it.propValue or 0) < n then ok = false end end '
                 'if ok then S2R_P("RECIPE " .. x[1]) return r end end end ' + OLD_RPICK_END)
OLD_PROMPT = 'if p and AgentExists(p) and not q.bActionLocked then '
NEW_PROMPT = ('if p and AgentExists(p) and not q.bActionLocked '
              'and not string.find(tostring(q.mProps["QTE - On Success Execute Script"]), "_Failure(", 1, true) '
              'and AgentGetProperty(p, "Game Selectable") ~= false then ')

OLD_CHOICE = ('local cb = nil if Game_GetMode() == eModeDialog then for i = 1, 4 do local b = AgentFind("ui_dialog_mouse" .. i) '
              'if b and not AgentIsHidden(b) then cb = i break end end end ')
NEW_CHOICE = ('local cb = nil if Game_GetMode() == eModeDialog then S2R_CC = S2R_CC or {} local bn = nil for i = 1, 4 do local b = AgentFind("ui_dialog_mouse" .. i) '
              'if b and not AgentIsHidden(b) then local n = S2R_CC[tostring(AgentGetProperty(b, "Text String"))] or 0 if not bn or n < bn then cb, bn = i, n end end end end ')
OLD_TAKE = 'local i = cb ThreadStart(function() Dialog_ActivateChoice(i) end)'
NEW_TAKE = ('local tx = tostring(AgentGetProperty("ui_dialog_mouse" .. cb, "Text String")) S2R_CC[tx] = (S2R_CC[tx] or 0) + 1 '
            + OLD_TAKE)

src = open(REST).read()
OLD_AWAIT = 'if id ~= S2CW_AP then S2CW_AP = id S2CW_AS = f elseif f >= S2CW_AS + 8 then '
NEW_AWAIT = ('S2CW_AT = S2CW_AT or {} if not S2CW_AT[id] then S2CW_AT[id] = f '
             'elseif f >= S2CW_AT[id] + 8 and f >= S2CW_QL + 15 then ')

for old, new in ((OLD_RPICK_END, NEW_RPICK_END), (OLD_PROMPT, NEW_PROMPT), (OLD_CHOICE, NEW_CHOICE), (OLD_TAKE, NEW_TAKE),
                 (OLD_AWAIT, NEW_AWAIT)):
    if src.count(old) != 1:
        sys.exit('ep202_drive: rest_drive.py changed: %r' % old[:40])
    src = src.replace(old, new)
sys.argv[0] = REST
exec(compile(src, REST, 'exec'), {'__name__': '__main__'})
