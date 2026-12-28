local H, S = require("harness"), require("support")
local motion = require("motion_runtime")
local effects = require("palcraft/motion_effects")
local response = require("palcraft/tree_response")

local function resource(x, y)
    local tree = S.entity("evergreen", 1)
    tree:AddTag("tree")
    tree:AddComponent("workable")
    tree.components.growable = { stage = 3 }
    tree.components.workable:SetWorkAction(ACTIONS.CHOP)
    tree.components.workable:SetWorkLeft(15)
    local anim = tree.AnimState
    anim.sx, anim.sy, anim.samples = x or 1, y or 1, 0
    if x then function anim:GetScale() return self.sx, self.sy end end
    function anim:SetScale(a, b) self.sx, self.sy, self.samples = a, b, self.samples + 1 end
    anim:PlayAnimation("chop_tall", false)
    tree.Transform:SetScale(1.15, 1.15, 1.15)
    return tree, anim
end

local function forester(tree)
    local pet = S.pet("pigman", S.player())
    pet.components.pal_genetics.career.aptitude_offset = 0
    local sg = motion.attach(pet)
    effects.Bind(pet)
    local worker = pet.components.pal_worker
    assert(worker:Assign({ kind = "chop", target = tree, field = true }))
    worker:Step(.5)
    return pet, sg, worker
end

H.test("Tree response: a successful native work contact compresses once and settles within six frames", function()
    local tree, anim = resource()
    local pig, sg = forester(tree)
    H.equal(anim.samples, 0)
    sg:Advance()
    local pulse = assert(tree._pc_tree_response)
    local timer = pulse.task
    H.equal(pulse.frame, 13)
    H.equal(pig.AnimState:GetCurrentAnimationFrame(), pulse.frame)
    H.equal(pig.animation, "atk")
    H.equal(pig.overrides.swap_object, nil)
    H.equal(pulse.step, 0)
    H.equal(tree.components.workable:GetWorkLeft(), 12)
    H.near(anim.sx, 1.065)
    H.near(anim.sy, .91)
    H.equal(tree.animation, "chop_tall")
    H.near(tree.scale, 1.15)
    response.Impact(pig, pig.events.pal_motion_cue)
    H.equal(anim.samples, 1)
    H.equal(#tree.tasks, 1)
    H.near(timer.period, 2/30)
    for step, expected in ipairs({ { .975, 1.033 }, { 1.012, .986 }, { 1, 1 } }) do
        S.advance(timer.period)
        timer.fn(tree)
        H.equal(pulse.step, step)
        H.near(anim.sx, expected[1])
        H.near(anim.sy, expected[2])
    end
    H.near(S.time - pulse.start, .2)
    H.equal(timer.cancelled, true)
    H.equal(tree._pc_tree_response, nil)
    H.equal(pig._pc_reacting_tree, nil)
    H.equal(tree.components.workable:GetWorkLeft(), 12)
    H.near(tree.scale, 1.15)
    H.equal(tree.animation, "chop_tall")
end)

H.test("Tree response: cancelled, failed, final and unsupported contacts leave the tree alone", function()
    for _, reason in ipairs({ "cancel", "miss", "sleep", "removed", "final", "unsupported" }) do
        local tree, anim = resource()
        local _, sg, worker = forester(tree)
        if reason == "cancel" then worker:CancelJob()
        elseif reason == "miss" then tree.x = 20
        elseif reason == "sleep" then tree.asleep = true
        elseif reason == "removed" then tree:Remove()
        elseif reason == "final" then tree.components.workable:SetWorkLeft(1)
        elseif reason == "unsupported" then tree.prefab = "non_native_tree" end
        if sg.wait then sg:Advance() end
        H.equal(anim.samples, 0)
        H.equal(tree._pc_tree_response, nil)
        H.equal(#tree.tasks, 0)
    end
end)

H.test("Tree response: non-foresters, presentation clients and non-impact cues cannot start a pulse", function()
    local tree, anim = resource()
    local pet, sg = forester(tree)
    local cue = { clip = "chop", id = "impact", frame = 15, target = tree }
    response.Impact(pet, cue)
    sg.statemem.hit, sg.statemem.applied = true, true
    TheWorld.ismastersim = false
    response.Impact(pet, cue)
    TheWorld.ismastersim = true
    cue.id = "windup"
    response.Impact(pet, cue)
    cue.id, cue.clip = "impact", "attack"
    response.Impact(pet, cue)
    cue.clip, pet.pal_species = "chop", { id = "rook" }
    response.Impact(pet, cue)
    H.equal(anim.samples, 0)
    H.equal(#tree.tasks, 0)
    H.equal(tree.components.workable:GetWorkLeft(), 15)
end)

H.test("Tree response: two foresters share a single baseline and cancelled callbacks cannot take it over", function()
    local tree, anim = resource(-1.2, .85)
    local first, sg = forester(tree)
    local nextPig, nextSg = forester(tree)
    -- Advance the shared world clock only once for these simultaneous hits.
    H.equal(sg.wait, nextSg.wait)
    sg:Advance()
    local firstPulse = assert(tree._pc_tree_response)
    local stale = firstPulse.task
    nextSg.currentstate.ontimeout(nextPig)
    local second = assert(tree._pc_tree_response)
    H.equal(second.actor, nextPig)
    H.equal(stale.cancelled, true)
    H.equal(first._pc_reacting_tree, nil)
    H.near(anim.sx, -1.2*1.065)
    H.near(anim.sy, .85*.91)
    stale.fn(tree)
    first:PushEvent("newstate")
    H.equal(tree._pc_tree_response, second)
    H.equal(second.step, 0)
    nextPig:PushEvent("newstate")
    H.equal(tree._pc_tree_response, nil)
    H.near(anim.sx, -1.2)
    H.near(anim.sy, .85)
    H.equal(tree.components.workable:GetWorkLeft(), 9)
end)

H.test("Tree response: sleep, removal, a competing swing or an expired timer restore sprite scale", function()
    for _, event in ipairs({ "entitysleep", "onremove", "newstate", "worked", "expiry", "actor_sleep", "actor_remove" }) do
        local tree, anim = resource()
        local pet, sg = forester(tree)
        sg:Advance()
        local task = tree._pc_tree_response.task
        if event == "actor_sleep" then pet:PushEvent("entitysleep")
        elseif event == "actor_remove" then pet:Remove()
        elseif event == "onremove" then tree:Remove()
        elseif event == "expiry" then S.advance(5) task.fn(tree)
        else tree:PushEvent(event) end
        H.equal(tree._pc_tree_response, nil)
        H.equal(pet._pc_reacting_tree, nil)
        H.equal(task.cancelled, true)
        H.near(anim.sx, 1)
        H.near(anim.sy, 1)
        H.equal(#tree.listeners.entitysleep, 0)
        H.equal(#tree.listeners.worked, 0)
    end
end)
