-- Offline input for the native aiming clips. No simulation or gameplay scripts.
package.path = "scripts/?.lua;" .. package.path
local area = require("palcraft/skill_area")
local points = {}
for _, clip in ipairs({ "aim_circle", "aim_cone", "aim_beam" }) do
    local def = area.Profiles[clip]
    for frame = 0,def.frames-1 do
        local distance = def.frames > 1 and frame/area.Samples or nil
        area.Outline(points, def, distance)
        io.write(clip)
        for i=1,points.count*2 do io.write(string.format(" %.8f", points[i])) end
        io.write("\n")
    end
end
