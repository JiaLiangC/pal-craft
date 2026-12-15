local M = {}
local copy = require("palcraft/logistics").Copy
local function entry(value)
    if value == true then return { count = 1, first_day = 0, heroes = {} } end
    if type(value) == "number" then value = { count = value } end
    if type(value) ~= "table" or type(value.count) ~= "number" or value.count ~= value.count
        or value.count < 1 or value.count > 1000000000 then return nil end
    local first = value.first_day
    if type(first) ~= "number" or first ~= first or first < 0 or first > 10000000 then first = 0 end
    local heroes = {}
    for _, hero in ipairs(type(value.heroes) == "table" and value.heroes or {}) do
        if #heroes >= 25 then break end
        if type(hero) == "table" and type(hero.id) == "string" then
            heroes[#heroes + 1] = { id = hero.id, owner = hero.owner, species = hero.species, nickname = hero.nickname }
        end
    end
    return { count = math.floor(value.count), first_day = math.floor(first), heroes = heroes }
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
    local merged = M.Merge(player and player.pal_boss_progress, world and player and world[player.userid])
    if player and player.userid then
        player.pal_boss_progress = copy(merged)
        if world then world[player.userid] = copy(merged) end
    end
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
