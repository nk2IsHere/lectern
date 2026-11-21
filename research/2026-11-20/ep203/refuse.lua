--[[ refuse.lua: injected into the drive so the office's warden question (the answer's curly apostrophe as Lua byte escapes, as the exe's bytes and as the port reads the button's Text String back: see docs/areas/s2.md Open items) takes its other answer (the drive answers the least-tried text first). (a block comment: mkdrive.py joins the lines) ]]
if S2R_P and not rawget(_G, "S2G3_ALT") then
  S2G3_ALT = true
  S2R_CC = S2R_CC or {}
  S2R_CC["Okay, I\226\128\153ll work for you."] = 9
  S2R_CC["Okay, I\195\162\194\128\194\153ll work for you."] = 9
  S2R_P("ALT refuse seeded")
end
