-- Turns on the current camera's Bokeh depth of field (module_camera.prop "Use Bokeh"), so the frame
-- draws FX_BokehRaster with its geometry shader (BOKEH_GS); the program and arithmetic stay the exe's.
local cam = GetCurrentCamera and GetCurrentCamera() or SceneGetCamera(SceneGetActive and SceneGetActive() or "adv_orderHallTreasureRoom201.scene")
local props = AgentGetProperties(cam)
PropertySet(props, "Use Bokeh", true)
PropertySet(props, "Use High Quality DOF", true)
return { camera = AgentGetName(cam), bokeh = PropertyGet(props, "Use Bokeh") }
