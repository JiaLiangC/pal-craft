local catalog = require("palcraft/motion_catalog")
local appearance = require("palcraft/appearance")
local native = require("palcraft/native_rig")
local M = {}
-- SGBeefalo: 5 frames of atk_pre, then atk; contact is F15 overall.
-- Counts are read from the shipped beefalo_basic/actions ANIM records.
local beefalo = {
    idle = { frames = 72 },
    walk = { frames = 56, speed = 2, enter = "walk_pre", leave = "walk_pst", feet = { 15, 40 } },
    run = { frames = 12, speed = 6, enter = "run_pre", leave = "run_pst", feet = { 5 } },
    work = { frames = 28, impact = 15 }, haul = { frames = 56, impact = 15 },
    attack = { frames = 26, impact = 15, pre = "atk_pre", preframes = 5 },
    cast = { frames = 51, impact = 15 }, guard = { frames = 44, impact = 12 },
}
local beefalo_clips = {
    idle = "idle_loop", walk = "walk_loop", run = "run_loop", attack = "atk",
    work = "graze_loop", haul = "walk_loop", cast = "bellow", guard = "alert_idle",
}
local beefalo_actions = { idle_loop = "idle", walk_loop = "haul", run_loop = "run",
    graze_loop = "work", atk = "attack", bellow = "cast", alert_idle = "guard" }
-- Exact hound_basic ANIM counts. Official SGhound contacts at F16 (14+2).
local hound = {
    idle = { frames = 10 },
    walk = { frames = 8, speed = 4, enter = "run_pre", leave = "run_pst", feet = { 0, 4 } },
    run = { frames = 8, speed = 10, enter = "run_pre", leave = "run_pst", feet = { 0, 4 } },
    attack = { frames = 23, impact = 16, pre = "atk_pre", preframes = 14 },
    work = { frames = 39, impact = 30, pre = "eat_pre", preframes = 23 },
    cast = { frames = 23, impact = 12 }, guard = { frames = 39, impact = 12 },
    jump = { frames = 20, impact = 9, pre = "jump", preframes = 9 },
}
hound.pick, hound.haul, hound.tend = hound.work, hound.work, hound.work
local hound_clips = { idle = "idle", walk = "run_loop", run = "run_loop", attack = "atk",
    work = "eat_loop", pick = "eat_loop", haul = "eat_loop", tend = "eat_loop",
    cast = "howl", guard = "taunt", jump = "jump_pst" }
local hound_actions = { atk = "attack", howl = "cast", taunt = "guard", eat_loop = "work", jump_pst = "jump" }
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

local function profile(inst)
    local def = inst.pal_species
    return def and catalog[def.id]
end

function M.IsBeefalo(inst)
    return inst.pal_species and inst.pal_species.id == "beefalo"
end

function M.IsHound(inst) return appearance.IsHound(inst) end

-- Resolve against the painted fallback, not the currently playing native skin.
-- This whitelist is shared by the state graph and single-skill UI previews.
function M.Signature(def, state)
    local motion = def and catalog[def.id]
    local spec = motion and motion.signature
    if not spec or appearance.IsHound(def.id) then return end
    local bank
    if def.id == "beefalo" then
        if spec.clip ~= "sig_charge" then return end
        bank = appearance.BeefaloSignatureBuild(state)
    elseif state and state.painted then
        bank = state.painted
    else
        bank = select(4, appearance.Resolve(def,state))
    end
    if bank and (spec.banks and spec.banks[bank] or not spec.banks and spec.bank == bank) then
        return spec
    end
end

local houndMoves = { pack_pounce="jump", shadow_fang="jump", void_raid="jump",
    flame_combo="attack", frost_bite="attack", ice_shatter="attack" }
function M.CastAction(def, state, skill, requested)
    if not def or def.can_fight == false then return end
    if requested and requested ~= "cast" and requested:sub(1,4) ~= "sig_" then return requested end
    if appearance.IsHound(def.id) then return houndMoves[skill] or "cast" end
    local signature = M.Signature(def, state)
    if signature and signature.skills[skill] and
        (not requested or requested == "cast" or requested == signature.clip) then
        return signature.clip
    end
    return "cast"
end

local function actionFor(inst, name)
    local def = inst.pal_species
    if not def or not name then return name end
    name = clips[name] or name
    if name == "eat" then
        if M.IsBeefalo(inst) or M.IsHound(inst) then return "work" end
        if not native.Clip(def.id,"eat") then return "pal_joy" end
    end
    if (name == "pal_joy" or name == "evolve") and not native.Data[def.id] then return "idle" end
    if def.id == "butterfly" and (name=="attack" or name=="cast" or name=="guard") then return "idle" end
    if name:sub(1,4) == "sig_" then
        local signature = M.Signature(def,inst._pc_appearance)
        if not signature or signature.clip ~= name then return def.can_fight == false and "idle" or "cast" end
    end
    return name
end

function M.Name(inst, name)
    name = actionFor(inst,name)
    if name == "pal_joy" or name == "evolve" then return "idle" end
    if M.IsBeefalo(inst) then return beefalo_clips[name] or name end
    if M.IsHound(inst) then return hound_clips[name] or name end
    local visual = native.Clip(inst.pal_species and inst.pal_species.id, name)
    return visual and visual.name or name
end

local function paintedAction(inst, name)
    name = actionFor(inst,name)
    if M.IsBeefalo(inst) then return name=="sig_charge" end
    if M.IsHound(inst) then return false end
    return not native.Clip(inst.pal_species.id,name)
end

-- Queuing a bridge is safe only inside one ANIM bank. In particular an
-- authored work action must not be followed by a native idle_loop by name.
function M.SameBank(inst, left, right)
    return paintedAction(inst,left) == paintedAction(inst,right)
end

function M.Facings(inst, action)
    local rig = native.Data[inst.pal_species.id]
    if action and paintedAction(inst,action) or not action and
        (inst._pc_painted or inst._pc_beefalo_signature) then return 2 end
    if M.IsBeefalo(inst) then return 6 end
    if M.IsHound(inst) then return 4 end
    return rig and rig.facings or 2
end

-- Work probes happen before entering the swing. They must not replace a
-- locomotion bank, and shared names (crow 'peck', mole 'action') are ambiguous.
function M.WorkAction(inst)
    local worker = inst.components and inst.components.pal_worker
    local job = worker and (worker.job or worker.quick)
    local kind = job and job.kind
    local motion = profile(inst)
    if kind and motion then
        local id = inst.pal_species.id
        if motion[kind] or native.Clip(id,kind) then return kind end
        local alias = workAliases[kind]
        if alias and (motion[alias] or native.Clip(id,alias)) then return alias end
    end
    return "work"
end

function M.Action(inst, name)
    name = actionFor(inst,name)
    if M.IsBeefalo(inst) then return beefalo_actions[name] or name end
    if M.IsHound(inst) then return hound_actions[name] or name end
    local rig = native.Data[inst.pal_species and inst.pal_species.id]
    if rig and name and not rig.clips[name] and not (profile(inst) or {})[name] then
        local worker = inst.components and inst.components.pal_worker
        if worker and (worker.job or worker.quick) then
            local job = M.WorkAction(inst)
            if rig.clips[job] and rig.clips[job].name == name then return job end
        end
        local active = inst._pc_rig_action
        if active and rig.clips[active] and rig.clips[active].name == name then return active end
        for _, key in ipairs({"idle","walk","run","attack","hit","death","eat"}) do
            if rig.clips[key] and rig.clips[key].name == name then return key end
        end
    end
    return name
end

function M.Prepare(inst, name, opening)
    name = actionFor(inst,name)
    local physical = M.Name(inst,name)
    if M.IsBeefalo(inst) then
        appearance.BeefaloBank(inst, name == "sig_charge" and appearance.BeefaloSignature(inst) or nil)
    elseif M.IsHound(inst) then
        appearance.HoundBank(inst)
    elseif inst.pal_species and native.Data[inst.pal_species.id] then
        local visual = native.Clip(inst.pal_species.id, name)
        inst._pc_rig_action = name
        inst._pc_ritual_pose = nil
        native.Switch(inst, visual == nil, opening or physical)
    end
    return physical
end

function M.Restore(inst)
    if M.IsBeefalo(inst) then appearance.BeefaloBank(inst)
    elseif inst._pc_painted then native.Restore(inst) end
end

function M.Clip(inst, name)
    name = M.Action(inst, name)
    if M.IsBeefalo(inst) and beefalo[name] then return beefalo[name] end
    if M.IsHound(inst) then return hound[name] end
    local motion = profile(inst)
    return native.Clip(inst.pal_species and inst.pal_species.id, name) or motion and motion[name]
end

-- Native footage has its own frame count, but work and damage are still
-- scheduled on the original logical clock. Existing cattle and dog clocks
-- already matched their native banks and need no remapping.
function M.Timing(inst, name)
    local def = inst.pal_species
    local visual = def and native.Clip(def.id,name)
    if visual and visual.impact then
        local motion = profile(inst)
        local authored = motion and (motion[name] or motion.work)
        if authored and authored.impact then return authored end
    end
    return M.Clip(inst,name)
end

function M.Resolve(inst, state)
    local current = inst.sg and inst.sg.currentstate
    if current and current.name == "work" and (state == "idle" or state == "attack") then state = "work" end
    if state == "work" or state == "working" then
        local action = M.WorkAction(inst)
        if not current or current.name ~= "work" then return M.Name(inst,action) end
        return M.Prepare(inst,action)
    end
    return M.Prepare(inst, clips[state] or (M.Clip(inst, state) and state or "idle"))
end

function M.Stride(inst, state)
    local move = inst.components.locomotor
    local clip = M.Clip(inst, state)
    local getSpeed = state == "walk" and move.GetWalkSpeed or move.GetRunSpeed
    if not getSpeed or not clip or not clip.speed then return 1 end
    return math.max(.75, math.min(1.5, getSpeed(move) / clip.speed))
end
return M
