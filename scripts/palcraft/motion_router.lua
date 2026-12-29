-- One decision per logical action. Return data only: never play, spend or hit here.
local appearance = require("palcraft/appearance")
local bank = require("palcraft/motion_bank")
local M = {}

-- A ceremony composes existing bodies on either side of the reveal. Its
-- L3 designation is not a request to replace the companion's idle bank.
local ceremonies = {
    evolve = { level="L3", action="evolve", source="performance", fx="ritual", target="self" },
    rift = { level="L3", action="rift", source="performance", fx="ritual", target="self" },
}
function M.Ceremony(kind)
    return ceremonies[kind]
end

local clips = {
    idle = "idle", walk = "walk", run = "run", work = "work", attack = "attack",
    sleep = "sleep_pre", sleeping = "sleep_loop", wake = "sleep_pst", hit = "hit",
    sleep_pre = "sleep_pre", sleep_loop = "sleep_loop", sleep_pst = "sleep_pst",
    death = "death", frozen = "frozen", working = "work", open = "idle",
}
local workAliases = {
    deliver = "haul", tribute = "haul", gather = "pick", harvest = "pick",
    plant = "dig", garden = "dig", water = "tend",
}

local function family(id)
    return id == "beefalo" and "beefalo" or appearance.IsHound(id) and "hound" or nil
end

function M.Identity(def, state)
    if state and state.build and state.painted then return state.build, state.painted end
    local build, _, _, painted = appearance.Resolve(def, state)
    return build, painted
end

function M.Signature(def, state)
    if not def or appearance.IsHound(def.id) then return end
    if def.id == "pigman" then return end
    if def.id == "beefalo" then
        if appearance.BeefaloStyle(state) == "pc_iron" then return end
        return bank.Authored.beefalo.signature
    end
    local _, painted = M.Identity(def, state)
    return bank.Signature(def.id, painted)
end

-- The native bite and its contact stay identical with or without elemental FX.
local hound_moves = {
    pack_pounce = "jump", void_raid = "jump",
    shadow_fang = "attack", flame_combo = "attack", ice_shatter = "attack",
    instinct_strike = "attack",
}

function M.SkillAction(def, skill)
    if appearance.IsHound(def.id) then return hound_moves[skill] end
    if def.id == "bee" and skill then
        local entry = require("palcraft/pal_skills").Skills[skill]
        if entry and entry.friendly and entry.heal then return "support" end
    end
end

function M.CastAction(def, state, skill, requested)
    if not def or def.can_fight == false then return end
    if def.id == "pigman" then
        local work = M.TradeAction(def, skill)
        if work then return work end
    end
    local selected = M.SkillAction(def, skill)
    if selected then return selected end
    if requested and requested ~= "cast" and requested:sub(1,4) ~= "sig_" then return requested end
    if appearance.IsHound(def.id) then return "cast" end
    local signature = M.Signature(def, state)
    if signature and signature.skills[skill] and
        (not requested or requested == "cast" or requested == signature.clip) then
        return signature.clip
    end
    return "cast"
end

local function available(def, action)
    local authored = bank.Authored[def.id]
    return authored and authored[action] or bank.RigClip(def.id, action) or bank.Stock(family(def.id), action)
end

function M.Work(def, kind)
    local alias = workAliases[kind]
    -- The pig's loaded run is locomotion only. Pickup and handoff need
    -- the visible form's native contact marker, not a synthetic stride hit.
    if def.id == "pigman" and (kind == "plant" or kind == "dig" or kind == "tend"
        or kind == "haul" or alias == "haul") then return "pick" end
    if alias and available(def, alias) then return alias end
    return kind and available(def, kind) and kind or "work"
end

-- Production modifiers share the underlying job's existing posture.
local trades = {
    work_chant="chop", timber_combo="chop", replant="plant", rock_smash="mine",
    ore_scent="mine", bulk_haul="haul", rush_delivery="run", tidy_pickup="gather",
    honey_tend="tend", sample_sort="gather", flower_sow="garden", flower_design="garden",
    flower_maintain="tend", farm_care="tend",
}
function M.TradeAction(def, skill)
    local kind = trades[skill]
    if kind then
        local action = M.Work(def, kind)
        if action ~= "work" then return action end
    end
end

local examples = {
    beefalo = { "walk", "run", "attack", "work", "cast" },
    hound = { "run", "attack", "work", "jump", "cast", "guard" },
    pigman = { "walk", "run", "attack", "chop", "pick", "haul" },
    bee = { "walk", "run", "tend", "attack" },
    common = { "attack", "work", "chop", "mine", "fish", "pick", "tend", "dig", "haul", "walk", "run", "cast" },
}
function M.PreviewActions(def)
    return examples[family(def.id) or def.id] or examples.common
end

function M.Action(def, state, name, kind, active)
    if not def or not name then return name or "idle" end
    local id = def.id
    local build = id == "pigman" and M.Identity(def,state)
    local group = family(id)
    name = clips[name] or name
    if id == "pigman" and (trades[name] or name == "plant" or name == "dig" or name == "tend") then
        name = M.Work(def, trades[name] or name)
    end
    if name == "eat" and not group and not bank.RigClip(id, name) then return "idle" end
    if name == "pal_joy" then return "idle" end
    if id == "butterfly" and (name=="attack" or name=="cast" or name=="guard") then return "idle" end
    if name:sub(1,4) == "sig_" then
        local signature = M.Signature(def,state)
        if not signature or signature.clip ~= name then return def.can_fight == false and "idle" or "cast" end
    end
    if name == "work" and kind == "chop" then return M.Work(def,kind) end
    if group then return bank.Logical(group,name) end
    local rig = bank.Rigs[id]
    if not rig or bank.RigClip(id,name,build) or (bank.Authored[id] or {})[name] then return name end
    -- Read-only probes may report a physical clip. Prefer the active intent
    -- when multiple jobs or both stride speeds share the same resource.
    if name:sub(1,3) == "pc_" and rig.inserts then
        local build = M.Identity(def,state)
        for action, insert in pairs(rig.inserts[build] or {}) do
            if insert.name == name then return action end
        end
    end
    if kind then
        local job = M.Work(def, kind)
        local clip = bank.RigClip(id,job,build)
        if clip and clip.name == name then return job end
    end
    local activeClip = active and bank.RigClip(id,active,build)
    if activeClip and activeClip.name == name then return active end
    for _, key in ipairs({"idle","walk","run","attack","hit","death","eat"}) do
        local clip = bank.RigClip(id,key,build)
        if clip and clip.name == name then return key end
    end
    return name
end

-- Classify the motion, not its equipment, effects or skill category.
-- A stock pre/loop/post sequence is one motion. Reusing a pose to stage
-- another intent (such as bellow for a cast) is a combination.
local combinations = { cast=true, guard=true, support=true }
local function level(action, move, insert, signature)
    if signature then return "L3" end
    if insert then return "L2" end
    if combinations[action] or move and (action == "attack" or action == "jump") then
        return "L1"
    end
    return "L0"
end

function M.Resolve(def, state, action, skill)
    local ceremony = ceremonies[action]
    if ceremony then
        local route = M.Resolve(def, state, "idle")
        for key, value in pairs(ceremony) do route[key] = value end
        return route
    end
    local id, group = def.id, family(def.id)
    local rig, motion = bank.Rigs[id], bank.Authored[id] or {}
    local build, painted = M.Identity(def, state)
    -- Reuse the shoulder dip and thrust without switching to a painted ox.
    -- The existing 40 Hz logical clock still owns the dash, contact and FX.
    local ox_charge = group == "beefalo" and action == "sig_charge"
    local signature = not ox_charge and action:sub(1, 4) == "sig_"
    local support = action == "support"
    local move = skill and require("palcraft/pal_skills").Skills[skill]
    local heal = support or move and move.friendly and move.heal
    local stock, stockName = bank.Stock(group, ox_charge and "attack" or action)
    local insert = bank.Insert(id, build, action)
    local visual = stock or insert or bank.RigClip(id,support and "idle" or action,build)
    local standard = not signature and (group ~= nil or visual ~= nil)
    local clip = visual or motion[action]
    local clock = ox_charge and motion.sig_charge or support and motion.guard or clip
    if rig and visual and id ~= "pigman" and not insert and not support and visual.impact then
        local authored = motion[action] or motion.work
        if authored and authored.impact then clock = authored end
    end
    local source = insert and "insert" or standard and "native" or signature and "performance" or "painted"
    local route = {
        action = action, skill = skill, clip = clip, clock = clock,
        name = stockName or visual and visual.name or action,
        bank = standard and (rig and rig.bank or group) or painted,
        build = standard and build or painted, painted = not standard,
        facings = insert and insert.facings or not standard and 2 or bank.Facings(id, group),
        insert = insert, pre = clip and clip.pre, post = clip and clip.post,
        wait = clip and clip.prepare,
        contact = clock and clock.impact, visual_contact = clip and clip.impact,
        level = (ox_charge or id == "pigman" and (action == "chop" or action == "work")) and "L1" or level(action, move, insert, signature), source = source,
        fallback = source == "painted" and "painted" or nil,
        fx = move and move.category ~= "life" and "skill" or nil,
    }
    if insert then
        route.target, route.fx = "work", "material"
        route.prepare, route.recover = rig.clips.idle.name, rig.clips.idle.name
        route.stance_ticks = 3
    elseif id == "pigman" and action == "chop" then
        route.target, route.fx = "work", "material"
    elseif heal then
        route.target, route.fx, route.loop = "ally", "recipient", support
    elseif id == "bee" and (action == "work" or action == "tend") then
        route.target, route.fx = "work", "material"
    elseif action == "eat" then
        route.loop = group == "beefalo"
    end
    return route
end

return M
