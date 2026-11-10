"""rest_drive.py <steps.json>…: Ep201's drive past CaveWonders (mcsm_game
input/drive_script.dart; the exe's through research/2026-11-04/s2g1/
drive_lua.py) on stdout. Every step's condition first installs, once per
Lua state, a post-update autopilot (research/2026-11-10/cw/cw_drive.py's,
made scene-free; every game call runs in a thread, as a call
that waits loops forever on the port's main state): chored movements, QTE keys and agent prompts, struggles,
crafting (the first recipe the inventory can make) and its confirm, a station's first
shown, selectable logical object (S2R_STATIONS), free builds completed,
and combat's attacks at range. A scene reset makes a new Lua state, so the
install rides in the conditions, which both sides test after each frame.
The steps files hold the scenes' own walks and uses ({"at", "do"}), whose
conditions may use S2R_NAV (free walk in that script) and S2R_P (log).
WATCH=0 leaves out the mode log. Choices are the drive's (the first shown
button): runs pass no picks to the clickers (debug_run --choose=0,…; the
exe's rest/debug_frames.txt clicks nothing)."""
import json, os, sys

# QTE keys by code: W, S, A, D, E, Q (kEventCodeW and the like are Assets.lua's, which
# ProjectInclude.lua requires in tool builds only: nil in the shipped game's Lua).
QTE = ('S2CW_QP = nil S2CW_QS = 0 S2CW_QL = -100 S2CW_QK = nil '
       'S2CW_Q = function() local keys = {up = 87, down = 83, left = 65, right = 68, a = 69, b = 69, x = 81, y = 81} '
       'for _, q in ipairs(QTE_GetQuickTimeAgents() or {}) do if q.mProps["QTE - Showing Next Prompt"] and q.promptsCurrent and q.promptsCurrent[1] then '
       'local p = string.lower(q.promptsCurrent[1]) local id = tostring(q) .. p .. tostring(q.promptIndex) '
       'if id ~= S2CW_QP then S2CW_QP = id S2CW_QS = GetFrameNumber() end '
       'local ready = not (q.timedButtons and q.timedButtons["bTimed" .. string.upper(p)]) or q.timedButtons["bReady" .. string.upper(p)] '
       'if not keys[p] and not AgentExists(p) and S2R_QU ~= id then S2R_QU = id S2R_P("QTEUNKNOWN " .. p .. " " .. tostring(q.mProps["QTE Prompt - " .. tostring(q.promptIndex)])) end '
       'if keys[p] and ready and GetFrameNumber() >= S2CW_QS + 8 and GetFrameNumber() >= S2CW_QL + 15 then return keys[p] end end end return nil end ')
LAY = ('S2CW_LAY = function(recipe) ThreadStart(function() '
       'local rows = {{"BottomLeft", "Bottom", "BottomRight"}, {"MiddleLeft", "Middle", "MiddleRight"}, {"TopLeft", "Top", "TopRight"}} '
       'for r = 1, 3 do for c = 1, 3 do local want = recipe[r] and recipe[r][c] local slot = AgentFind("obj_logicalCrafting" .. rows[r][c]) '
       'if want and slot and not Crafting_IsSlotFilled(r, c) then for n = 1, 16 do local b = AgentFind("ui_inventory_icon" .. n) '
       'local item = b and Inventory_GetItemFromButton(b) if item and (item.propValue or 0) > 0 and string.match(string.lower(item.key), string.lower(want)) then '
       'Crafting_CursorSelect(nil, b) Crafting_CursorSelect(slot, nil) Yield() Crafting_CursorSelect(nil, nil) WaitForNextFrame() while Crafting_IsPlayingPlacementChore() do WaitForNextFrame() end break end end end end end end) end ')
WATCH = ('local m = ScriptManagerGetCurrentScriptName() .. "/" .. (Game_GetMode() and Game_GetMode().name or "nil") .. "/" .. tostring(rawget(_G, "ChoredMovement_IsActive") and ChoredMovement_IsActive()) '
         'if m ~= S2CW_LM then S2CW_LM = m S2R_P("WATCH " .. GetFrameNumber() .. " " .. m) end ') if os.environ.get('WATCH', '1') != '0' else ''
# H is the harness's (the every code's environment, not _G); the session has none.
LOG = 'S2R_P = function(s) if H then H.emit({type = "cw", s = s}) else print(s) end end '
PICK = ('S2R_USED = {} S2R_PICK = function() local best, bn = nil, nil local sc = Game_GetScene() if type(sc) == "string" then sc = sc .. ".scene" end '
        'for _, a in ipairs(SceneGetAgents(sc) or {}) do local n = AgentGetName(a) '
        'if AgentGetProperty(a, "Game Selectable") and not AgentIsHidden(a) and a ~= Game_GetPlayer() and not string.match(n, "^blocker") then local u = S2R_USED[n] or 0 '
        'if not best or u < bn or (u == bn and n < AgentGetName(best)) then best, bn = a, u end end end '
        'return best, bn end '
        # The next enabled dialog trigger not yet walked into, by name.
        'S2R_TW = {} S2R_TRIG = function() local best = nil local sc = Game_GetScene() if type(sc) == "string" then sc = sc .. ".scene" end '
        'for _, a in ipairs(SceneGetAgents(sc) or {}) do local n = AgentGetName(a) '
        'if string.match(n, "^trigger_dialog") and AgentGetProperty(a, "Trigger Enabled") and not S2R_TW[n] and (not best or n < AgentGetName(best)) then best = a end end return best end ')
# A use as the reticle makes it (Reticle.lua's verb select): the agent's verbs, the next one in turn
# for each use of it (or the one VERBS names for it), its choice pre-selected, then the path to the
# agent and its use. VERBS: the sea temple's door puzzle (SeaTempleInterior.lua's kDoorPuzzleSolution).
VERBS = ('{obj_logicalSlot1 = "Dark Prismarine", obj_logicalSlot2 = "Sea Lantern", obj_logicalSlot3 = "Sea Lantern", '
         'obj_logicalSlot4 = "Dark Prismarine", obj_logicalSlot5 = "Dark Prismarine"}')
# The recipe to lay out: the first of these globals the inventory holds every ingredient of.
RPICK = ('S2R_RPICK = function() for _, k in ipairs({"recipe_seaLantern", "recipe_prismarine", "recipe_torch", "recipe_pumpkinPie", "recipe_cake", "recipe_sugar"}) do local r = rawget(_G, k) '
         'if type(r) == "table" then local need, ok = {}, true for y = 1, 3 do for x = 1, 3 do local w = r[y] and r[y][x] if w then need[w] = (need[w] or 0) + 1 end end end '
         'for w, n in pairs(need) do local it = Inventory_GetItemFromName("inventory - " .. w) if not it or (it.propValue or 0) < n then ok = false end end '
         'if ok then S2R_P("RECIPE " .. k) return r end end end S2R_P("RECIPE none") return nil end ')
USE = ('S2R_VERB = ' + VERBS + ' S2R_VU = {} S2R_USE = function(a) local n = AgentGetName(a) local k = S2R_VU[n] or 0 S2R_VU[n] = k + 1 '
       'ReticleVerbs_BuildVerbData(a) local vs = ReticleVerbs_GetAvailableVerbs() or {} local nv = table.getn(vs) '
       'local v = nil local want = S2R_VERB[n] if want then for _, c in ipairs(vs) do if c.Text == want then v = c end end end '
       'if nv > 0 then v = v or vs[k % nv + 1] S2R_P("USE " .. n .. " " .. tostring(v.Text)) ReticleVerbs_SetActiveVerb(v) '
       'if v["Choices Node ID"] then Dialog_PreSelectChoice(v["Choices Node ID"], v["Target Node"]) end Navigate_PathToAndUseAgent(a, v["Target Node"]) '
       'else S2R_P("USE " .. n) Navigate_PathToAndUseAgent(a) end end ')
STATIONS = '{"obj_logicalGauntlet", "obj_logicalCeilingHole", "obj_logicalDiamond1", "obj_logicalDiamond2", "obj_logicalBlock1"}'
AUTO = (LOG + QTE + LAY + PICK + RPICK + USE + 'S2CW_LM = "" S2CW_M = -100 S2CW_C = nil S2CW_AP = nil S2CW_AS = 0 S2R_AL = -100 S2R_AR = nil '
        'S2R_STATIONS = rawget(_G, "S2R_STATIONS") or ' + STATIONS + ' S2R_EXPLORE = ' + ('true' if os.environ.get('EXPLORE') else 'false') + ' S2R_IDLE = 0 '
        'S2R_FN = function() local f = GetFrameNumber() ' + WATCH +
        # QTE prompts: the key down, then up two frames later.
        'if S2CW_QK and f >= S2CW_QL + 2 then InputMapperQueueEvent(S2CW_QK, 1) S2CW_QK = nil end '
        'if Game_ModeIsOnStack(eModeQTE) and not S2CW_QK then local k = S2CW_Q() if k then S2CW_QK = k S2CW_QL = f S2R_P("QTEKEY " .. k .. " " .. tostring(S2CW_QP)) InputMapperQueueEvent(k, 0) end end '
        # An agent prompt: the agent picked with the reticle, then the trigger.
        'if Game_ModeIsOnStack(eModeQTE) and f >= S2CW_QL + 15 then for _, q in ipairs(QTE_GetQuickTimeAgents() or {}) do local p = q.mProps["QTE - Showing Next Prompt"] and q.promptsCurrent and q.promptsCurrent[1] '
        'if p and AgentExists(p) and not q.bActionLocked then local id = tostring(q) .. p .. tostring(q.promptIndex) if id ~= S2CW_AP then S2CW_AP = id S2CW_AS = f elseif f >= S2CW_AS + 8 then S2CW_QL = f S2R_P("QTEAGENT " .. p) local a = AgentFind(p) ThreadStart(function() Reticle_SelectAgent(a) QTE_RightTrigger({}) end) end end end end '
        # Struggles: a mash every third frame.
        'if Game_GetMode() == eModeStruggle and f >= S2CW_M + 3 then S2CW_M = f ThreadStart(function() StruggleQTE_OnMash({}) StruggleQTE_OnDeathBlow({}) end) end '
        # Chored movement: the player's path along it.
        'if rawget(_G, "ChoredMovement_IsActive") and ChoredMovement_IsActive() and Navigate_IsEnabled() and not ChoredMovement_IsPathing() and not ChoredMovement_Path_Started then ChoredMovement_Path_Started = f ThreadStart(function() ChoredMovement_Path() ChoredMovement_Path_Started = nil end) end '
        # Crafting: lay the recipe out, then confirm; still crafting 90 frames later, the next recipe;
        # none the inventory can make: backed out, as the back button does.
        'if Game_GetMode() == eModeCrafting then local rc = S2CW_RC if not S2CW_C then rc = S2R_RPICK() S2CW_RC = rc end if not rc then S2CW_C = S2CW_C or f if f == S2CW_C + 60 then S2R_P("CRAFTBACK") ThreadStart(function() Crafting_LeaveSlotSelection() Crafting_ClearTable() Crafting_Exit() end) end elseif not S2CW_C then S2CW_C = f S2CW_CK = nil S2R_P("CRAFT") S2CW_LAY(rc) elseif not S2CW_CK and f >= S2CW_C + 30 and Crafting_IsItemBuilt(rc) and not Crafting_IsPlayingPlacementChore() then S2CW_CK = f elseif S2CW_CK and f == S2CW_CK + 20 then S2R_P("CRAFTCHECK") ThreadStart(Crafting_CheckRecipe) elseif S2CW_CK and f == S2CW_CK + 110 then S2CW_C = nil end else S2CW_C = nil end '
        # A station: its first selectable, shown logical object of S2R_STATIONS, else the least-used
        # selectable agent of the game scene; again every 90 frames while the station stays.
        'if Game_GetMode() == eModeStation then if not S2CW_ST then S2CW_ST = f elseif (f - S2CW_ST) % 90 == 30 then local a = nil for _, n in ipairs(S2R_STATIONS) do local c = AgentFind(n) '
        'if c and AgentGetProperty(c, "Game Selectable") and not AgentIsHidden(c) then a = c break end end if not a then local b, bn = S2R_PICK() if b then S2R_USED[AgentGetName(b)] = bn + 1 a = b end end '
        'if a then S2R_P("STATION " .. AgentGetName(a)) ThreadStart(function() S2R_USE(a) end) end end else S2CW_ST = nil end '
        # A free build: completed as it stands.
        'if Game_ModeIsOnStack(eModeFreeBuild) then if not S2R_B then S2R_B = f elseif f == S2R_B + 30 then S2R_P("BUILDDONE") ThreadStart(Build_OnComplete) end else S2R_B = nil end '
        # Combat: the primary attack at the active target in range, released three frames later; out of
        # range, a path towards it every 30 frames.
        'if S2R_AR and f >= S2R_AR + 3 then S2R_AR = nil if Combat_IsActive() then ThreadStart(function() CombatPlayer_AttackRelease(nil) end) end end '
        'if rawget(_G, "Combat_IsActive") and Combat_IsActive() and not S2R_AR and f >= S2R_AL + 20 and not Game_ModeIsOnStack(eModeQTE) then local j = Game_GetPlayer() local t = j and AgentFind(AgentGetProperty(j, "Combat Character - Active Target")) '
        'if t and VectorDistance(AgentGetWorldPos(j), AgentGetWorldPos(t)) < 2.2 then S2R_AL = f S2R_AR = f S2R_P("ATTACK " .. AgentGetName(t)) ThreadStart(function() CombatPlayer_AttackPrimary(nil) end) '
        'elseif t and f >= (S2R_AW or -100) + 30 then S2R_AW = f S2R_P("APPROACH " .. AgentGetName(t)) PathAgentTo(j, AgentGetWorldPos(t)) end end '
        # Peek: every 60 still frames, in turn, the next direction that has a chore (up, down, left,
        # right) pressed for five frames through Peek.lua's own handlers, then an agent the peek shows that
        # is not used yet, else a select (its selected dialog).
        'if S2R_PU and f >= S2R_PU then S2R_PU = nil local pf = S2R_PF ThreadStart(function() pf({type = 1}) end) end '
        'if Game_GetMode() == eModePeek and not Peek_IsTransitioning() then S2R_PI = (S2R_PI or 0) + 1 else S2R_PI = 0 end '
        'if not Game_ModeIsOnStack(eModePeek) then S2R_PN = 0 end '
        'if S2R_PI >= 60 then S2R_PI = 0 local fs = {Peek_OnUp, Peek_OnDown, Peek_OnLeft, Peek_OnRight} local ks = {"Up", "Down", "Left", "Right"} '
        'local pa, pu = nil, nil if S2R_PS then pa, pu = S2R_PICK() end '
        'if pa and pu == 0 then S2R_PS = nil S2R_USED[AgentGetName(pa)] = 1 S2R_P("PEEKUSE " .. AgentGetName(pa)) ThreadStart(function() S2R_USE(pa) end) '
        'elseif S2R_PS then S2R_PS = nil S2R_P("PEEKSELECT " .. tostring(AgentGetProperty("logic_peek", "Peek - Selected Dialog"))) ThreadStart(function() Peek_OnSelect({}) end) else local done = false '
        'for i = (S2R_PN or 0) + 1, 4 do if AgentGetProperty("logic_peek", "Peek - Chore " .. ks[i]) then S2R_PN = i S2R_PF = fs[i] S2R_PU = f + 5 S2R_PS = true S2R_P("PEEK " .. ks[i]) local pf = S2R_PF ThreadStart(function() pf({type = 0}) end) done = true break end end '
        'if not done then S2R_PN = 0 end end end '
        # Death: the continue button 60 frames after the death screen shows (a checkpoint reload).
        'if Game_GetMode() == eModeDialogBox and Death_InProgress() then S2R_DT = S2R_DT or f if f == S2R_DT + 60 then S2R_P("DEATH continue") ThreadStart(function() Death_OnButtonPress({}) end) end else S2R_DT = nil end '
        # The end of the episode: the stats menu's continue, 60 frames after the closing credits end.
        'if not S2R_EC and Game_GetMode() == eModeMenu and rawget(_G, "Menu_Stats_EndEpisodeContinue") and rawget(_G, "Credits_IsPlaying") and not Credits_IsPlaying() and AgentExists("ui_stats_reference") then S2R_MN = (S2R_MN or 0) + 1 '
        'if S2R_MN == 60 then S2R_EC = true S2R_P("ENDCONTINUE") ThreadStart(Menu_Stats_EndEpisodeContinue) end else S2R_MN = 0 end '
        # A choice: the first shown button's choice, 20 frames after it shows (a two-choice list leaves
        # ui_dialog_mouse1 hidden, so the clickers' fixed first button can't take it).
        'local cb = nil if Game_GetMode() == eModeDialog then for i = 1, 4 do local b = AgentFind("ui_dialog_mouse" .. i) if b and not AgentIsHidden(b) then cb = i break end end end '
        'if cb then S2R_CH = S2R_CH or f if f == S2R_CH + 20 then S2R_P("CHOOSE " .. cb .. " " .. tostring(AgentGetProperty("ui_dialog_mouse" .. cb, "Text String"))) local i = cb ThreadStart(function() Dialog_ActivateChoice(i) end) end else S2R_CH = nil end '
        'if S2R_EXPLORE and Game_GetMode() == eModeNavigate and not Navigate_IsPathing() and not Game_ModeIsOnStack(eModeCutscene) then S2R_IDLE = (S2R_IDLE or 0) + 1 else S2R_IDLE = 0 end '
        # Free walk, 90 frames idle: an agent not used yet, else a dialog trigger not walked into yet,
        # else the least-used agent.
        'if S2R_IDLE >= 90 then S2R_IDLE = 0 local best, bn = S2R_PICK() local t = nil if not best or bn > 0 then t = S2R_TRIG() end '
        'if t then S2R_TW[AgentGetName(t)] = true S2R_P("WALK " .. AgentGetName(t)) PathAgentTo(Game_GetPlayer(), AgentGetWorldPos(t)) '
        'elseif best then S2R_USED[AgentGetName(best)] = bn + 1 S2R_P("EXPLORE " .. AgentGetName(best)) ThreadStart(function() S2R_USE(best) end) end end '
        'end Callback_OnPostUpdate:Add(S2R_FN) ')
# The condition wrapper: the autopilot installed once per Lua state, then the step's own test.
INSTALL = 'if rawget(_G, "S2R_FN") == nil and rawget(_G, "Callback_OnPostUpdate") ~= nil and rawget(_G, "QTE_GetQuickTimeAgents") ~= nil then ' + AUTO + ' end '
NAV = ('S2R_NAV = function(s) return Game_GetMode() ~= nil and Game_GetMode().name == "Navigate" and '
       'ScriptManagerGetCurrentScriptName() == s .. ".lua" and not Game_ModeIsOnStack(eModeCutscene) end ')


def wrap(cond):
    return '(function() %s%s return %s end)()' % (INSTALL, NAV, cond)


steps = []
for path in sys.argv[1:]:
    steps += json.load(open(path))
# A last step that never holds keeps the autopilot installing after the scene steps end.
steps.append({'at': 'false', 'do': ''})
print(json.dumps([{'at': wrap(s.get('at', 'true')), 'do': s.get('do', '')} for s in steps], indent=1))
