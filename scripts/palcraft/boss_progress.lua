local M = {}
local copy = require("palcraft/logistics").Copy
local Species = require("palcraft/species")
local stages = { cub = true, stage1 = true, morphed = true, evolved = true, ascended = true }

function M.Hero(data)
    if type(data) ~= "table" or type(data.id) ~= "string" then return end
    local species = data.species
    local def = Species.Get(species)
    local stage = stages[data.stage] and data.stage or "stage1"
    local form = data.form
    local affinity = def and stage == "ascended" and (form == "shadow_" .. species or form == "lunar_" .. species)
    if form ~= "base" and not affinity and not Species.Form(species, form) then form = nil end
    return { id = data.id, owner = data.owner, nickname = data.nickname, species = def and species,
        stage = stage, form = form, shiny = data.shiny == true, everstone = data.everstone == true }
end

function M.Heroes(entries)
    local heroes = {}
    for _, hero in ipairs(type(entries) == "table" and entries or {}) do
        if #heroes >= 25 then break end
        heroes[#heroes + 1] = M.Hero(hero)
    end
    return heroes
end

local function entry(value)
    if value == true then return { count = 1, first_day = 0, heroes = {} } end
    if type(value) == "number" then value = { count = value } end
    if type(value) ~= "table" or type(value.count) ~= "number" or value.count ~= value.count
        or value.count < 1 or value.count > 1000000000 then return nil end
    local first = value.first_day
    if type(first) ~= "number" or first ~= first or first < 0 or first > 10000000 then first = 0 end
    return { count = math.floor(value.count), first_day = math.floor(first), heroes = M.Heroes(value.heroes) }
end
function M.Merge(...)
    local result = {}
    for i = 1, select("#", ...) do
        local source = select(i, ...)
        source = type(source) == "table" and (source.bosses or source) or {}
        for id, value in pairs(source) do
            local clean = type(id) == "string" and #id <= 80 and id:match("^[%w_]+$") and entry(value)
            if clean then
                local old = result[id]
                if old then
                    clean.count, clean.first_day = math.max(old.count, clean.count), math.min(old.first_day, clean.first_day)
                    if #old.heroes > 0 then clean.heroes = old.heroes end
                end
                result[id] = clean
            end
        end
    end
    return result
end
function M.Sync(player)
    local society = TheWorld and TheWorld.components and TheWorld.components.pal_society
    local world = society and society.boss_personal
    -- DST can restore several player records before assigning their userids.
    -- An empty key from an older save cannot be attributed to any one player.
    if world then world[""] = nil end
    local id = player and player.userid
    local bound = type(id) == "string" and #id > 0 and #id <= 128
    local merged = M.Merge(player and player.pal_boss_progress, bound and world and world[id])
    if player then player.pal_boss_progress = copy(merged) end
    if bound and world then world[id] = copy(merged) end
    return merged
end
function M.Install(env)
    env.AddPlayerPostInit(function(player)
        if not env.GLOBAL.TheWorld.ismastersim then return end
        local save, load = player.OnSave, player.OnLoad
        player.OnSave = function(inst, data, ...)
            local refs = save and save(inst, data, ...)
            data.pc_boss_progress = { version = 4, bosses = M.Sync(inst) }
            return refs
        end
        player.OnLoad = function(inst, data, ...)
            if load then load(inst, data, ...) end
            local progress = data and data.pc_boss_progress
            if type(progress) == "table" and progress.version == 4 then inst.pal_boss_progress = M.Merge(inst.pal_boss_progress, progress.bosses) end
            M.Sync(inst)
        end
        player:DoTaskInTime(0, function() M.Sync(player) end)
    end)
end
return M
