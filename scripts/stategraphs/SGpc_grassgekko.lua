require("stategraphs/commonstates")
local rules = require("palcraft/rules")

local function pose(inst, state)
    local worker = inst.components.pal_worker
    local job = worker and (worker.quick or worker.job)
    local kind = job and job.kind
    if state == "work" and kind and kind ~= "guard" and kind ~= "haul" and inst.pal_species.skills[kind] then
        return "work_" .. kind
    end
    local inventory = inst.components.inventory
    local logs, loaded = 0, false
    if inventory then
        for _, item in pairs(inventory.itemslots) do
            if item:IsValid() then
                loaded = true
                if item.prefab == "log" then
                    local stack = item.components.stackable
                    logs = logs + (stack and stack:StackSize() or 1)
                end
            end
        end
    end
    if loaded then
        return state .. (logs >= 4 and "_bundle" or logs > 0 and "_timber" or "_load")
    end
    return inst.pal_species[state] or state
end

local function play(inst, state)
    inst.AnimState:PlayAnimation(pose(inst, state), true)
end

local function updateCargo(inst)
    -- Inventory events can precede the slot mutation. Recheck after the transfer.
    if inst._pc_pose_refresh then return end
    inst._pc_pose_refresh = inst:DoTaskInTime(0, function(pet)
        pet._pc_pose_refresh = nil
        local state = pet.sg and pet.sg.currentstate and pet.sg.currentstate.name
        if state == "idle" or state == "walk" or state == "run" or state == "work" then
            local name = pose(pet, state)
            if not pet.AnimState:IsCurrentAnimation(name) then pet.AnimState:PlayAnimation(name, true) end
        end
    end)
end

local states = {
    State {
        name = "idle",
        tags = { "idle", "canrotate" },
        onenter = function(inst)
            inst.components.locomotor:StopMoving()
            play(inst, "idle")
        end,
    },
    State {
        name = "walk",
        tags = { "moving", "canrotate" },
        onenter = function(inst)
            inst.components.locomotor:WalkForward()
            play(inst, "walk")
        end,
    },
    State {
        name = "run",
        tags = { "moving", "running", "canrotate" },
        onenter = function(inst)
            inst.components.locomotor:RunForward()
            play(inst, "run")
        end,
    },
    State {
        name = "pal_stretch",
        tags = { "busy", "caninterrupt" },
        onenter = function(inst)
            inst.components.locomotor:StopMoving()
            inst.AnimState:PlayAnimation(inst.pal_species.attack)
            inst.sg:SetTimeout(1.2)
        end,
        ontimeout = function(inst) inst.sg:GoToState("idle") end,
    },
    State {
        name = "pal_resting",
        tags = { "busy", "caninterrupt" },
        onenter = function(inst)
            inst.components.locomotor:StopMoving()
            inst.AnimState:PlayAnimation("sleep_loop", true)
            inst.components.pal_sanity:BeginSleep()
        end,
        onexit = function(inst)
            inst.components.pal_sanity:EndSleep()
        end,
    },
    State {
        name = "work",
        tags = { "busy", "palworking", "caninterrupt" },
        onenter = function(inst)
            inst.components.locomotor:StopMoving()
            play(inst, "work")
        end,
    },
    State {
        name = "attack",
        tags = { "attack", "busy" },
        onenter = function(inst)
            inst.components.locomotor:StopMoving()
            inst.sg.statemem.target = inst.components.combat.target
            inst.components.combat:StartAttack()
            if inst.sg.statemem.target ~= nil then
                inst:FacePoint(inst.sg.statemem.target:GetPosition())
            end
            inst.AnimState:PlayAnimation(inst.pal_species.attack)
            inst.sg:SetTimeout(0.8)
        end,
        timeline = {
            TimeEvent(8 * FRAMES, function(inst)
                local target = inst.sg.statemem.target
                if rules.CanFight(inst, target) then
                    inst.components.combat:DoAttack(target)
                end
            end),
        },
        ontimeout = function(inst)
            inst.sg:GoToState("idle")
        end,
        events = {
            EventHandler("animover", function(inst)
                inst.sg:GoToState("idle")
            end),
        },
    },
}

CommonStates.AddHitState(states, nil, function(inst) return inst.pal_species.hit or "hit" end)
CommonStates.AddDeathState(states)
CommonStates.AddSleepStates(states)
CommonStates.AddFrozenStates(states)

-- Keep the common sleep events for species without dedicated sleep animations.
for _, state in ipairs(states) do
    if state.name == "sleep" or state.name == "sleeping" or state.name == "wake" then
        local onenter, waking = state.onenter, state.name == "wake"
        state.onenter = function(inst)
            if inst.pal_species.sleep ~= false then return onenter(inst) end
            inst.components.locomotor:StopMoving()
            inst.AnimState:PlayAnimation(inst.pal_species.idle)
            if waking and inst.components.sleeper ~= nil and inst.components.sleeper:IsAsleep() then
                inst.components.sleeper:WakeUp()
            end
        end
    end
end

return StateGraph("pc_grassgekko", states, {
    EventHandler("itemget", updateCargo),
    EventHandler("itemlose", updateCargo),
    EventHandler("locomote", function(inst)
        if not inst.sg:HasStateTag("idle") and not inst.sg:HasStateTag("moving") then
            return
        end
        local locomotor = inst.components.locomotor
        local nextstate = not locomotor:WantsToMoveForward() and "idle"
            or (locomotor:WantsToRun() and "run" or "walk")
        if inst.sg.currentstate.name ~= nextstate then
            inst.sg:GoToState(nextstate)
        end
    end),
    CommonHandlers.OnAttacked(),
    CommonHandlers.OnDeath(),
    CommonHandlers.OnSleep(),
    CommonHandlers.OnFreeze(),
    EventHandler("doattack", function(inst)
        if not inst.components.health:IsDead() and not inst.sg:HasStateTag("busy")
            and rules.CanFight(inst, inst.components.combat.target) then
            inst.sg:GoToState("attack")
        end
    end),
}, "idle")
