local catalog = require("palcraft/motion_catalog")
local M = {}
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

function M.Clip(inst, name)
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
            if motion[kind] then return kind end
            if motion[workAliases[kind]] then return workAliases[kind] end
        end
        return "work"
    end
    return clips[state] or (M.Clip(inst, state) and state or "idle")
end

function M.Stride(inst, state)
    local move = inst.components.locomotor
    local clip = M.Clip(inst, state)
    local getSpeed = state == "walk" and move.GetWalkSpeed or move.GetRunSpeed
    if not getSpeed or not clip or not clip.speed then return 1 end
    return math.max(.75, math.min(1.5, getSpeed(move) / clip.speed))
end
return M
