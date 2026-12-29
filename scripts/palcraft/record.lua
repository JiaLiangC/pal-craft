local M = { VERSION = 4 }
local species = require("palcraft/species")
local traits = require("palcraft/pal_traits")
local skills = require("palcraft/pal_skills")
local growth = require("palcraft/pal_growth")
local gear = require("palcraft/pal_gear")
local function finite(n, low, high)
    return type(n) == "number" and n == n and n >= low and n <= high
end
local function integer(n, low, high) return finite(n, low, high) and n % 1 == 0 end
local function text(s, maximum, empty) return type(s) == "string" and #s <= maximum and (empty or #s > 0) and not s:find("%z") end
function M.ValidID(s) return text(s, 96) and s:match("^[%w_-]+$") ~= nil end
function M.NewID() return require("palcraft/career_data").ID("pal") end
local function strings(list, limit)
    if type(list) ~= "table" then return nil end
    local result, seen, n = {}, {}, 0
    for k, v in pairs(list) do
        if not integer(k, 1, limit) or not text(v, 96) or not v:match("^[%w_-]+$") or seen[v] then return nil end
        result[k], seen[v], n = v, true, n + 1
    end
    for i = 1, n do if result[i] == nil then return nil end end
    return result
end
function M.CleanCareer(source)
    if source == nil then return { aptitude_offset = 0 } end
    if type(source) ~= "table" or source.version ~= nil then return nil end
    local allowed = { partner = true, buddy = true, mentor = true, apprentice = true, shell_id = true,
        created_day = true, rescues = true, meal_day = true, demonstrations = true, shared_mentor = true,
        cautious = true, mode = true, synergy_cooldown = true, skill_cooldowns = true, origin = true,
        favorite = true, visual_stage = true, xp_budget = true, journal = true, preset = true, reserve_skills = true,
        aptitude_offset = true, ascended_from = true, garden = true, work_preferences = true,
        hunts = true, tusk = true }
    for key in pairs(source) do if not allowed[key] then return nil end end
    local result = {}
    if source.hunts ~= nil then
        if not integer(source.hunts,0,require("palcraft/pack_training").HUNTS) then return nil end
        result.hunts = source.hunts
    end
    if source.tusk ~= nil then
        if source.tusk ~= true then return nil end
        result.tusk = true
    end
    for _, key in ipairs({ "partner", "buddy", "mentor", "apprentice", "shell_id" }) do
        if source[key] ~= nil then if not M.ValidID(source[key]) then return nil end result[key] = source[key] end
    end
    for _, key in ipairs({ "created_day", "rescues", "meal_day" }) do
        if source[key] ~= nil then if not integer(source[key], 0, 10000000) then return nil end result[key] = source[key] end
    end
    if source.demonstrations ~= nil then
        if not integer(source.demonstrations, 0, 3) then return nil end
        result.demonstrations = source.demonstrations
    end
    if source.shared_mentor ~= nil then
        if type(source.shared_mentor) ~= "boolean" then return nil end
        result.shared_mentor = source.shared_mentor
    end
    if source.cautious ~= nil then
        if type(source.cautious) ~= "boolean" then return nil end
        result.cautious = source.cautious
    end
    if source.mode ~= nil then
        if source.mode ~= "work" and source.mode ~= "combat" then return nil end
        result.mode = source.mode
    end
    if source.preset ~= nil then
        if source.preset ~= "camp" and source.preset ~= "adventure" then return nil end
        result.preset = source.preset
    end
    if source.reserve_skills ~= nil then
        result.reserve_skills = skills.CleanList(source.reserve_skills, 3)
        if not result.preset or not result.reserve_skills then return nil end
    end
    if source.aptitude_offset ~= nil and not integer(source.aptitude_offset, -20, 20) then return nil end
    result.aptitude_offset = source.aptitude_offset or 0
    if source.ascended_from ~= nil then
        if not M.ValidID(source.ascended_from) then return nil end
        result.ascended_from = source.ascended_from
    end
    if source.garden ~= nil then
        result.garden = require("palcraft/flowers").Clean(source.garden)
        if not result.garden then return nil end
    end
    if source.work_preferences ~= nil then
        result.work_preferences = require("palcraft/work_preferences").Clean(source.work_preferences)
        if not result.work_preferences then return nil end
    end
    if source.synergy_cooldown ~= nil then
        if not finite(source.synergy_cooldown, 0, 8) then return nil end
        result.synergy_cooldown = source.synergy_cooldown
    end
    if source.skill_cooldowns ~= nil then
        if type(source.skill_cooldowns) ~= "table" then return nil end
        result.skill_cooldowns = {}
        for id, seconds in pairs(source.skill_cooldowns) do
            if not skills.Skills[id] or not finite(seconds, 0, skills.Skills[id].cooldown) then return nil end
            result.skill_cooldowns[id] = seconds
        end
    end
    if source.origin ~= nil then
        if source.origin ~= "born" and source.origin ~= "captured" and source.origin ~= "adopted" then return nil end
        result.origin = source.origin
    end
    if source.favorite ~= nil then
        if not text(source.favorite, 64) or not source.favorite:match("^[%w_]+$") then return nil end
        result.favorite = source.favorite
    end
    if source.visual_stage ~= nil then
        if source.visual_stage ~= "cub" and source.visual_stage ~= "stage1" then return nil end
        result.visual_stage = source.visual_stage
    end
    if source.xp_budget ~= nil then
        local b = source.xp_budget
        if type(b) ~= "table" or not integer(b.day, 0, 10000000) then return nil end
        result.xp_budget = { day = b.day }
        for key, cap in pairs(growth.XpBudgets) do
            if not finite(b[key], 0, cap) then return nil end
            result.xp_budget[key] = b[key]
        end
    end
    if source.journal ~= nil then
        if type(source.journal) ~= "table" or #source.journal > 8 then return nil end
        result.journal = {}
        for _, entry in ipairs(source.journal) do
            if type(entry) ~= "table" or not integer(entry.day, 0, 10000000) or not text(entry.event, 64) then return nil end
            result.journal[#result.journal + 1] = { day = entry.day, event = entry.event }
        end
    end
    return result
end
local fields = {}
for key in ("version id species owner nickname health hunger mood shiny everstone tail level xp xp_today xp_day nature bond rift_affinity stage form abilities skills learned_skills career medals gear release_at"):gmatch("%S+") do fields[key] = true end
function M.Validate(data)
    if type(data) ~= "table" then return nil end
    for key in pairs(data) do if not fields[key] then return nil end end
    if type(data) ~= "table" or data.version ~= 4 or not species.Get(data.species) or not M.ValidID(data.id)
        or not text(data.owner, 128) or not text(data.nickname, 64, true)
        or not finite(data.health, 0, 1) or data.health == 0 or not finite(data.hunger, 0, 100) or not finite(data.mood, 0, 100)
        or type(data.shiny) ~= "boolean" or type(data.everstone) ~= "boolean" or type(data.tail) ~= "boolean"
        or not integer(data.level, 1, 20) or not finite(data.xp, 0, 1600) or growth.LevelForXp(data.xp) ~= data.level
        or not finite(data.xp_today, 0, 120) or data.xp_today > data.xp or not integer(data.xp_day, 0, 10000000)
        or not traits.CleanNature(data.nature) or not finite(data.bond, 0, 100) then return nil end
    if data.rift_affinity ~= nil and data.rift_affinity ~= "shadow" and data.rift_affinity ~= "lunar" then return nil end
    local form = species.Form(data.species, data.form)
    if data.stage == "cub" or data.stage == "stage1" then
        if data.level >= 5 or data.form ~= "base" or data.rift_affinity then return nil end
    elseif data.stage == "morphed" then
        if data.level < 5 or data.form ~= "base" or data.rift_affinity then return nil end
    elseif data.stage == "evolved" then
        if data.level < 12 or not form or form.faction ~= data.rift_affinity then return nil end
    elseif data.stage == "ascended" then
        if data.level < 12 or not data.rift_affinity then return nil end
        if form then if form.faction ~= data.rift_affinity then return nil end
        elseif data.form ~= data.rift_affinity .. "_" .. data.species then return nil end
    else return nil end
    local abilities = traits.CleanAbilities(data.abilities)
    local equipped, learned = skills.CleanList(data.skills, 3), skills.CleanList(data.learned_skills, #skills.Ordered)
    local career, medals = M.CleanCareer(data.career), strings(data.medals, 128)
    if not abilities or not equipped or not learned or #learned == 0 or not career or not medals then return nil end
    if career.work_preferences and not require("palcraft/work_preferences").Clean(career.work_preferences, species.Get(data.species)) then return nil end
    if career.ascended_from and (data.stage ~= "ascended" or not species.Form(data.species, career.ascended_from)) then return nil end
    if career.hunts and data.species ~= "hound" then return nil end
    if career.tusk then
        local training = require("palcraft/pack_training")
        if not training.IsLeader(data.species,data,career) or data.level < training.LEVEL
            or (career.hunts or 0) < training.HUNTS then return nil end
    end
    if not require("palcraft/flowers").Normalize(data, career) then return nil end
    local slots = skills.SlotCount(data)
    if #equipped > slots or #(career.reserve_skills or {}) > slots then return nil end
    local known = {}
    local def = species.Get(data.species)
    for _, id in ipairs(learned) do
        if not skills.CanRemember(data, id) then return nil end
        known[id] = true
    end
    for _, id in ipairs(equipped) do if not known[id] then return nil end end
    for _, id in ipairs(career.reserve_skills or {}) do if not known[id] then return nil end end
    if not def.can_fight then career.mode = "work" end
    if data.gear ~= nil and not gear.Gear[data.gear] then return nil end
    if data.release_at ~= nil and not finite(data.release_at, 0, 1000000000000) then return nil end
    if career.xp_budget and (career.xp_budget.day ~= data.xp_day
        or math.abs(career.xp_budget.time + career.xp_budget.contribution + career.xp_budget.milestone - data.xp_today) > 0.000001) then return nil end
    local clean = { version = 4, id = data.id, species = data.species, owner = data.owner, nickname = data.nickname,
        health = data.health, hunger = data.hunger, mood = data.mood, shiny = data.shiny,
        stage = data.stage, form = data.form, everstone = data.everstone, rift_affinity = data.rift_affinity,
        level = data.level, xp = data.xp, xp_today = data.xp_today, xp_day = data.xp_day,
        nature = data.nature, abilities = abilities, skills = equipped, learned_skills = learned,
        gear = data.gear, bond = data.bond, medals = medals, tail = data.tail, career = career, release_at = data.release_at }
    skills.NormalizePresets(clean)
    -- A legacy butterfly could have only the old attack/worker defaults.
    -- Restore its starter, never a book, combat move or higher-stage reward.
    if not def.can_fight and #clean.skills == 0 then
        learned[#learned + 1] = skills.DefaultSkillFor(data.species, "stage1")
        skills.NormalizePresets(clean)
    end
    return clean
end
function M.New(species_id, userid, context)
    if TheWorld and TheWorld.ismastersim == false then return nil end
    local def, ctx = species.Get(species_id), context or {}
    if not def then return nil end
    local rolled = ctx.roll or traits.RollWild(species_id, ctx)
    if not rolled then return nil end
    local day = TheWorld and TheWorld.state.cycles or 0
    local stage = ctx.origin == "born" and "cub" or "stage1"
    local skill, id = skills.DefaultSkillFor(species_id, stage), ctx.id or M.NewID()
    if not M.ValidID(id) then return nil end
    return M.Validate({ version = 4, id = id, species = species_id, owner = userid,
        nickname = ctx.nickname or def.name, health = ctx.health or 1, hunger = 100, mood = 100,
        shiny = rolled.shiny, stage = stage, form = "base", everstone = false, level = 1, xp = 0, xp_today = 0, xp_day = day,
        nature = rolled.nature, abilities = rolled.abilities, skills = { skill }, learned_skills = { skill },
        bond = 25, medals = {}, tail = ctx.tail ~= false,
        career = { origin = ctx.origin or "captured", created_day = day, favorite = def.ecology.foods[1], demonstrations = 0,
            aptitude_offset = require("palcraft/aptitude").RollOffset(id) } })
end
function M.Snapshot(target, userid)
    local kind = species.FromWild(target.prefab, target)
    if not kind or not target.components.health then return nil end
    target._pal_wild_roll = target._pal_wild_roll or traits.RollWild(kind.id, require("palcraft/ecology").Context(target))
    return M.New(kind.id, userid, { health = target.components.health:GetPercent(), tail = target.hasTail ~= false, roll = target._pal_wild_roll })
end
function M.FromInst(inst, health_override, fallback_owner)
    local c = inst.components or {}
    local s = c.pal_genetics
    if not s then return nil end
    local g = s.growth
    local career = M.CleanCareer(s.career)
    if not career then return nil end
    local equipped = skills.SavePreset(inst, career)
    career.skill_cooldowns = {}
    for id, deadline in pairs(s.skill_cooldowns or {}) do
        local seconds = deadline - (GetTime and GetTime() or 0)
        if seconds > 0 and skills.Skills[id] then career.skill_cooldowns[id] = math.min(skills.Skills[id].cooldown, seconds) end
    end
    career.synergy_cooldown = math.max(0, math.min(8, (inst._pal_synergy_after or 0) - (GetTime and GetTime() or 0)))
    return M.Validate({ version = 4, id = s.id, species = inst.pal_species.id, owner = c.pal_companion and c.pal_companion.owner or s.owner or fallback_owner,
        nickname = s.nickname, health = health_override or (c.health and c.health:GetPercent() or 1),
        hunger = c.pal_sanity and c.pal_sanity.hunger or 100, mood = c.pal_sanity and c.pal_sanity.mood or 100,
        shiny = s.shiny, stage = g.stage, form = g.form, everstone = g.everstone, rift_affinity = g.rift_affinity,
        level = g.level, xp = g.xp, xp_today = g.xp_today, xp_day = g.xp_day, nature = s.nature,
        abilities = s.abilities, skills = equipped, learned_skills = s.learned_skills, gear = s.gear,
        bond = c.pal_bond and c.pal_bond.value or s.bond, medals = s.medals, tail = c.pal_companion and c.pal_companion.tail ~= false,
        career = career, release_at = s.release_at })
end
function M.ApplyTo(inst, data)
    local clean = M.Validate(data)
    if not clean or not inst.pal_species or inst.pal_species.id ~= clean.species then return false, "RECORD" end
    local c, registry = inst.components, require("palcraft/registry")
    if not c.pal_genetics then return false, "GENETICS" end
    c.pal_genetics:ApplyRecord(clean)
    if c.pal_sanity then c.pal_sanity:Apply(clean) end
    if c.pal_bond then c.pal_bond:Set(clean.bond) end
    if c.pal_companion then
        c.pal_companion.owner, c.pal_companion.tail = clean.owner, clean.tail
        registry.IndexOwner(inst, clean.owner)
        if inst._pal_owner then inst._pal_owner:set(clean.owner) end
    end
    if c.pal_career and c.pal_career.profile then
        local p = c.pal_career.profile
        p.id, p.nickname, p.favorite, p.nature = clean.id, clean.nickname, clean.career.favorite or p.favorite, clean.nature
        p.buddy = clean.career.partner
        registry.IndexCareer(inst, clean.id)
        if inst._pal_identity then inst._pal_identity:set(clean.id) end
        if inst._pal_nickname then inst._pal_nickname:set(clean.nickname) end
    end
    require("palcraft/appearance").Tail(inst, clean.tail)
    if c.health then c.health:SetPercent(clean.health) end
    if c.pal_companion then c.pal_companion:RefreshOwner() end
    return true
end
function M.Chance(health, status, base, cap)
    health = math.max(0, math.min(1, health))
    return math.max(0, math.min(cap, base * (1 + (1 - health) * 2.5) * status))
end
return M
