"""cw_drive.py [extra.json]: CaveWonders' drive script (mcsm_game
input/drive_script.dart; the exe's through research/2026-11-04/s2g1/
drive_lua.py) on stdout. One step installs a post-update autopilot: the
chored movements (ChoredMovement_Path), QTE keys and agent prompts, the
struggles, the torch's crafting and its confirm, and a station's use of its
logical object; two steps walk through Petra's follow trigger and use the
block. Waits and the struggle calls run in threads, as the game's own code
waits. WATCH=1 logs mode changes; extra.json appends steps."""
import json, os, sys
QTE = ('S2CW_QP = nil S2CW_QS = 0 S2CW_QL = -100 S2CW_QK = nil '
       'S2CW_Q = function() local keys = {up = kEventCodeW, down = kEventCodeS, left = kEventCodeA, right = kEventCodeD, a = 69, b = 69, x = 81, y = 81} '
       'for _, q in ipairs(QTE_GetQuickTimeAgents() or {}) do if q.mProps["QTE - Showing Next Prompt"] and q.promptsCurrent and q.promptsCurrent[1] then '
       'local p = string.lower(q.promptsCurrent[1]) local id = tostring(q) .. p .. tostring(q.promptIndex) '
       'if id ~= S2CW_QP then S2CW_QP = id S2CW_QS = GetFrameNumber() end '
       'local ready = not (q.timedButtons and q.timedButtons["bTimed" .. string.upper(p)]) or q.timedButtons["bReady" .. string.upper(p)] '
       'if keys[p] and ready and GetFrameNumber() >= S2CW_QS + 8 and GetFrameNumber() >= S2CW_QL + 15 then return keys[p] end end end return nil end ')
LAY = ('S2CW_LAY = function(recipe) ThreadStart(function() '
       'local rows = {{"BottomLeft", "Bottom", "BottomRight"}, {"MiddleLeft", "Middle", "MiddleRight"}, {"TopLeft", "Top", "TopRight"}} '
       'for r = 1, 3 do for c = 1, 3 do local want = recipe[r] and recipe[r][c] local slot = AgentFind("obj_logicalCrafting" .. rows[r][c]) '
       'if want and slot and not Crafting_IsSlotFilled(r, c) then for n = 1, 16 do local b = AgentFind("ui_inventory_icon" .. n) '
       'local item = b and Inventory_GetItemFromButton(b) if item and (item.propValue or 0) > 0 and string.match(string.lower(item.key), string.lower(want)) then '
       'Crafting_CursorSelect(nil, b) Crafting_CursorSelect(slot, nil) Yield() Crafting_CursorSelect(nil, nil) WaitForNextFrame() while Crafting_IsPlayingPlacementChore() do WaitForNextFrame() end break end end end end end end) end ')
WATCH = ('local m = (Game_GetMode() and Game_GetMode().name or "nil") .. "/" .. tostring(ChoredMovement_IsActive()) '
         'if m ~= S2CW_LM then S2CW_LM = m S2CW_P("WATCH " .. GetFrameNumber() .. " " .. m) end ') if os.environ.get('WATCH') else ''
LOG = 'S2CW_P = function(s) if rawget(_G, "H") then H.emit({type = "cw", s = s}) else print(s) end end '
AUTO = (LOG + QTE + LAY + 'S2CW_LM = "" S2CW_M = -100 S2CW_C = nil S2CW_AP = nil S2CW_AS = 0 '
        'Callback_OnPostUpdate:Add(function() local f = GetFrameNumber() ' + WATCH +
        # QTE prompts: the key down, then up two frames later.
        'if S2CW_QK and f >= S2CW_QL + 2 then InputMapperQueueEvent(S2CW_QK, 1) S2CW_QK = nil end '
        'if Game_ModeIsOnStack(eModeQTE) and not S2CW_QK then local k = S2CW_Q() if k then S2CW_QK = k S2CW_QL = f S2CW_P("QTEKEY " .. k .. " " .. tostring(S2CW_QP)) InputMapperQueueEvent(k, 0) end end '
        # An agent prompt: the agent picked with the reticle, then the trigger.
        'if Game_ModeIsOnStack(eModeQTE) and f >= S2CW_QL + 15 then for _, q in ipairs(QTE_GetQuickTimeAgents() or {}) do local p = q.mProps["QTE - Showing Next Prompt"] and q.promptsCurrent and q.promptsCurrent[1] '
        'if p and AgentExists(p) and not q.bActionLocked then local id = tostring(q) .. p .. tostring(q.promptIndex) if id ~= S2CW_AP then S2CW_AP = id S2CW_AS = f elseif f >= S2CW_AS + 8 then S2CW_QL = f S2CW_P("QTEAGENT " .. p) local a = AgentFind(p) ThreadStart(function() Reticle_SelectAgent(a) QTE_RightTrigger({}) end) end end end end '
        # Struggles: a mash every third frame.
        'if Game_GetMode() == eModeStruggle and f >= S2CW_M + 3 then S2CW_M = f ThreadStart(function() StruggleQTE_OnMash({}) StruggleQTE_OnDeathBlow({}) end) end '
        # Chored movement: the player's path along it.
        'if ChoredMovement_IsActive() and Navigate_IsEnabled() and not ChoredMovement_IsPathing() and not ChoredMovement_Path_Started then ChoredMovement_Path_Started = f ThreadStart(function() ChoredMovement_Path() ChoredMovement_Path_Started = nil end) end '
        # Crafting: lay the torch out, then confirm.
        'if Game_GetMode() == eModeCrafting then if not S2CW_C then S2CW_C = f S2CW_CK = nil S2CW_LAY(recipe_torch) elseif not S2CW_CK and f >= S2CW_C + 30 and Crafting_IsItemBuilt(recipe_torch) and not Crafting_IsPlayingPlacementChore() then S2CW_CK = f elseif S2CW_CK and f == S2CW_CK + 20 then S2CW_P("CRAFTCHECK") ThreadStart(Crafting_CheckRecipe) end end '
        # A station: its first selectable, shown logical object, used.
        'if Game_GetMode() == eModeStation then if not S2CW_ST then S2CW_ST = f elseif f == S2CW_ST + 30 then for _, n in ipairs({"obj_logicalGauntlet", "obj_logicalCeilingHole", "obj_logicalDiamond1", "obj_logicalDiamond2", "obj_logicalBlock1"}) do local a = AgentFind(n) '
        'if a and AgentGetProperty(a, "Game Selectable") and not AgentIsHidden(a) then S2CW_P("STATIONUSE " .. n) ThreadStart(function() Game_UseAgent(a) end) break end end end else S2CW_ST = nil end '
        'end) ')
NAV = 'Game_GetMode() ~= nil and Game_GetMode().name == "Navigate" and ScriptManagerGetCurrentScriptName() == "CaveWonders.lua"'
WALK = [
 {
  "at": "Game_GetMode() ~= nil and Game_GetMode().name == \"Navigate\" and AgentGetProperty(\"trigger_dialog_petraFollow\", \"Trigger Enabled\")",
  "do": "S2CW_P(\"PATH petraFollow\") PathAgentTo(Game_GetPlayer(), Vector(-1.48, 3, 65.0))"
 },
 {
  "at": "Game_GetMode() ~= nil and Game_GetMode().name == \"Navigate\" and not PathAgentIsPathing(Game_GetPlayer()) and not AgentGetProperty(\"trigger_dialog_petraFollow\", \"Trigger Enabled\")",
  "do": "S2CW_P(\"USE block sel=\" .. tostring(AgentGetProperty(\"obj_logicalBlock1\", \"Game Selectable\")) .. \" pos \" .. tostring(AgentGetWorldPos(\"obj_logicalBlock1\"))) S2CW_U = GetFrameNumber() ThreadStart(function() Navigate_PathToAndUseAgent(AgentFind(\"obj_logicalBlock1\")) end)"
 },
 {
  "at": "GetFrameNumber() > S2CW_U + 600",
  "do": "S2CW_P(\"AFTER \" .. tostring(AgentGetWorldPos(Game_GetPlayer())) .. \" \" .. tostring(Game_GetMode() and Game_GetMode().name))"
 }
]
steps = [
  {"at": 'ScriptManagerGetCurrentScriptName() == "CaveWonders.lua" and rawget(_G, "Callback_OnPostUpdate") ~= nil and rawget(_G, "recipe_torch") ~= nil', "do": AUTO},
] + WALK
extra = sys.argv[1] if len(sys.argv) > 1 else None
if extra:
  steps += json.load(open(extra))
print(json.dumps(steps, indent=1))
