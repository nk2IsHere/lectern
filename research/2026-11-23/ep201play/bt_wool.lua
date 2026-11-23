--[[ Beacon Town: the pagoda in wool (bt_wood.lua’s way, the pink wool pile first). ]]
if S2R_USED and not rawget(_G, "S2B_WL") then S2B_WL = true table.insert(S2R_STATIONS, 1, "obj_logicalWoolPink") S2R_USED["obj_logicalStoneBeaconTown"] = 50 S2R_USED["obj_logicalWoodBeaconTown"] = 50 end
