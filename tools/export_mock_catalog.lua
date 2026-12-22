-- Static projection only. The browser never needs a running world or a Lua VM.
package.path = "./scripts/?.lua;./?.lua;" .. package.path
unpack = unpack or table.unpack
local json = require("tools/sim/json")
local species = require("palcraft/species")
local talents = require("palcraft/talents")
local skills = require("palcraft/pal_skills")
local text = require("palcraft/strings")
local notes = require("palcraft/field_notes")
local spheres = require("palcraft/tuning").SPHERES
local roles = require("palcraft/career_data").RoleNames
local supply = require("palcraft/battle_supply")
local bosses = {}
for _, boss in ipairs(require("palcraft/pal_world_loop").Bosses) do
    bosses[boss.id] = boss.name
end

local out = { species = {}, moves = {}, xp = require("palcraft/pal_growth").XpThresholds }
for _, id in ipairs(skills.Ordered) do
    local def, card = skills.Skills[id], text.Skills[id]
    local book = skills.Books["pc_skillbook_" .. id]
    local who, item, amount = supply.RecipeFor(id)
    local needs = {}
    for _, boss in ipairs(def.bosses_any or def.bosses_all or {}) do
        needs[#needs + 1] = assert(bosses[boss], boss)
    end
    out.moves[#out.moves + 1] = {
        id=id, name=card.name, kind=text.SkillKinds[card.kind], effect=card.effect,
        cooldown=def.cooldown, source=def.source or (book and book.source),
        preset=def.preset or (def.category == "life" and "camp" or "adventure"),
        bookTier=book and book.tier, bosses=needs, any=def.bosses_any ~= nil,
        levelAlternative=def.level_alternative,
        extraFor=who and text.Species[who], extra=who and (text.ItemName(item) .. " ×" .. amount),
    }
end

-- Use the game's compatibility function rather than inferring permissions
-- from the translated job label. The first row covers the unevolved form.
local function allowed(id, form, level)
    local state = { species=id, form=form, stage=form and "evolved" or "stage1", level=level }
    local result = {}
    for _, skill in ipairs(skills.Ordered) do
        if skills.Compatible(state, skill) then result[#result + 1] = skills.Skills[skill].name end
    end
    return result
end
local function default(id, stage, form)
    local skill = skills.DefaultSkillFor(id, stage, form)
    return skill and skills.Skills[skill].name
end
local function job(def, branch)
    local role = branch and branch.role or def.primary
    if role == "guard" then return text.Roles[branch and branch.combat_role or def.combat_role] or "强攻" end
    return roles[role]
end
for _, id in ipairs(text.SpeciesOrder) do
    local d, talent = species.Get(id), talents.Get(id)
    local row = {
        id=id, name=text.Species[id], element=text.Attributes[d.element], role=d.primary, job=job(d),
        health=d.health, damage=d.damage, canFight=d.can_fight, faction=d.faction,
        habitat=notes.habitats[id], location=notes.habitats[notes.habitats[id]], clue=notes.fieldNotes[id],
        activity=notes.activity[d.activity], diet=notes.diets[d.diet], sphere=d.sphere and spheres[d.sphere].name,
        bredOnly=d.bred_only, talent=talent.name, habit=talent.description, forms={},
        defaults={default(id, "stage1"), default(id, "morphed")}, allowed=allowed(id, nil, 5),
    }
    local young = allowed(id, nil, 1)
    if #young ~= #row.allowed then row.young = young end
    for _, f in ipairs(d.forms) do
        local cost, options = {}, {}
        for item, n in pairs(f.materials or {}) do cost[text.ItemName(item)] = n end
        for _, item in ipairs(f.catalyst_any or {}) do options[#options + 1] = text.ItemName(item) end
        row.forms[#row.forms + 1] = {
            id=f.id, name=f.name, job=job(d, f), role=f.role, element=text.Attributes[f.element or d.element],
            skill=default(id, "evolved", f.id), allowed=allowed(id, f.id, 12),
            cost=cost, options=options, bond=f.bond, moon=f.fullmoon, storm=f.thunderstorm,
            rescue=f.rescue and f.condition_any, faction=f.faction,
        }
    end
    out.species[#out.species + 1] = row
end
io.write(json.encode(out))
