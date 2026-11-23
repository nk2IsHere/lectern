--[[ Beacon Town: the pressure plate first. Its use is a sequence (env_beaconTown use_pressurePlate): the first use
plays its _1 exchange, the next three its _2, and the fifth hides the plate and plays _3, the pistons knocking Jesse
down; the drive picks the least-used agent, so the plate counted -4 is used five times before the town’s others. ]]
if S2R_USED and not rawget(_G, "S2B_PL") then S2B_PL = true S2R_USED["obj_logicalPressurePlate"] = -4 end
