-- Shared world-space geometry. Distances are world units, not animation texels.
local M = {}
-- Directional scrub tracks use one sample per eighth of a world unit. At
-- sqrt(2)*r the whole cone disk fits; at r the beam no longer crosses x=0.
M.Samples = 8
M.Profiles = {
    aim_circle = { radius = 3, frames = 1 },
    aim_cone = { radius = 3, frames = 35, cone = true },
    aim_beam = { radius = 6, frames = 49, beam = true },
}

function M.Track(skill, distance)
    local clip = distance and (skill.beam and "aim_beam" or "aim_cone") or "aim_circle"
    local profile = M.Profiles[clip]
    local scale = skill.radius / profile.radius
    local frame = math.min(profile.frames - 1, math.floor((distance or 0)*M.Samples/scale + .5))
    return clip, frame, scale
end

-- In the caster's local plane, x points towards the primary target.
-- A negative span is behind the caster. A missing direction retains the
-- original circular fallback when caster and target coincide.
local function halfWidth(skill, x)
    if x < 0 then return -1 end
    return skill.beam and 1 or x
end

function M.Direction(skill, ax, az, tx, tz)
    if not (skill.beam or skill.cone) then return end
    local dx, dz = tx-ax, tz-az
    local length = math.sqrt(dx*dx+dz*dz)
    if length > 0 then return dx/length, dz/length, length end
end

-- The caller has already queried the target-centred disk and decided which
-- entities are eligible. The primary target itself is never filtered here.
function M.InDirection(skill, ux, uz, dx, dz)
    if not ux then return true end
    return math.abs(ux*dz-uz*dx) <= halfWidth(skill, ux*dx+uz*dz)
end

-- Outline the intersection, closing the short vertical edge of a beam where
-- its centre disk crosses the caster. Reuse the coordinate arrays per effect.
function M.Outline(points, skill, distance)
    local r = skill.radius
    local n = 0
    local function add(x,z)
        n = n+1
        points[2*n-1], points[2*n] = x,z
    end
    if not distance then
        for i=0,39 do
            local phase = i*math.pi/20
            add(r*math.cos(phase),r*math.sin(phase))
        end
    else
        local left = math.max(-r,-distance)
        -- Include each junction of straight and circular edges exactly.
        local cuts = {left,r}
        if skill.beam then
            if r>1 then
                local x = math.sqrt(r*r-1)
                if -x>left then cuts[#cuts+1] = -x end
                cuts[#cuts+1] = x
            end
        else
            local discriminant = 2*r*r-distance*distance
            if discriminant>0 then
                local w = math.sqrt(discriminant)
                for _,x in ipairs({(-distance-w)/2,(-distance+w)/2}) do
                    if x>left and x<r then cuts[#cuts+1] = x end
                end
            end
        end
        table.sort(cuts)
        for j=2,#cuts do
            local a,b = math.acos(cuts[j-1]/r),math.acos(cuts[j]/r)
            local steps = math.max(1,math.ceil((a-b)*7))
            for i=0,steps-1 do
                local angle = a+(b-a)*i/steps
                local x = r*math.cos(angle)
                -- The first section can be at x == -distance to float precision.
                add(x,math.min(r*math.sin(angle),halfWidth(skill,math.max(0,x+distance))))
            end
        end
        add(r,0)
        for i=n-1,1,-1 do add(points[2*i-1],-points[2*i]) end
    end
    points.count = n
    return points
end

return M
