local catalog = require("palcraft/motion_catalog")
local M = {}
-- SGBeefalo: 5 frames of atk_pre, then atk; contact is F15 overall.
-- Counts are read from the shipped beefalo_basic/actions ANIM records.
local beefalo = {
    idle = { frames = 72 },
    walk = { frames = 56, speed = 2, enter = "walk_pre", leave = "walk_pst" },
    run = { frames = 12, speed = 6, enter = "run_pre", leave = "run_pst" },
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
    walk = { frames = 8, speed = 4, enter = "run_pre", leave = "run_pst" },
    run = { frames = 8, speed = 10, enter = "run_pre", leave = "run_pst" },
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

function M.IsHound(inst) return require("palcraft/appearance").IsHound(inst) end

function M.Name(inst, name)
    if M.IsBeefalo(inst) then return beefalo_clips[name] or name end
    if M.IsHound(inst) then return hound_clips[name] or name end
    return name
end

function M.Action(inst, name)
    if M.IsBeefalo(inst) then return beefalo_actions[name] or name end
    if M.IsHound(inst) then return hound_actions[name] or name end
    return name
end

function M.Prepare(inst, name)
    if M.IsBeefalo(inst) then
        local appearance = require("palcraft/appearance")
        appearance.BeefaloBank(inst, name == "sig_charge" and appearance.BeefaloSignature(inst) or nil)
    elseif M.IsHound(inst) then require("palcraft/appearance").HoundBank(inst) end
    return M.Name(inst, name)
end

function M.Clip(inst, name)
    name = M.Action(inst, name)
    if M.IsBeefalo(inst) and beefalo[name] then return beefalo[name] end
    if M.IsHound(inst) then return hound[name] end
    local motion = profile(inst)
    return motion and motion[name]
end

function M.Resolve(inst, state)
    -- Old callers asked for idle/attack while in the shared work state.
    local current = inst.sg and inst.sg.currentstate
    if current and current.name == "work" and (state == "idle" or state == "attack") then state = "work" end
    if state == "work" or state == "working" then
        local worker = inst.components and inst.components.pal_worker
        local job = worker and (worker.job or worker.quick)
        local kind = job and job.kind
        local motion = profile(inst)
        if motion and kind then
            if motion[kind] then return M.Prepare(inst, kind) end
            if motion[workAliases[kind]] then return M.Prepare(inst, workAliases[kind]) end
        end
        return M.Prepare(inst, "work")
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
