-- Only the world presentation waits for the crest. Growth, costs and records
-- are authoritative before Play; none of these tasks perform gameplay work.
local router = require("palcraft/motion_router")
local M = {
    evolve = { reveal = 1.2, duration = 3.2 },
    rift = { reveal = .9, duration = 2.4 },
}
local interrupts = { "attacked", "death", "freeze", "gotosleep", "entitysleep", "enterlimbo" }
local colours = { evolve = { .32, .22, .08 }, rift_lunar = { .14, .26, .32 }, rift_shadow = { .2, .07, .27 } }

local function notify(inst, scene, event, interrupted)
    if inst.PushEvent then
        inst:PushEvent(event, { form = scene.form, stage = scene.stage, duration = scene.timing.duration,
            level = scene.route.level, action = scene.route.action,
            reveal = scene.timing.reveal, learned = scene.learned, interrupted = interrupted == true })
    end
end

local function reveal(inst, scene, interrupted)
    if scene.revealed then return end
    scene.revealed = true
    local genetics = inst.components.pal_genetics
    if genetics then genetics:RefreshAppearance() end
    if not interrupted and scene.onreveal then
        local ok, err = pcall(scene.onreveal)
        if not ok then print("[Pal-Craft] reveal FX: "..tostring(err)) end
    end
    notify(inst, scene, "pal_evolution_revealed", interrupted)
end

local function finish(inst, scene, interrupted, removed)
    if inst._pc_evolution ~= scene then return end
    inst._pc_evolution, inst._pal_evolving = nil, nil
    if not scene.timing then
        -- A synchronous preset change can cancel between Prepare and Play.
        -- That scene has no FX, listeners or start event to pair with an end.
        local genetics = inst.components.pal_genetics
        if genetics then genetics:RefreshAppearance() end
        return
    end
    for _, task in pairs(scene.tasks) do task:Cancel() end
    if scene.cancel then
        for _, event in ipairs(interrupts) do inst:RemoveEventCallback(event, scene.cancel) end
        inst:RemoveEventCallback("onremove", scene.remove)
    end
    if interrupted then
        for _, fx in ipairs(scene.parts) do
            if fx:IsValid() then fx:Remove() end
        end
    end
    if removed then return end
    local adder = inst.components.colouradder
    if adder then adder:PopColour("pc_evolution") end
    reveal(inst, scene, interrupted)
    notify(inst, scene, "pal_evolution_finished", interrupted)
end

function M.Cancel(inst)
    if inst._pc_evolution then finish(inst, inst._pc_evolution, true) end
end

function M.Prepare(inst)
    M.Cancel(inst)
    local genetics = inst.components and inst.components.pal_genetics
    if not genetics or not genetics.RefreshAppearance or not inst.Transform or not inst.AnimState
        or not inst.DoTaskInTime or not inst.ListenForEvent or not TheWorld or not TheWorld.ismastersim
        or inst.IsAsleep and inst:IsAsleep() or inst.IsInLimbo and inst:IsInLimbo()
        or inst.HasTag and (inst:HasTag("frozen") or inst:HasTag("sleeping"))
        or inst.components.pal_sanity and inst.components.pal_sanity.sleeping
        or inst.components.health and inst.components.health:IsDead() then return end
    inst._pc_evolution = { tasks = {}, parts = {} }
end

local function light(inst, scene)
    local adder = inst.components.colouradder
    if not adder or not inst.DoPeriodicTask then return end
    local colour = colours[scene.kind] or colours.evolve
    local peak = GetTime() + scene.timing.reveal
    scene.tasks.light = inst:DoPeriodicTask(2 * FRAMES, function()
        local dt = GetTime() - peak
        if dt >= .6 then
            adder:PopColour("pc_evolution")
            scene.tasks.light:Cancel()
            scene.tasks.light = nil
        elseif dt > -.4 then
            local t = 1 - math.abs(dt) / (dt < 0 and .4 or .6)
            local k = t*t*(3-2*t)
            adder:PushColour("pc_evolution", colour[1]*k, colour[2]*k, colour[3]*k, 0)
        end
    end, math.max(0, scene.timing.reveal - .4))
end

function M.Play(inst, growth, form, learned)
    local scene = inst._pc_evolution or {}
    scene.form, scene.stage, scene.learned = form, growth.stage, learned
    scene.kind = growth.rift_affinity and "rift_" .. growth.rift_affinity or "evolve"
    scene.route = router.Ceremony(growth.rift_affinity and "rift" or "evolve")
    scene.timing = M[scene.route.action]
    if inst._pc_evolution ~= scene then
        notify(inst, scene, "pal_evolution_started")
        notify(inst, scene, "pal_evolution_revealed")
        notify(inst, scene, "pal_evolution_finished")
        return
    end
    inst._pal_evolving = true
    scene.cancel = function() finish(inst, scene, true) end
    scene.remove = function() finish(inst, scene, true, true) end
    for _, event in ipairs(interrupts) do inst:ListenForEvent(event, scene.cancel) end
    inst:ListenForEvent("onremove", scene.remove)
    notify(inst, scene, "pal_evolution_started")
    if inst._pc_evolution ~= scene then return end
    -- The reveal deadline is authoritative even without a visual carrier.
    scene.tasks.reveal = inst:DoTaskInTime(scene.timing.reveal, function()
        scene.tasks.reveal = nil
        if inst._pc_evolution == scene then reveal(inst, scene, false) end
    end)
    scene.tasks.finish = inst:DoTaskInTime(scene.timing.duration, function()
        scene.tasks.finish = nil
        finish(inst, scene, false)
    end)
    if SpawnPrefab then
        local ok, err = pcall(function()
            require("palcraft/motion_effects").PlayRitual(inst, scene.kind, scene)
        end)
        if not ok then print("[Pal-Craft] evolution FX: " .. tostring(err)) end
    end
    if inst._pc_evolution ~= scene then return end
    light(inst, scene)
end

return M
