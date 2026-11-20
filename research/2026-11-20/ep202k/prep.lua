local name = "freeBuild_wonderlandRideAStatue"
local had = SaveLoad_GetSlotValue(name)
local slot = GetPreferences()["Saved Game Bundle"]
if had then PropertyRemove(BundleGetResource(slot, "metadata_slot.prop"), name) end
LogicSet("2 - Completed Statue", true)
local d1, d2 = SaveLoad_GetCheckpointDialog()
local latest = SaveLoad_GetLatestSave()
return {slot = tostring(slot), had = tostring(had), now = tostring(SaveLoad_GetSlotValue(name)), loaded = tostring(Game_GetLoaded()), cp = tostring(d1) .. "/" .. tostring(d2), latest = tostring(latest)}
