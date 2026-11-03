-- Bokeh Quality 2 (the debug render-system pref) and the current camera's Bokeh depth of field, to
-- see which FX_BokehRaster programs the exe picks at that quality (BOKEH_GS draws with the geometry stage).
PropertySet("project_render_system.prop", "Render - Bokeh Quality", 2)
local cam = GetCurrentCamera and GetCurrentCamera() or SceneGetCamera(SceneGetActive and SceneGetActive() or "adv_orderHallTreasureRoom201.scene")
local props = AgentGetProperties(cam)
PropertySet(props, "Use Bokeh", true)
PropertySet(props, "Use High Quality DOF", true)
return { camera = AgentGetName(cam), quality = PropertyGet("project_render_system.prop", "Render - Bokeh Quality") }
