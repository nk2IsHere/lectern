--[[ The sea temple centre, set B: the shield wall built. The artifact talk ends in a station, whose step takes the
first shown, selectable agent of S2R_STATIONS (else the least-used agent by name: the arrow tower first), so the
wall goes first there. ]]
S2C_WANT = "obj_logicalShieldWall"
if S2R_STATIONS and not rawget(_G, "S2C_SB") then S2C_SB = true table.insert(S2R_STATIONS, 1, "obj_logicalShieldWall") end
