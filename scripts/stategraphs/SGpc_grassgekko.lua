require("stategraphs/commonstates")
local rules = require("palcraft/rules")
local animations = require("palcraft/animations")
local timeline = require("palcraft/motion_timeline")
local expressions = require("palcraft/motion_expressions")
local effects = require("palcraft/motion_effects")
local audio = require("palcraft/audio")
local music = require("palcraft/music")
local skills = require("palcraft/pal_skills")

local function castClip(inst, data)
    return animations.CastAction(inst.pal_species, inst._pc_appearance, data.skill, data.clip)
end

-- The owner can withdraw an in-flight action before rebinding its build.
-- Keep cancellation in the graph so normal onexit cleanup runs exactly once.
local function cancelAction(inst)
    inst.sg:GoToState("idle")
end

local function loop(inst, state, phase, previous, route)
    local anim = inst.AnimState
    local prev = inst.sg.laststate and inst.sg.laststate.name
    local changing = (prev == "walk" or prev == "run") and (state == "walk" or state == "run")
    previous = previous or prev and animations.Route(inst,prev)
    route = route or animations.Route(inst,state)
    local old, new = previous and previous.clip, route.clip
    local bridge
    if not changing then
        bridge = old and old.leave and previous.bank == route.bank
            and anim:IsCurrentAnimation(previous.name) and old.leave
            or new and new.enter
    end
    local name = animations.Prepare(inst, state, bridge, route)
    if changing and previous.name == name and (anim:IsCurrentAnimation(name)
        or old and old.enter and anim:IsCurrentAnimation(old.enter)) then
        -- Both hound speeds share a loop, including an already queued run_pre.
        return
    end
    if bridge and anim.PushAnimation then
        anim:PlayAnimation(bridge)
        anim:PushAnimation(name, true)
    else
        anim:PlayAnimation(name, true)
        if phase then anim:SetFrame(phase) end
    end
end

local function stride(inst)
    local sg, anim = inst.sg, inst.AnimState
    local state, prev = sg.currentstate.name, sg.laststate and sg.laststate.name
    local phase, previous
    local route = animations.Route(inst,state)
    if prev == "walk" or prev == "run" then
        previous = animations.Route(inst,prev)
        local old, new = previous.clip, route.clip
        if old and new and anim:IsCurrentAnimation(previous.name) then
            phase = math.floor(anim:GetCurrentAnimationFrame() * new.frames / old.frames) % new.frames
        end
    end
    local move = inst.components.locomotor
    if state == "walk" then move:WalkForward() else move:RunForward() end
    loop(inst, state, phase, previous, route)
    timeline.SetRate(inst, animations.Stride(inst, state, route.clip))
    local mem, clip = sg.statemem, route.clip
    if clip and (clip.feet or state == "run") then
        mem.stride_clip, mem.stride_anim = clip, route.name
        mem.stride_frame = phase or -1
        local x, _, z = inst.Transform:GetWorldPosition()
        mem.stride_x, mem.stride_z = x, z
    end
end

local function workImpact(inst, mem)
    if mem.garden then return require("palcraft/gardening").Impact(inst, mem) end
    return inst.components.pal_worker:SwingImpact(mem)
end

local function endWork(inst, mem)
    local worker = inst.components.pal_worker
    if mem.job and worker.job == mem.job then worker:CancelJob()
    else inst.sg:GoToState("idle") end
end

local function holdWork(inst, mem, ticks)
    mem.hold = animations.Prepare(inst, mem.route.wait or "idle")
    inst.AnimState:PlayAnimation(mem.hold, true)
    mem.preparing = GetTime() + (ticks + 2) * FRAMES
    inst.sg:SetTimeout((ticks - .25) * FRAMES)
end

local function startWork(inst, mem, period)
    mem.action = animations.WorkAction(inst, mem.kind)
    local route = animations.Route(inst, mem.action)
    mem.route = route
    mem.material, mem.native_chop = effects.WorkMaterial(mem.target), effects.NativeChopSound(mem.target)
    local pickable = mem.target and mem.target.components and mem.target.components.pickable
    mem.native_pick = pickable and pickable.picksound ~= nil
    if mem.garden then inst:ForceFacePoint(mem.point.x, 0, mem.point.z)
    else inst:ForceFacePoint(mem.target:GetPosition()) end
    local ticks = math.floor(period / FRAMES + .5)
    -- The registered axe contact is halfway through the stroke. Budget
    -- equal native stance windows so contact stays halfway through the job.
    if route.stance_ticks and ticks >= 4 then
        mem.stance = math.min(route.stance_ticks, math.floor((ticks-2)/2))
        mem.core_period = (ticks - 2*mem.stance) * FRAMES
        holdWork(inst, mem, mem.stance)
    elseif mem.single and ticks > 30 then
        -- Long waits must never loop the actual release.
        mem.core_period = 1
        holdWork(inst, mem, ticks-30)
    elseif not timeline.Play(inst, mem.action, workImpact, period, nil, nil, route) then
        endWork(inst, mem)
    end
end

local function watchWork(inst)
    local mem = inst.sg.statemem
    if mem.hit or not mem.route or not mem.target then return end
    local worker = inst.components.pal_worker
    if not mem.target:IsValid() or mem.target:IsInLimbo()
        or mem.station and worker.job ~= mem.station
        or mem.job and not worker:OwnsSwing(mem) then
        inst.sg:GoToState("idle")
    end
end

local function nextWork(inst, mem, complete)
    local worker = inst.components.pal_worker
    if complete and not mem.single and worker:OwnsSwing(mem) then
        mem.repeat_work = true
        inst.sg:GoToState("work")
    else
        endWork(inst, mem)
    end
end

local function attackImpact(inst, mem)
    local combat = inst.components.combat
    if combat.target ~= mem.target or not rules.CanFight(inst, mem.target) then return false end
    -- Native DoAttack returns nil even on a hit. Preserve its miss events.
    local landed = not combat.CanHitTarget or combat:CanHitTarget(mem.target, combat:GetWeapon())
    mem.impact_landed = combat:DoAttack(mem.target) ~= false and landed
    return mem.impact_landed
end

local function canCast(inst, data)
    local c = inst.components
    return type(data) == "table" and type(data.release) == "function"
        and not inst:IsAsleep() and not inst:IsInLimbo() and not c.health:IsDead()
        and not (c.pal_worker and c.pal_worker.virtual)
        and not (c.freezable and c.freezable:IsFrozen())
        and not (c.sleeper and c.sleeper:IsAsleep())
        and (not data.target or data.target:IsValid() and not data.target:IsInLimbo())
end

local function castImpact(inst, mem)
    local data = mem.cast
    local released = data.target == mem.target and canCast(inst, data) and data.release(inst, data) == true
    effects.Finish(inst)
    -- A rejected direct hit must not emit contact cues or unlock an early
    -- recovery. The cast still spent its cooldown and may have later beats.
    mem.impact_landed = released and data.primary_hit ~= false
    return mem.impact_landed
end

local function faceRecipient(inst, mem)
    -- A friendly cast has no combat target. Aim at a currently eligible ally
    -- without writing it into the request; release reselects and validates.
    local skill = skills.Skills[mem.skill]
    local allies = require("palcraft/pal_combat").SupportTargets(inst, skill)
    local candidate
    for _, ally in ipairs(allies or {}) do
        if not candidate or ally.components.health:GetPercent() < candidate.components.health:GetPercent() then
            candidate = ally
        end
    end
    if candidate and candidate ~= inst and candidate:IsValid() and not candidate:IsInLimbo() then
        inst:ForceFacePoint(candidate:GetPosition())
    end
end

local function attackRecovery(inst)
    local mem = inst.sg.statemem
    local clip = mem.route and mem.route.clock
    if not clip or not clip.impact or not mem.schedule then return end
    local rows = {}
    for i, row in ipairs(mem.schedule) do
        if row.id == "recover" then return end
        rows[i] = row
    end
    local frame = math.min(clip.frames-1, math.max(clip.impact+1, math.floor(clip.frames*.75)))
    if frame <= clip.impact then return end
    -- The timeline cache is shared by all actors; extend only this swing's copy.
    rows[#rows+1] = { frame = frame, id = "recover", order = #rows+1 }
    table.sort(rows, function(a, b) return a.frame < b.frame or a.frame == b.frame and a.order < b.order end)
    mem.schedule = rows
end

local function releaseRecovery(inst, cue)
    local sg, mem = inst.sg, inst.sg.statemem
    local clip = mem.route and mem.route.clock
    if type(cue) ~= "table" or cue.id ~= "recover" or cue.clip ~= mem.clip or cue.skill ~= mem.skill
        or not mem.hit or not mem.impact_landed or mem.recovering or not clip
        or type(cue.frame) ~= "number" or (cue.logical_frame or cue.frame) <= (clip.impact or 0)
        or timeline.HasPendingHits(inst)
        or inst._pc_motion_dash or inst:IsAsleep() or inst.components.health:IsDead()
        or (inst.components.freezable and inst.components.freezable:IsFrozen())
        or (inst.components.sleeper and inst.components.sleeper:IsAsleep()) then return end
    mem.recovering = true
    sg:RemoveStateTag("attack")
    sg:RemoveStateTag("busy")
    sg:AddStateTag("caninterrupt")
    sg:AddStateTag("canrotate")
    if sg.currentstate.name == "attack" and mem.next_cast then
        require("palcraft/skill_cast").TryQueued(inst)
    end
end

local function castCue(inst, cue)
    if cue and cue.id == "windup" then
        local mem = inst.sg.statemem
        local remaining = timeline.TimeToImpact(inst)
        if remaining >= .12 then
            require("palcraft/motion_dash").Begin(inst, mem.clip, mem.target, {
                windup = true, duration = remaining-.05, anticipation = .05 })
        end
    end
    releaseRecovery(inst, cue)
end

local function actionBeat(inst, cue)
    local mem = inst.sg.statemem
    if not cue or cue.clip ~= mem.clip or cue.skill ~= mem.skill or cue.target ~= mem.target then return end
    if cue.beat == "lockon" or cue.beat == "anticipation" then
        if mem.route and mem.route.target == "ally" then return faceRecipient(inst, mem) end
        local target = mem.target
        if target and target:IsValid() and not target:IsInLimbo() then
            inst:ForceFacePoint(target:GetPosition())
        end
    end
end

local signature_audio = { sig_cleave = "cleave", sig_slam = "slam", sig_charge = "charge", sig_pounce = "pounce" }
local element_audio = { fire = "fire", ice = "ice", thunder = "bolt", dark = "shadow", rock = "slam", grass = "heal" }

local function skillHit(inst, data)
    if type(data) ~= "table" then return end
    if data.interrupted == true then
        audio.PlayLayered(inst, "interrupt", { target = data.target })
        inst:PushEvent("pal_skill_interrupt", { skill = data.skill, target = data.target, hit = data.hit,
            actual = data.actual, intensity = data.intensity, interrupted = true })
    end
    if type(data.actual) ~= "number" or data.actual <= 0 then return end
    local skill = skills.Skills[data.skill]
    if not skill then return end
    local mem, profile = inst.sg.statemem, nil
    if data.healing and mem.skill == data.skill and mem.route and mem.route.target == "ally"
        and data.target and data.target ~= inst and data.target:IsValid() and not data.target:IsInLimbo() then
        inst:ForceFacePoint(data.target:GetPosition())
    end
    if data.skill == "flame_combo" then
        profile = data.intensity == "heavy" and "combo_heavy" or "combo_light"
    elseif data.healing then profile = "heal"
    elseif mem.skill == data.skill then profile = signature_audio[mem.clip] end
    profile = profile or (skill.faction == "lunar" and "lunar" or skill.faction == "shadow" and "shadow")
        or element_audio[skill.element] or "cleave"
    audio.PlayLayered(inst, profile, { target = data.target })
    if not data.healing and data.intensity == "heavy" then music.NotifyBossCombat(inst, data.target) end
end

local function stepStride(inst)
    local mem, anim = inst.sg.statemem, inst.AnimState
    local clip = mem.stride_clip
    if not clip or not anim:IsCurrentAnimation(mem.stride_anim) then return end
    local previous, frame = mem.stride_frame, anim:GetCurrentAnimationFrame() % clip.frames
    if previous == frame then return end
    local x, _, z = inst.Transform:GetWorldPosition()
    local moved = (x-mem.stride_x)^2+(z-mem.stride_z)^2
    mem.stride_frame, mem.stride_x, mem.stride_z = frame, x, z
    if moved < .02^2 or moved > 2.5^2 then return end
    if not clip.feet then
        if previous >= 0 and math.floor(previous*2/clip.frames) ~= math.floor(frame*2/clip.frames) then
            effects.Stride(inst, true)
        end
        return
    end
    -- Detect crossings, not equality: a speed modifier can skip a whole frame.
    for _, contact in ipairs(clip.feet) do
        if previous < frame and previous < contact and contact <= frame
            or previous > frame and (previous < contact or contact <= frame) then
            effects.Stride(inst, inst.sg.currentstate.name == "run")
            break
        end
    end
end

local function canReact(inst)
    local sg, c = inst.sg, inst.components
    return not inst:IsAsleep() and not inst:IsInLimbo() and not c.health:IsDead()
        and not sg:HasStateTag("busy") and not sg:HasStateTag("attack") and not sg:HasStateTag("sleeping")
        and not sg:HasStateTag("palcasting") and not inst._pc_motion_dash and not inst._pal_evolving
        and not (c.sleeper and c.sleeper:IsAsleep()) and not (c.freezable and c.freezable:IsFrozen())
        and not (c.combat and rules.CanFight(inst, c.combat.target))
        and not (c.pal_worker and (c.pal_worker.virtual or c.pal_worker.in_routine))
end

local function scheduleQuirk(inst)
    local now, mem = GetTime(), inst.sg.mem
    if not mem.next_quirk_time then
        mem.prev_quirk_time, mem.next_quirk_time = now, now + 18 + math.random()*12
    end
    inst.sg:SetTimeout(math.max(1, mem.next_quirk_time-now))
end

local function idleQuirk(inst)
    local c, mem, now = inst.components, inst.sg.mem, GetTime()
    local worker = c.pal_worker
    if now >= mem.next_quirk_time then
        if canReact(inst) and c.pal_sanity and c.pal_sanity.hunger >= 30
            and not (worker and (worker.working or worker.job or worker.quick or worker.returning)) then
            effects.PlayPersonality(inst)
        end
        mem.prev_quirk_time, mem.next_quirk_time = now, now + 18 + math.random()*12
    end
    scheduleQuirk(inst)
end

local function onJoy(inst)
    if not canReact(inst) or inst.sg.currentstate.name == "pal_joy" or inst.sg:HasStateTag("moving")
        or inst.components.locomotor:WantsToMoveForward()
        or GetTime() - (inst.sg.mem.prev_joy_time or -2) < 1.5 then return end
    inst.sg:GoToState("pal_joy")
end

local function finishAction(inst)
    local complete = timeline.Advance(inst)
    if complete == nil then return end
    local sg, mem = inst.sg, inst.sg.statemem
    if complete and sg.currentstate.name == "attack" and mem.next_cast then
        if require("palcraft/skill_cast").TryQueued(inst) or sg.statemem ~= mem then return end
    end
    sg:GoToState("idle")
end

local states = {
    State {
        name = "idle",
        tags = { "idle", "canrotate" },
        onenter = function(inst)
            inst.components.locomotor:StopMoving()
            loop(inst,"idle")
            scheduleQuirk(inst)
        end,
        ontimeout = idleQuirk,
    },
    State {
        name = "pal_joy",
        tags = { "caninterrupt", "canrotate" },
        onenter = function(inst)
            inst.components.locomotor:StopMoving()
            -- The painted stand accompanies the original petal effect.
            if animations.IsBeefalo(inst) or animations.IsHound(inst) then loop(inst, "idle")
            else inst.AnimState:PlayAnimation(animations.Prepare(inst,"pal_joy"),true) end
            local now = GetTime()
            inst.sg.mem.prev_joy_time, inst.sg.mem.prev_quirk_time = now, now
            inst.sg.mem.next_quirk_time = now + 18 + math.random()*12
            inst.sg.statemem.joy_fx = effects.PlayJoy(inst)
            inst.sg:SetTimeout(.6)
        end,
        ontimeout = function(inst) inst.sg:GoToState("idle") end,
        onexit = function(inst)
            local fx = inst.sg.statemem.joy_fx
            if fx and fx:IsValid() then fx:Remove() end
            animations.Restore(inst)
        end,
    },
    State {
        name = "walk",
        tags = { "moving", "canrotate" },
        onenter = stride,
        onupdate = stepStride,
        onexit = timeline.Exit,
    },
    State {
        name = "run",
        tags = { "moving", "running", "canrotate" },
        onenter = stride,
        onupdate = stepStride,
        onexit = timeline.Exit,
    },
    State {
        name = "eat",
        tags = { "busy", "caninterrupt" },
        onenter = function(inst)
            inst.components.locomotor:StopMoving()
            -- Resume the visible pose, not the already settled meal.
            local meal = animations.Route(inst, "eat")
            animations.Play(inst, meal, meal.loop or meal.action == "idle")
            inst.sg:SetTimeout(meal.post and 2 or 1.2)
        end,
        ontimeout = function(inst) inst.sg:GoToState("idle") end,
    },
    State {
        name = "pal_resting",
        tags = { "busy", "caninterrupt" },
        onenter = function(inst)
            inst.components.locomotor:StopMoving()
            inst.AnimState:PlayAnimation(animations.Resolve(inst, "sleeping"), true)
            inst.components.pal_sanity:BeginSleep()
        end,
        onexit = function(inst)
            inst.components.pal_sanity:EndSleep()
        end,
    },
    State {
        name = "work",
        tags = { "busy", "palworking", "caninterrupt" },
        onenter = function(inst, data)
            inst.components.locomotor:StopMoving()
            local worker, mem = inst.components.pal_worker, inst.sg.statemem
            mem.cancel_motion = cancelAction
            if data and data.garden then
                mem.garden, mem.garden_cursor, mem.point = data.garden, data.garden.cursor, data.point
                mem.single, mem.kind = true, "garden"
                startWork(inst, mem, data.period)
                return
            end
            local period = worker:BeginSwing(mem)
            if period == false then
                worker.working = false
                inst.sg:GoToState("idle")
            elseif period then
                startWork(inst, mem, period)
            else
                -- Stations advance on PalWorker's own progress clock. Land
                -- once at the real object, never synthesize a second harvest.
                local action = animations.WorkAction(inst)
                local route = animations.Route(inst, action)
                if route.target == "work" and worker.job then
                    local target = worker.job.target
                    if not target or not target:IsValid() or target:IsInLimbo() then
                        inst.sg:GoToState("idle")
                        return
                    end
                    mem.station, mem.target, mem.route = worker.job, target, route
                    inst:ForceFacePoint(target:GetPosition())
                end
                inst.AnimState:PlayAnimation(animations.Prepare(inst,action,nil,route), not mem.station)
            end
        end,
        onupdate = watchWork,
        ontimeout = function(inst)
            local worker, mem = inst.components.pal_worker, inst.sg.statemem
            if mem.settling then
                nextWork(inst, mem, inst.AnimState:IsCurrentAnimation(mem.route.recover))
                return
            end
            if mem.preparing then
                local valid = mem.garden and worker.quick == mem.garden and mem.garden_cursor == mem.garden.cursor
                    or mem.job and worker:OwnsSwing(mem) and mem.target:IsValid() and not mem.target:IsInLimbo()
                if not valid or inst:IsAsleep() or GetTime() > mem.preparing or not inst.AnimState:IsCurrentAnimation(mem.hold) then
                    endWork(inst, mem)
                else
                    mem.preparing = nil
                    if mem.target then inst:ForceFacePoint(mem.target:GetPosition()) end
                    if not timeline.Play(inst, mem.action, workImpact, mem.core_period, nil, nil, mem.route) then
                        endWork(inst, mem)
                    end
                end
                return
            end
            local complete = timeline.Advance(inst)
            if complete == nil then return end
            if complete and mem.stance then
                mem.settling = true
                timeline.RestoreRate(inst)
                animations.Restore(inst)
                inst.sg:SetTimeout((mem.stance-.25) * FRAMES)
            else
                nextWork(inst, mem, complete)
            end
        end,
        onexit = function(inst)
            timeline.Exit(inst)
            local mem = inst.sg.statemem
            if mem.job or mem.garden then inst.components.pal_worker.working = false end
        end,
    },
    State {
        name = "attack",
        tags = { "attack", "busy" },
        onenter = function(inst)
            inst.components.locomotor:StopMoving()
            inst.sg.statemem.cancel_motion = cancelAction
            if inst._pc_expressions_bound then expressions.Apply(inst, "focus") end
            inst.sg.statemem.target = inst.components.combat.target
            music.NotifyBossCombat(inst, inst.sg.statemem.target)
            inst.components.combat:StartAttack()
            if inst.sg.statemem.target ~= nil then
                inst:ForceFacePoint(inst.sg.statemem.target:GetPosition())
            end
            if not timeline.Play(inst, "attack", attackImpact, nil, nil, true) then inst.sg:GoToState("idle")
            else attackRecovery(inst) end
        end,
        ontimeout = finishAction,
        events = { EventHandler("pal_motion_cue", releaseRecovery) },
        onexit = function(inst) timeline.Exit(inst) expressions.Reset(inst) end,
    },
    State {
        name = "pal_cast",
        tags = { "busy", "caninterrupt", "palcasting" },
        onenter = function(inst, data)
            if not canCast(inst, data) then inst.sg:GoToState("idle") return end
            inst.components.locomotor:StopMoving()
            local mem = inst.sg.statemem
            mem.cancel_motion = cancelAction
            mem.cast, mem.target, mem.skill = data, data.target, data.skill
            music.NotifyBossCombat(inst, mem.target)
            if data.target then inst:ForceFacePoint(data.target:GetPosition()) end
            if inst._pc_expressions_bound then expressions.Apply(inst, "focus") end
            local action = castClip(inst, data)
            if not action or not timeline.Play(inst, action, castImpact, nil, data.rate, true) then
                inst.sg:GoToState("idle")
                return
            end
        end,
        ontimeout = finishAction,
        events = { EventHandler("pal_motion_cue", castCue) },
        onexit = function(inst)
            require("palcraft/motion_dash").Stop(inst)
            effects.Finish(inst)
            timeline.Exit(inst)
            expressions.Reset(inst)
        end,
    },
}

CommonStates.AddHitState(states, nil, function(inst) return animations.Resolve(inst, "hit") end)
CommonStates.AddDeathState(states)
CommonStates.AddSleepStates(states)
CommonStates.AddFrozenStates(states)

-- Keep common state events while playing only poses present in each bank.
for _, state in ipairs(states) do
    if state.name == "thaw" then
        -- Keep CommonStates' unfreeze event and cleanup. Custom banks hold
        -- their frozen pose; vanilla Beefalo has its own thaw clip.
        state.onenter = function(inst)
            inst.components.locomotor:StopMoving()
            local native = animations.IsBeefalo(inst) or animations.IsHound(inst)
                or animations.Clip(inst,"frozen_loop_pst")
            inst.AnimState:PlayAnimation(animations.Prepare(inst, native and "frozen_loop_pst" or "frozen"), not native)
            inst.SoundEmitter:PlaySound("dontstarve/common/freezethaw", "thawing")
            if not inst.components.freezable or not inst.components.freezable:IsFrozen() then
                inst.sg:GoToState("hit")
            end
        end
    elseif state.name == "sleep" or state.name == "sleeping" or state.name == "wake" or state.name == "death" then
        local name, waking = state.name, state.name == "wake"
        state.onenter = function(inst)
            inst.components.locomotor:StopMoving()
            inst.AnimState:PlayAnimation(animations.Resolve(inst, name), name == "sleeping")
            if name == "death" then RemovePhysicsColliders(inst) inst:DropDeathLoot() end
            if waking and inst.components.sleeper ~= nil and inst.components.sleeper:IsAsleep() then
                inst.components.sleeper:WakeUp()
            end
        end
    end
    local enter, freezing = state.onenter, state.name == "frozen"
    state.onenter = function(inst, ...)
        -- Restore before CommonStates can play hit/frozen/death/sleep poses.
        if animations.IsBeefalo(inst) then require("palcraft/appearance").BeefaloBank(inst) end
        if animations.IsHound(inst) then require("palcraft/appearance").HoundBank(inst) end
        if freezing then animations.Prepare(inst,"frozen") end
        if enter then return enter(inst, ...) end
    end
end

return StateGraph("pc_grassgekko", states, {
    EventHandler("locomote", function(inst)
        local sg, locomotor = inst.sg, inst.components.locomotor
        local cancellable = sg.currentstate.name == "pal_joy" or sg.statemem.recovering
        if not sg:HasStateTag("idle") and not sg:HasStateTag("moving")
            and not (cancellable and locomotor:WantsToMoveForward()) then
            return
        end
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
    EventHandler("oneat", onJoy),
    EventHandler("pal_fed", onJoy),
    EventHandler("feed", onJoy),
    EventHandler("petted", onJoy),
    EventHandler("celebrate", onJoy),
    EventHandler("celebration", onJoy),
    EventHandler("pal_action_beat", actionBeat),
    EventHandler("pal_skill_hit", skillHit),
    EventHandler("doattack", function(inst)
        if not inst.components.health:IsDead() and not inst.sg:HasStateTag("busy")
            and rules.CanFight(inst, inst.components.combat.target) then
            inst.sg:GoToState("attack")
        end
    end),
}, "idle")
