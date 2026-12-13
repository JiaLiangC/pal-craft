require("stategraphs/commonstates")
local rules = require("palcraft/rules")

local states = {
    State {
        name = "idle",
        tags = { "idle", "canrotate" },
        onenter = function(inst)
            inst.components.locomotor:StopMoving()
            inst.AnimState:PlayAnimation(inst.pal_species.idle, true)
        end,
    },
    State {
        name = "walk",
        tags = { "moving", "canrotate" },
        onenter = function(inst)
            inst.components.locomotor:WalkForward()
            inst.AnimState:PlayAnimation(inst.pal_species.walk, true)
        end,
    },
    State {
        name = "run",
        tags = { "moving", "running", "canrotate" },
        onenter = function(inst)
            inst.components.locomotor:RunForward()
            inst.AnimState:PlayAnimation(inst.pal_species.run, true)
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
            inst.AnimState:PlayAnimation("work", true)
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
