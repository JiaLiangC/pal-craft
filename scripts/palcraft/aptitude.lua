local species = require("palcraft/species")
local M = {}

-- Roll once on creation, not on reload, evolution, assignment or appearance changes.
function M.RollOffset(id)
    if type(id) ~= "string" or #id == 0 then return 0 end
    local value = 0
    for i = 1, #id do value = (value * 131 + id:byte(i)) % 2147483647 end
    return value % 41 - 20
end

local function resolve(inst)
    if type(inst) == "string" then return species.Get(inst) end
    if type(inst) ~= "table" then return end
    local s = inst.components and inst.components.pal_genetics or inst
    return inst.pal_species or species.Get(s.species or inst.species or inst.id), s
end

function M.Profile(inst, form_id)
    local def, s = resolve(inst)
    if not def then return nil end
    local g = s and (s.growth or s)
    local career = s and s.career
    local from = g and g.stage == "ascended" and career and career.ascended_from
    local form = species.Form(def.id, form_id or from or (g and g.form))
    if form_id and form_id ~= "base" and not form then return nil end
    local base = form and form.aptitude or def.aptitude
    local offset = career and career.aptitude_offset
    if type(offset) ~= "number" or offset % 1 ~= 0 then offset = 0 end
    offset = math.max(-20, math.min(20, offset))
    -- Transfer the same amount on both axes. A butterfly never borrows from combat.
    local p, c, u = base.production, base.combat, base.support
    local other = def.noncombatant and u or c
    local shift = math.max(20 - p, math.min(other - 20, offset))
    p = p + shift
    if def.noncombatant then u = u - shift else c = c - shift end
    local profile = { production = p, combat = c, support = u, offset = offset, applied_offset = shift,
        form = form and form.id }
    if def.id == "butterfly" then
        profile.flower = math.floor(p * .75 + .5)
        profile.farm = p - profile.flower
    end
    return profile
end

function M.Rank(inst, role)
    local def = resolve(inst)
    if not def then return 0 end
    if role == "guard" then
        local c = M.Profile(inst).combat
        return c >= 100 and 3 or c >= 50 and 2 or c > 0 and 1 or 0
    end
    return def.work_roles[role] or 0
end

local stars = { 80, 100, 120 }
local mean = {}
for id, def in pairs(species.All) do
    local total, count = 0, 0
    for role, rank in pairs(def.work_roles) do
        if role ~= "guard" and role ~= "explore" then
            total, count = total + stars[rank], count + 1
        end
    end
    if count > 0 then mean[id] = total / count end
end

function M.WorkIndex(inst, role, profile)
    local def = resolve(inst)
    if not def or not def.work_roles[role] or role == "guard" then return nil end
    local p = profile or M.Profile(inst)
    if role == "explore" then return p.support end
    -- Watering belongs to farm care, not a second pool of production points.
    if p.flower then return role == "flower" and p.flower or p.farm end
    return p.production * stars[def.work_roles[role]] / mean[def.id]
end

-- Horizontal tuning affects one action clock and one combat payload, not health,
-- attack cadence, carrying capacity, drops or the vertical growth multipliers.
function M.WorkScale(index)
    return index and .55 + .0045 * index or 1
end

function M.CombatScale(profile)
    local c = profile.combat
    return c == 0 and 0 or c < 100 and (.15 + .0085 * c) or 1 + .0025 * (c - 100)
end

return M
