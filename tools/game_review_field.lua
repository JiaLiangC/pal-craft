-- Disposable QA only. FieldStage is a non-gameplay rehearsal; LoggerStage
-- uses a separate real forestry order and observes the native resource.
assert(TheWorld and TheWorld.ismastersim and TheNet:GetServerName() == "PalCraftScreenshotQA")
local q = assert(PCShots)
assert(q.Park and q.Clear and q.Pet and q.Spawn, "load the scene and motion helpers first")
local catalog = require("palcraft/motion_catalog")
local animations = require("palcraft/animations")

-- Clip, stationary prop, desired centre-to-centre gap in world units.
local scenes = {
    pigman         = { "chop",   "evergreen",      1.38 },
    beefalo        = { "haul",   "treasurechest",  1.62 },
    hound          = { "attack", "punchingbag",    1.15 },
    firehound      = { "work",   "cookpot",        1.12 },
    icehound       = { "work",   "icebox",         1.10 },
    bee            = { "work",   "flower",          .65 },
    rabbit         = { "pick",   "carrot_planted",  .72 },
    grassgekko     = { "dig",    "farm_soil",       .84 },
    otter          = { "pick",   "berrybush",       .92 },
    penguin        = { "work",   "icebox",          .96 },
    rocky          = { "mine",   "rock1",          1.44 },
    rook           = { "chop",   "evergreen",      1.55 },
    spider_warrior = { "attack", "punchingbag",     .99 },
    tallbird       = { "pick",   "carrot_planted",  .82 },
    leif           = { "tend",   "berrybush",      1.65 },
    lavae          = { "work",   "cookpot",        1.06 },
    frostfirehound = { "work",   "cookpot",        1.13 },
    bunnyman       = { "pick",   "berrybush",      1.10 },
    mole           = { "mine",   "rock1",          1.18 },
    crow           = { "pick",   "carrot_planted",  .72 },
    butterfly      = { "tend",   "flower",          .65 },
    lightninggoat  = { "haul",   "treasurechest",  1.25 },
    catcoon        = { "pick",   "berrybush",       .95 },
    moonmoth       = { "tend",   "flower",          .72 },
    saladmander    = { "pick",   "berrybush",       .94 },
    shadow_monkey  = { "haul",   "treasurechest",  1.02 },
    cave_bat       = { "attack", "punchingbag",     .96 },
}

local START, PROP, LANE = -5.4, 5.1, .4
local function finish(s, reason)
    local p = s.proof
    if s.task then s.task:Cancel() s.task = nil end
    if reason and s.pet:IsValid() then
        if s.logger then s.pet.components.pal_worker:SetStandby(true) end
        s.pet.components.locomotor:Stop()
    end
    p.done, p.error = reason == nil, reason
    p.phase = p.done and "done" or "failed"
end

local function beginLogging(s)
    local worker = s.pet.components.pal_worker
    worker:SetStandby(false)
    s.job = { kind = "chop", target = s.prop, field = true }
    if not worker:Assign(s.job) then return finish(s, "rejected") end
    s.proof.phase, s.nextStep = "logging", GetTime() + .5
    worker:Step(.5)
end

local function observeLogging(s, state)
    local pet, p, e = s.pet, s.proof, q.evidence
    local worker = pet.components.pal_worker
    if not e.chop then
        if worker.job ~= s.job then return finish(s, "order_lost") end
        -- Keep normal work visits, not an autonomous follow/dispatch loop.
        -- Only the real state graph decides whether and when a swing lands.
        if GetTime() >= s.nextStep then
            s.nextStep = GetTime() + .5
            worker:Step(.5)
        end
    elseif state == "idle" and pet.AnimState:IsCurrentAnimation(s.idle) then
        worker:SetStandby(true)
        p.logs = require("palcraft/items").Count(pet.components.inventory, "log")
        p.felled = not s.prop:IsValid() or s.prop:HasTag("stump")
        p.hits = #e.strikes
        if not p.felled or not e.timber or p.logs < 1 then return finish(s, "no_timber") end
        if e.chop ~= 1 or p.hits < 1 or e.desync ~= 0 or e.contacts.chop ~= p.hits then
            return finish(s, "strike_mismatch")
        end
        p.phase, s.rest = "recover", GetTime()
    end
end

local function drive(s)
    local pet, prop, p = s.pet, s.prop, s.proof
    p.elapsed = GetTime() - s.started
    if not pet:IsValid() or not prop:IsValid() and not (s.logger and q.evidence.chop) then return finish(s, "removed") end
    if p.elapsed > (s.logger and 15 or 9.5) then return finish(s, "timeout_" .. p.phase) end
    if pet:IsAsleep() or pet:IsInLimbo() or pet.components.combat.target then return finish(s, "interrupted") end
    local anim, move, state = pet.AnimState, pet.components.locomotor, pet.sg.currentstate.name
    local x, _, z = pet.Transform:GetWorldPosition()
    local dx, dz = x - s.x, z - s.z
    local distance = math.sqrt(dx*dx + dz*dz)
    s.x, s.z = x, z
    p.x, p.z, p.state = x - q.x, z - q.z, state
    p.advance = x - s.origin
    p.lateral = math.max(p.lateral, math.abs(p.z - (s.lane or LANE)))
    if p.lateral > .65 or dx < -.25 or distance > 1 then return finish(s, "off_route") end

    if p.phase == "walk" or p.phase == "run" then
        -- Count observed travel during the actual loops, not elapsed time,
        -- a requested speed, or the penguin's entrance into its slide.
        if state == "walk" and anim:IsCurrentAnimation(s.walk) then p.walk = p.walk + distance
        elseif state == "run" and anim:IsCurrentAnimation(s.run) then p.run = p.run + distance end
        if p.phase == "walk" and p.walk >= 4.1 and p.advance >= 4 then
            p.phase, p.turn = "run", p.x
            move:GoToPoint(s.goal, nil, true)
        elseif p.phase == "run" and x >= s.goal.x - .16 then
            move:Stop()
            p.phase, s.quiet = "settle", 0
        end
    elseif p.phase == "settle" then
        if p.walk < 4 or p.run < 3 or p.advance < 7 then return finish(s, "short_route") end
        s.quiet = distance < .006 and s.quiet + 1 or 0
        if s.quiet >= 4 and state == "idle" and anim:IsCurrentAnimation(s.idle) then
            pet:ForceFacePoint(prop:GetPosition())
            if s.logger then
                p.stop = p.x
                return beginLogging(s)
            end
            p.phase, p.stop = "pose", p.x
            local action = animations.Prepare(pet,p.clip)
            p.physical = action
            anim:PlayAnimation(action, false)
        end
    elseif p.phase == "logging" then
        observeLogging(s, state)
    elseif p.phase == "pose" then
        if state ~= "idle" or math.abs(p.x - p.stop) > .05 then return finish(s, "pose_moved") end
        if anim:IsCurrentAnimation(p.physical) then
            local frame = anim:GetCurrentAnimationFrame()
            if p.contact < 0 and frame >= p.expected then
                p.contact, p.contact_time = frame, p.elapsed
                p.gap = math.sqrt(pet:GetDistanceSqToInst(prop))
                if p.contact ~= p.expected then return finish(s, "missed_frame") end
                if math.abs(p.gap - p.reach) > .35 then return finish(s, "out_of_reach") end
            end
            if anim:AnimDone() and p.contact >= 0 then
                animations.Restore(pet)
                anim:PlayAnimation(animations.Prepare(pet,"idle"),true)
                p.phase, s.rest = "recover", GetTime()
            end
        else
            return finish(s, "pose_interrupted")
        end
    elseif p.phase == "recover" and GetTime() - s.rest >= .32 then
        if state ~= "idle" or not anim:IsCurrentAnimation(s.idle) or pet._pc_insert then return finish(s, "unstable") end
        finish(s)
    end
end

function q.LoggerStage()
    local base = q.ActionBase()
    q.Park()
    q.Spawn("homesign", -7.7, -.9)
    q.Spawn("evergreen", -5.6, -4.4)
    q.Spawn("sapling", -3.1, -3.4)
    q.Spawn("evergreen", 6.8, -3.9)
    q.Spawn("grass", 6.1, 1.3)
    local lane, treeX = .72, 4.3
    local tree = q.Spawn("evergreen", treeX, 0)
    tree.components.growable:SetStage(3)
    local pig = q.Pet("pigman", 12, false, -6.5, lane, nil, false, { base = true })
    local worker = pig.components.pal_worker
    assert(pig:GetDistanceSqToInst(q.base) <= base.radius^2 and tree:GetDistanceSqToInst(q.base) <= base.radius^2)
    assert(worker:SetFollowOnly(false, q.base))
    assert(require("palcraft/pal_skills").SetMode(pig, "work"))
    assert(worker:SetStandby(true))
    pig.components.talker:ShutUp()
    pig:ForceFacePoint(tree:GetPosition())
    q.Track(pig)
    local tool, e = tree.components.workable, q.evidence
    local route = animations.Route(pig, "chop")
    assert(route.level=="L1" and not route.insert and route.source=="native" and route.name=="atk")
    assert(route.build=="pc_pigman_skin" and route.bank=="pigman" and route.contact==13)
    e.chop_target, e.chop_actor = tree.GUID, pig.GUID
    e.initial_work, e.strikes, e.contacts, e.desync = tool:GetWorkLeft(), {}, {}, 0
    assert(e.initial_work > 0 and tool:GetWorkAction() == ACTIONS.CHOP)
    local reach = math.max(1.2, pig:GetPhysicsRadius(.5) + tree:GetPhysicsRadius(.25) + .1)
    local p = { id = "pigman", rehearsal = false, phase = "ready", done = false,
        walk = 0, run = 0, lateral = 0, advance = 0, elapsed = 0, clip = "chop",
        prop = tree.prefab, reach = reach, expected = route.contact, physical = route.name,
        contact = -1, gap = -1, initial_work = e.initial_work, strikes = e.strikes }
    local s = { logger = true, lane = lane, pet = pig, prop = tree, proof = p,
        goal = Vector3(q.x + treeX - math.sqrt(reach*reach - lane*lane), 0, q.z + lane) }
    q.field = s
    p.responses,p.restores = 0,0
    pig:ListenForEvent("pal_motion_cue",function(_,cue)
        if cue.clip~="chop" or cue.id~="impact" or not tree:IsValid() then return end
        local response=tree._pc_tree_response
        if response and response.step==0 and response.frame==cue.frame then
            p.responses=p.responses+1
            p.impact_scale={response.x,response.y}
            q.tasks[#q.tasks+1]=q.player:DoTaskInTime(8*FRAMES,function()
                if response.x==1 and response.y==1 and not tree._pc_tree_response then
                    p.restores=p.restores+1
                end
            end)
        end
    end)
    local worked = assert(tool.WorkedBy_Internal)
    tool.WorkedBy_Internal = function(component, actor, ...)
        -- The combo's optional DIG on the resulting stump is not a second chop.
        if actor == pig and component:GetWorkAction() == ACTIONS.CHOP then
            local frame = pig.AnimState:GetCurrentAnimationFrame()
            e.strikes[#e.strikes+1] = frame
            if frame ~= p.expected or not pig.AnimState:IsCurrentAnimation(p.physical)
                or pig.AnimState:GetBuild() ~= "pig_build" or pig._pc_native_skin ~= route.build
                or pig._pc_insert ~= route.insert then
                e.desync = e.desync + 1
            end
            if p.contact < 0 then
                p.contact, p.contact_time = frame, GetTime() - s.started
                p.gap = math.sqrt(pig:GetDistanceSqToInst(tree))
            end
        end
        return worked(component, actor, ...)
    end
    pig:ListenForEvent("itemget", function(_, data)
        if data.item and data.item.prefab == "log" then e.timber = true end
    end)
    return true
end

function q.FieldStage(id)
    local scene = assert(scenes[id], "missing field scene: " .. tostring(id))
    local clip = assert(catalog[id][scene[1]], "clip unavailable for " .. id)
    q.Clear()
    q.Park()
    local prop = q.Spawn(scene[2], PROP, LANE)
    if scene[2] == "evergreen" then prop.components.growable:SetStage(3) end
    local pet = q.Pet(id, 1, false, START, LANE)
    assert(pet.components.pal_worker:SetStandby(true))
    pet.components.talker:ShutUp()
    pet:ForceFacePoint(prop:GetPosition())
    local gap = math.max(scene[3], pet:GetPhysicsRadius(.5) + prop:GetPhysicsRadius(0) + .12)
    q.field = {
        pet = pet, prop = prop, goal = Vector3(q.x + PROP - gap, 0, q.z + LANE),
        proof = { id = id, rehearsal = true, phase = "ready", done = false,
            walk = 0, run = 0, lateral = 0, advance = 0, elapsed = 0,
            clip = scene[1], prop = prop.prefab, reach = gap, expected = assert(clip.impact),
            contact = -1, gap = -1 },
    }
    return true
end

function q.FieldGo()
    local s = assert(q.field, "FieldStage must run first")
    if s.proof.phase ~= "ready" then return false end
    local x, _, z = s.pet.Transform:GetWorldPosition()
    s.walk, s.run, s.idle = animations.Name(s.pet,"walk"), animations.Name(s.pet,"run"), animations.Name(s.pet,"idle")
    s.x, s.z, s.origin, s.started = x, z, x, GetTime()
    s.proof.phase = "walk"
    s.pet.components.locomotor:GoToPoint(s.goal, nil, false)
    s.task = q.player:DoPeriodicTask(FRAMES, function() drive(s) end)
    q.tasks[#q.tasks+1] = s.task
    return true
end

function q.LoggerGo()
    assert(q.field and q.field.logger, "LoggerStage must run first")
    return q.FieldGo()
end

function q.FieldReport()
    local p = q.field and q.field.proof or { phase = "empty", done = false }
    print("FIELD_PROOF " .. json.encode(p))
end
