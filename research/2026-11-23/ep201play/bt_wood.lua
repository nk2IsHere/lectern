--[[ Beacon Town: the pagoda in wood. Its station takes the first shown, selectable agent of S2R_STATIONS, so the
wood pile goes first there; the stone and wool piles count as used. ]]
if S2R_USED and not rawget(_G, "S2B_WD") then S2B_WD = true table.insert(S2R_STATIONS, 1, "obj_logicalWoodBeaconTown") S2R_USED["obj_logicalStoneBeaconTown"] = 50 S2R_USED["obj_logicalWoolPink"] = 50 end
