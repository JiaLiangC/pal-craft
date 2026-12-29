local H = require("harness")
local S = require("support")
local motion = require("palcraft/animations")
local growth = require("palcraft/pal_growth")
local frame = 1 / 30

-- Load the actual shared graph without altering other tests' DST globals.
local function noop() end
local function identity(v) return v end
local common = { AddFrozenStates = function(states)
    states[#states+1] = { name = "thaw", tags = { "busy", "thawing" }, events = { unfreeze = noop }, onexit = noop }
    states[#states+1] = { name = "frozen", tags = { "busy", "frozen" }, onenter = noop }
end, AddHitState = function(states)
    states[#states+1] = { name = "hit", tags = { "busy", "hit" }, onenter = noop }
end, AddDeathState = function(states)
    states[#states+1] = { name = "death", tags = { "busy", "dead" } }
end, AddSleepStates = function(states)
    for _, name in ipairs({ "sleep", "sleeping", "wake" }) do states[#states+1] = { name=name,tags={"busy"} } end
end }
local graph = setfenv(assert(loadfile("scripts/stategraphs/SGpc_grassgekko.lua")), {
    require = function(name) if name ~= "stategraphs/commonstates" then return require(name) end end,
    CommonStates = setmetatable(common, { __index = function() return noop end }),
    CommonHandlers = setmetatable({}, { __index = function() return noop end }),
    State = identity, EventHandler = function(name, fn) return { name = name, fn = fn } end,
    StateGraph = function(_, states, events)
        local result = {}
        for _, state in ipairs(states) do result[state.name] = state end
        for _, event in pairs(events) do result[event.name] = event.fn end
        return result
    end,
    FRAMES = frame, GetTime = function() return S.time end, math = math, table = table, ipairs = ipairs, type = type, RemovePhysicsColliders = noop,
})()

local function attach(pet)
    local sg, anim, move = { wakeups = 0, mem = {} }, pet.AnimState, pet.components.locomotor
    pet.sg, anim.rate = sg, 1
    pet.DropDeathLoot = noop
    function pet:ForceFacePoint(point, y, z) self.facing = z and Vector3(point, y, z) or point end
    function anim:PlayAnimation(name, loop)
        pet.animation, self.loop, self.at = name, loop, 0
    end
    function anim:PushAnimation(name, loop) self.next, self.repeat_next = name, loop end
    function anim:SetDeltaTimeMultiplier(rate) self.rate = rate end
    function anim:GetCurrentAnimationFrame() return self.at end
    function anim:SetFrame(n) self.at = n end
    function move:GetWalkSpeed() return self.walkspeed end
    function move:GetRunSpeed() return self.runspeed end
    function move:WantsToMoveForward() return self.moving end
    function move:WantsToRun() return self.running end
    function sg:HasStateTag(tag)
        if self.removed_tags and self.removed_tags[tag] then return false end
        if self.added_tags and self.added_tags[tag] then return true end
        for _, v in ipairs(self.currentstate.tags) do if v == tag then return true end end
        return false
    end
    function sg:RemoveStateTag(tag)
        self.removed_tags = self.removed_tags or {}
        self.removed_tags[tag] = true
    end
    function sg:AddStateTag(tag)
        self.added_tags = self.added_tags or {}
        self.added_tags[tag] = true
    end
    function sg:GoToState(name, data)
        if self.currentstate and self.currentstate.onexit then self.currentstate.onexit(pet, name) end
        self.laststate, self.currentstate, self.statemem, self.wait = self.currentstate, graph[name], {}, nil
        self.removed_tags, self.added_tags = nil, nil
        self.currentstate.onenter(pet, data)
    end
    function sg:SetTimeout(seconds)
        -- Native StateGraphWrangler:Sleep wakes on floor(now + ticks) + 1.
        self.wait = math.floor(seconds / frame) + 1
    end
    function sg:Advance(drift)
        local ticks = assert(self.wait)
        self.wait, self.wakeups = nil, self.wakeups + 1
        S.time = S.time + ticks * frame
        anim.at = anim.at + math.floor(ticks * anim.rate) + (drift or 0)
        self.currentstate.ontimeout(pet)
    end
    pet:ListenForEvent("pal_motion_cue", function(_, cue)
        for _, event in ipairs(sg.currentstate.events or {}) do
            if event.name == "pal_motion_cue" then event.fn(pet, cue) end
        end
    end)
    pet:ListenForEvent("pal_action_beat", graph.pal_action_beat)
    if not pet._pc_appearance then
        require("palcraft/appearance").Apply(pet, growth.State(pet) or {stage="stage1"})
    end
    sg:GoToState("idle")
    return sg
end

H.test("Motion: every species resolves its movement, attack and supported impact clips", function()
    local count = 0
    for _, def in pairs(require("palcraft/species").All) do
        count = count + 1
        local worker = { CargoCount = function() return 0 end }
        local pet = S.entity("buddy")
        pet.pal_species, pet.components.pal_worker = def, worker
        for _, state in ipairs({ "walk", "run" }) do
            local clip = motion.Clip(pet, state)
            H.equal(clip.frames > 0 and clip.speed > 0, true)
        end
        local attack = motion.Clip(pet, "attack")
        if def.can_fight then
            H.equal(attack.impact > 0 and attack.impact < attack.frames, true)
        else
            H.equal(motion.Action(pet, "attack"),"idle")
            H.equal(attack and attack.impact,nil)
        end
        for _, kind in ipairs({ "chop", "mine" }) do
            worker.job = { kind = kind }
            if def.work_roles[kind] then
                H.equal(motion.Resolve(pet, "work"), def.id=="pigman" and "atk" or kind)
                H.equal(motion.Clip(pet, kind).impact, def.id=="pigman" and 13 or 15)
            else
                H.equal(motion.Resolve(pet, "work"), motion.Name(pet, "work"))
            end
        end
    end
    H.equal(count, 27)
end)

H.test("Motion: Beefalo keeps its six-facing base and headpiece throughout a charge", function()
    local appearance = require("palcraft/appearance")
    for _, stop in ipairs({ "idle", "hit", "frozen", "death", "entitysleep", "freeze", "gotosleep", "onremove" }) do
        local pet = S.pet("beefalo", S.player())
        local sg = attach(pet)
        appearance.BeefaloBank(pet)
        for action, native in pairs({ idle="idle_loop",walk="walk_loop",run="run_loop",attack="atk",
            work="graze_loop",sleep_pre="sleep_pre",sleep_loop="sleep_loop",sleep_pst="sleep_pst",hit="hit",death="death" }) do
            H.equal(motion.Prepare(pet, action), native)
            H.equal(pet.bank, "beefalo") H.equal(pet.build, "beefalo_build") H.equal(pet.facings, 6)
            H.equal(next(pet.override_builds or {}), nil)
        end
        sg:GoToState("pal_cast", { skill="horn_intercept", release=function() return true end })
        local route = sg.statemem.route
        H.equal(route.action, "sig_charge") H.equal(route.source, "native") H.equal(route.level, "L1")
        H.equal(pet.animation, "atk_pre") H.equal(route.name, "atk")
        H.equal(pet.bank, "beefalo") H.equal(pet.build, "beefalo_build") H.equal(pet.facings, 6)
        H.equal(pet.overrides.beefalo_headbase.source, "pc_leaf")
        if graph[stop] then sg:GoToState(stop) else pet:PushEvent(stop) end
        H.equal(pet.bank, "beefalo") H.equal(pet.build, "beefalo_build") H.equal(pet.facings, 6)
        H.equal(pet._pc_native_skin, "pc_leaf")
        H.equal(pet.overrides.beefalo_headbase.source, "pc_leaf")
        H.equal(next(pet.override_builds or {}), nil)
    end
end)

H.test("Motion: bee spells, defense and healing never swap the native body or lose the crown", function()
    local appearance = require("palcraft/appearance")
    local pet = S.pet("bee", S.player())
    for _, case in ipairs({
        {{stage="stage1"}, "leaf"},
        {{stage="evolved", form="apiary_steward"}, "wax"},
        {{stage="evolved", form="holy_honey_healer", shiny=true}, "flower"},
        {{stage="evolved", form="holy_honey_healer", everstone=true}, "leaf"},
    }) do
        appearance.Apply(pet, case[1])
        for _, pose in ipairs({ {"cast","atk",15}, {"guard","evade",10}, {"support","idle"} }) do
            local route = motion.Route(pet, pose[1])
            H.equal(route.source, "native") H.equal(route.level, "L1")
            H.equal(route.contact, 12) H.equal(route.clock.frames, 24)
            H.equal(route.visual_contact, pose[3])
            H.equal(motion.Prepare(pet,pose[1],nil,route), pose[2])
            H.equal(pet.bank,"bee") H.equal(pet.build,"bee_build") H.equal(pet.facings,4)
            H.equal(pet.overrides.face.source,case[2])
            H.equal(motion.Prepare(pet,"hit"),"hit")
            H.equal(pet.overrides.face.source,case[2])
        end
        H.equal(motion.CastAction(pet.pal_species,case[1],"honey_aid","guard"), "support")
    end
end)

H.test("Motion: all hound skins retain four native facings through skills and interrupts", function()
    local appearance = require("palcraft/appearance")
    for _, id in ipairs({ "hound", "firehound", "icehound", "frostfirehound" }) do
        for _, state in ipairs({ {stage="cub"}, {stage="evolved"}, {stage="evolved",shiny=true},
            {stage="evolved",everstone=true} }) do
            local pet = S.pet(id, S.player())
            local sg = attach(pet)
            appearance.Apply(pet, state)
            local _, skin = appearance.HoundStyle(id, state)
            local parts = require("palcraft/companion_parts")[skin].parts
            local function checkHead()
                for _, slot in ipairs({"hound_upperjaw","hound_eye","hound_ear","hound_leg","hound_lowerjaw",
                    "hound_nose","hound_body","hound_maw","hound_tail","hound_tongue"}) do
                    local override = pet.overrides[slot]
                    H.equal(override and override.source,parts[slot])
                end
            end
            for action, clip in pairs({ idle="idle",walk="run_loop",run="run_loop",attack="atk",work="eat_loop",
                pick="eat_loop",haul="eat_loop",tend="eat_loop",cast="howl",guard="taunt" }) do
                H.equal(motion.Prepare(pet,action),clip)
                H.equal(pet.bank,"hound") H.equal(pet.facings,4)
                checkHead()
            end
            for _, skill in ipairs({ "pack_pounce", "flame_combo", "ice_shatter", "cold_breath" }) do
                sg:GoToState("pal_cast", {skill=skill,release=function() return true end})
                H.equal(pet.bank,"hound") H.equal(pet.facings,4)
                checkHead()
                H.equal(pet.animation=="jump" or pet.animation=="atk_pre" or pet.animation=="howl",true)
                for _, stop in ipairs({ "hit", "frozen", "death", "sleep" }) do
                    sg:GoToState(stop)
                    H.equal(pet.bank,"hound") checkHead()
                end
            end
        end
    end
end)

local function resource(kind, amount)
    local target = S.entity(kind == "chop" and "evergreen" or "rock1", 1)
    if kind == "chop" then
        target:AddTag("tree")
        target.components.growable = { stage = 3 }
    end
    target:AddComponent("workable")
    local tool = target.components.workable
    tool:SetWorkAction(kind == "chop" and ACTIONS.CHOP or ACTIONS.MINE)
    tool:SetWorkLeft(amount)
    return target, tool
end

local function workerAt(id, kind, amount)
    local player = S.player()
    local pet = S.pet(id, player)
    local worker, sg = pet.components.pal_worker, attach(pet)
    local target, tool = resource(kind, amount)
    assert(worker:Assign({ kind = kind, target = target, field = true }))
    return worker, sg, target, tool
end

H.test("Motion: walk/run carry the foot phase; stopping restores rate without an update loop", function()
    local pet = S.pet("pigman", S.player())
    local sg, anim, move = attach(pet), pet.AnimState, pet.components.locomotor
    local tasks = #pet.tasks
    move.moving, move.walkspeed = true, 4
    graph.locomote(pet)
    H.equal(pet.animation, "walk_pre")
    H.equal(anim.next, "walk_loop")
    anim:PlayAnimation(anim.next,true)
    H.near(anim.rate, 1.5)
    anim.at = math.floor(motion.Clip(pet, "walk").frames * .5)
    local nextFrame = math.floor(anim.at * motion.Clip(pet, "run").frames / motion.Clip(pet, "walk").frames)
    move.running, move.runspeed = true, .1
    graph.locomote(pet)
    H.equal(pet.animation, "run_loop")
    H.equal(anim.at, nextFrame)
    H.near(anim.rate, .75)
    move.moving = false
    graph.locomote(pet)
    H.equal(pet.animation, "run_pst")
    H.equal(anim.next,"idle_loop")
    H.equal(anim.rate, 1)
    H.equal(sg.wait >= 18*30 and sg.wait <= 30*30+1, true)
    for _, name in ipairs({ "idle", "attack", "pal_cast" }) do H.equal(graph[name].onupdate, nil) end
    for _, name in ipairs({ "walk", "work", "run" }) do H.equal(type(graph[name].onupdate),"function") end
    H.equal(#pet.tasks, tasks)
end)

H.test("Motion: painted penguin keeps its shipped one-shot slide bridges", function()
    local pet = S.pet("penguin", S.player())
    local sg, anim, move = attach(pet), pet.AnimState, pet.components.locomotor
    function anim:PushAnimation(name, loop) self.next, self.repeat_next = name, loop end
    move.moving, move.running, move.runspeed = true,true,6
    graph.locomote(pet)
    H.equal(pet.animation, "slide_in")
    H.equal(anim.next, "run")
    H.equal(anim.repeat_next, true)
    anim:PlayAnimation(anim.next,true)
    move.moving = false
    graph.locomote(pet)
    H.equal(pet.animation,"slide_out")
    H.equal(anim.next,"idle")
    H.equal(sg.wait >= 18*30 and sg.wait <= 30*30+1, true)
end)

H.test("Motion: a removed rod or revoked fish bin cancels a pending hook", function()
    for _,case in ipairs({"catch","revoked","removed","hit"}) do
        S.reset()
        local owner = S.player()
        local terminal, base = S.base(owner,3)
        local bin = S.box(owner,base,"fish_box",2)
        local pet, pond = S.pet("otter",owner), S.entity("pond",1)
        local worker, sg = pet.components.pal_worker, attach(pet)
        worker.base = terminal
        local rod = S.item("fishingrod",false)
        local durability = 5
        rod.components.fishingrod = {}
        rod.components.finiteuses = {
            GetUses = function() return durability end,
            Use = function(_,n) durability = durability-n end,
        }
        pond.components.fishable = {
            fishleft=2, HookFish=function() return S.item("pondfish",false) end,
        }
        assert(pet.components.inventory:GiveItem(rod))
        base:Scan()
        assert(worker:Assign({kind="fish",target=pond,field=true}))
        assert(worker:Step(.5))
        H.equal(pet.animation,"fish_wait")
        H.equal(durability,5)
        sg:Advance()
        H.equal(pet.animation,"fish")
        if case=="removed" then pet.components.inventory:RemoveItem(rod)
        elseif case=="revoked" then bin.components.pal_storage_owner.auto=false
        elseif case=="hit" then sg:GoToState("hit") end
        if sg.wait then sg:Advance() end
        local n = case=="catch" and 1 or 0
        H.equal(durability,5-n)
        H.equal(pond.components.fishable.fishleft,2-n)
        H.equal(worker:Cargo()~=nil,n==1)
    end
end)

H.test("Motion: interrupted clips restore only their own local rate; thaw keeps native cleanup", function()
    local worker, sg = workerAt("pigman", "chop", 12)
    local pet, anim = worker.inst, worker.inst.AnimState
    function anim:GetDeltaTimeMultiplier() return self.rate end
    anim.rate = .85
    worker:Step(.5)
    H.equal(pet.animation,"atk")
    H.equal(anim.rate ~= .85, true)
    worker:CancelJob()
    H.near(anim.rate, .85)
    sg:GoToState("attack")
    local shown, clock = motion.Clip(pet,"attack"), motion.Timing(pet,"attack")
    H.near(anim.rate, shown.impact / clock.impact)
    sg:GoToState("idle")
    H.near(anim.rate, .85)
    sg:GoToState("attack")
    anim.rate = .6
    sg:GoToState("idle")
    H.near(anim.rate, .6)
    pet.SoundEmitter = { PlaySound = noop }
    pet.components.freezable = { IsFrozen = function() return true end }
    sg:GoToState("thaw")
    H.equal(pet.animation, "frozen_loop_pst")
    H.equal(graph.thaw.events.unfreeze, noop)
    H.equal(graph.thaw.onexit, noop)
end)

H.test("Motion: native pig headpiece never follows the loose-hat hit and corpse tracks", function()
    local outfit = require("palcraft/companion_outfit")
    local anim = {}
    function anim:Hide(layer) H.equal(layer,"HAT") self.visible=false end
    function anim:Show(layer) H.equal(layer,"HAT") self.visible=true end
    function anim:IsCurrentAnimation(name) return self.name==name end
    for _,clip in ipairs({"hit","death","corpse","corpse_hit"}) do
        local hidden = outfit.PigHeadpiece(anim,clip)
        H.equal(anim.visible,false)
        anim.name = "idle_loop"
        hidden = outfit.PigHeadpiece(anim,nil,hidden)
        H.equal(anim.visible,true)
        anim.name = clip
        outfit.PigHeadpiece(anim,nil,hidden)
        H.equal(anim.visible,false)
    end
end)

H.test("Motion: five empty-handed work cycles keep native contact and one final reward", function()
    local worker, sg, target, tool = workerAt("pigman", "chop", 15)
    local pet, hits, rewards = worker.inst, 0, 0
    local tasks, original = #pet.tasks, tool.WorkedBy
    function tool:WorkedBy(actor, amount)
        H.equal(actor.AnimState:GetCurrentAnimationFrame(), 13)
        H.equal(actor.animation, "atk")
        H.equal(actor.build,"pig_build")
        H.equal(actor.overrides.swap_object, nil)
        H.equal(actor.overrides.swap_hat.source,"pc_ear_knot")
        H.equal(actor.bank,"pigman")
        H.equal(actor.facings,4)
        hits = hits + 1
        original(self, actor, amount)
    end
    pet:ListenForEvent("pal_work_completed", function() rewards = rewards + 1 end)
    target.x = 2
    worker:Step(.5)
    H.equal(sg.currentstate.name, "idle")
    H.equal(pet.components.locomotor.destination.x, 2)
    H.near(pet.components.locomotor.arrive_dist, 1.4)
    target.x = 1.25
    worker:Step(.5)
    local period = math.floor(60 / growth.WorkSpeed(growth.GetStats(pet, "chop")) + .5) * frame
    for i = 1, 5 do
        H.equal(pet.facing.x, target.x)
        H.equal(pet.animation,"atk")
        H.equal(pet.facings,4)
        H.equal(sg.statemem.route.source,"native")
        H.equal(sg.statemem.route.level,"L1")
        H.equal(pet.AnimState.loop, false)
        local mem = sg.statemem
        worker:Step(100)
        H.equal(sg.statemem, mem)
        H.equal(hits, i - 1)
        sg:Advance(i % 3 - 1)
        H.equal(hits, i)
        H.equal(worker:SwingImpact(mem), false)
        H.equal(rewards, i == 5 and 1 or 0)
        H.equal(pet.animation, "atk")
        sg:Advance()
        H.equal(pet.animation, i == 5 and "idle_loop" or "atk")
        H.equal(pet.facings,4)
        H.equal(pet._pc_insert,nil)
        H.near(S.time, i * period)
    end
    H.equal(sg.wakeups, 10)
    H.equal(sg.currentstate.name, "idle")
    H.equal(tool:GetWorkLeft(), 0)
    H.equal(worker.job, nil)
    H.equal(#pet.tasks, tasks)
end)

H.test("Motion: Pigman roles use the native body and never attach production props", function()
    local pet = S.pet("pigman", S.player())
    local appearance = require("palcraft/appearance")
    local cases = {
        {{stage="stage1"},"pc_pigman_skin"},
        {{stage="evolved",form="forest_foreman"},"pc_pigman_forest_foreman_skin"},
        {{stage="ascended",ascended_from="forest_foreman",shiny=true},"pc_pigman_forest_foreman_skin"},
        {{stage="evolved",form="moon_pig"},"pc_pigman_moon_pig_skin",true},
        {{stage="evolved",form="moon_pig",everstone=true},"pc_pigman_skin"},
        {{stage="stage1",shiny=true},"pc_pigman_shiny_skin"},
    }
    for _, case in ipairs(cases) do
        appearance.Apply(pet,case[1])
        local moon = case[3]
        for _, action in ipairs({"idle", "walk", "run", "attack", "chop", "work_chant", "timber_combo", "replant"}) do
            local route = motion.Route(pet,action)
            H.equal(route.build,case[2])
            H.equal(route.bank,"pigman")
            H.equal(route.source,"native")
            H.equal(route.insert,nil)
            H.equal(route.fallback,nil)
            if route.action == "chop" then
                H.equal(route.level,"L1")
                H.equal(route.name,moon and "were_atk" or "atk")
                H.equal(route.contact,moon and 17 or 13)
                H.equal(route.target,"work")
            elseif action == "replant" then
                H.equal(route.name,moon and "were_atk" or "pig_pickup")
            else
                H.equal(route.level,"L0")
            end
            motion.Prepare(pet,action,nil,route)
            H.equal(pet.build,moon and "werepig_build" or "pig_build")
            H.equal(pet.overrides.swap_hat.source,moon and "pc_lunar_crest" or
                case[2]=="pc_pigman_forest_foreman_skin" and "pc_foreman_mane" or "pc_ear_knot")
            H.equal(pet.overrides.swap_object,nil)
            H.equal(pet.overrides.pig_belt,nil)
            H.equal(pet.layers.ARM_normal,true)
            H.equal(pet.layers.ARM_carry_up,false)
            H.equal(pet.facings,4)
        end
    end
end)

H.test("Motion: changing appearance before work contact withdraws the old swing", function()
    for _, state in ipairs({ {stage="evolved",form="forest_foreman"}, {stage="stage1",gear="pc_large_pack"} }) do
        local worker, sg, _, tool = workerAt("pigman","chop",12)
        local pet = worker.inst
        worker:Step(.5)
        local mem = sg.statemem
        H.equal(pet.animation,"atk")
        require("palcraft/appearance").Apply(pet,state)
        H.equal(sg.currentstate.name,"idle")
        H.equal(pet.overrides.swap_object,nil)
        H.equal(pet.facings,4)
        H.equal(pet.animation,"idle_loop")
        H.equal(pet.build,"pig_build")
        H.equal(pet.overrides.swap_hat.source,state.form=="forest_foreman" and "pc_foreman_mane" or "pc_ear_knot")
        H.equal(mem.apply,nil)
        H.equal(worker:SwingImpact(mem),false)
        H.equal(tool:GetWorkLeft(),12)
    end
end)

H.test("Motion: mine resolves once at contact, retaining the existing one-hit order", function()
    for _, id in ipairs({ "rocky", "mole" }) do
        local worker, sg, target, tool = workerAt(id, "mine", 10)
        worker:Step(.5)
        H.equal(worker.inst.animation, "mine")
        H.equal(worker.inst.facing.x, target.x)
        H.equal(tool:GetWorkLeft(), 10)
        sg:Advance(-1)
        H.equal(worker.inst.AnimState.at, 15)
        H.equal(tool:GetWorkLeft(), 10 - worker:Level("mine"))
        sg:Advance()
        H.equal(tool:GetWorkLeft(), 10 - worker:Level("mine"))
        H.equal(worker.job, nil)
        H.equal(sg.currentstate.name, "idle")
        H.equal(sg.wait > 0, true)
    end
end)

H.test("Motion: rock smash and equipment change exact work ticks, not half-second buckets", function()
    local worker, sg = workerAt("rocky", "mine", 30)
    local genes = worker.inst.components.pal_genetics
    local function speed(skills, gear)
        genes.skills, genes.gear = skills, gear
        local value = growth.WorkSpeed(growth.GetStats(worker.inst, "mine"))
        worker:Step(.5)
        local ticks = sg.statemem.ticks
        H.equal(ticks, math.floor(60 / value + .5))
        sg:GoToState("idle")
        return value, ticks
    end
    local bare, plain = speed({})
    local boosted, faster = speed({ "rock_smash" })
    local geared, quickest = speed({ "rock_smash" }, "pc_work_gear")
    H.near(boosted, bare * 1.2)
    H.near(geared, boosted * 1.2)
    H.equal(plain > faster and faster > quickest, true)
end)

local castFixture = { frames = 24, impact = 12, markers = {
    { frame = 6, id = "windup" }, { frame = 12, id = "spark" },
    { frame = 12, id = "impact" }, { frame = 12, id = "impact" },
    { frame = 12, id = "ring" }, { frame = 18, id = "recover" },
} }

local function startCast(pet, data, clip)
    local catalog = require("palcraft/motion_catalog")[pet.pal_species.id]
    data.clip = "fixture"
    catalog.fixture = clip or castFixture
    local ok, why = pcall(pet.sg.GoToState, pet.sg, "pal_cast", data)
    catalog.fixture = nil
    assert(ok, why)
end

H.test("Motion: accelerated cast releases once before simultaneous feedback and uses sparse wakeups", function()
    local pet, target = S.pet("pigman", S.player()), S.entity("spider", 1.5)
    local sg, events, tasks = attach(pet), {}, #pet.tasks
    local data = { target = target, skill = "mock_skill", rate = 2 }
    data.release = function(actor, request)
        H.equal(actor, pet)
        H.equal(request, data)
        H.equal(actor.AnimState.at, 12)
        events[#events+1] = "release"
        graph.pal_cast.ontimeout(actor)
        return true
    end
    pet:ListenForEvent("pal_motion_cue", function(_, cue)
        H.equal(cue.target, target)
        H.equal(cue.clip, data.clip)
        H.equal(cue.skill, data.skill)
        H.equal(pet.AnimState.at, cue.frame)
        events[#events+1] = cue.id
    end)
    startCast(pet, data)
    H.equal(pet.facing.x, target.x)
    H.equal(sg:HasStateTag("caninterrupt"), true)
    H.equal(pet.AnimState.rate, 2)
    for _ = 1, 4 do
        H.equal(sg.wait, 3)
        sg:Advance(-1)
    end
    H.equal(table.concat(events, ","), "lockon,windup,release,impact,spark,ring,recover")
    H.equal(sg.currentstate.name, "idle")
    H.equal(pet.AnimState.rate, 1)
    H.equal(#pet.tasks, tasks)
    H.near(S.time, .4)
end)

H.test("Motion: rejected or interrupted casts cannot release late or issue success cues", function()
    for _, reason in ipairs({ "hit", "death", "frozen", "asleep", "expired", "removed", "reject" }) do
        local pet, target = S.pet("pigman", S.player()), S.entity("spider", 1)
        local sg, releases, events = attach(pet), 0, {}
        pet:ListenForEvent("pal_motion_cue", function(_, cue) events[#events+1] = cue.id end)
        startCast(pet, { target = target, rate = .75, release = function()
            releases = releases + 1
            return false
        end })
        sg:Advance()
        if reason == "hit" or reason == "death" or reason == "frozen" then sg:GoToState(reason)
        elseif reason == "asleep" then pet.asleep = true
        elseif reason == "expired" then S.time = S.time + 4
        elseif reason == "removed" then target:Remove() end
        if sg.wait then sg:Advance() end
        if sg.wait then sg:Advance() end
        H.equal(releases, reason == "reject" and 1 or 0)
        H.equal(table.concat(events, ","), "lockon,windup")
        H.equal(pet.AnimState.rate, 1)
        if sg.currentstate.name == "idle" then
            H.equal(sg.statemem.schedule, nil)
            H.equal(sg.wait > 0, true)
        else H.equal(sg.wait, nil) end
    end
end)

H.test("Motion: a transition inside release or a same-frame cue cancels the remaining markers", function()
    for _, stop in ipairs({ "release", "spark" }) do
        local pet = S.pet("pigman", S.player())
        local sg, events = attach(pet), {}
        local function record(id)
            events[#events+1] = id
            if id == stop then sg:GoToState("hit") end
        end
        pet:ListenForEvent("pal_motion_cue", function(_, cue) record(cue.id) end)
        startCast(pet, { release = function() record("release") return true end },
            { frames = 24, markers = castFixture.markers })
        sg:Advance()
        sg:Advance()
        H.equal(table.concat(events, ","), stop == "release" and "lockon,windup,release" or "lockon,windup,release,impact,spark")
        H.equal(sg.currentstate.name, "hit")
        H.equal(sg.wait, nil)
    end
end)

H.test("Motion: interrupted, superseded, sleeping or invalid swings cannot spend work", function()
    for _, interrupt in ipairs({
        function(w) w:CancelJob() end,
        function(w) w:SetStandby(true) end,
        function(w) w:Assign({ kind = "chop", target = resource("chop", 3), field = true }) end,
        function(w) w.plan = { role = "haul" } end,
        function(w) w.inst.components.pal_genetics.career.mode = "combat" end,
        function(w) w.inst.components.combat.target = S.entity("enemy") end,
        function(w) w.inst.sg:GoToState("idle") end,
        function(w) w.inst:OnEntitySleep() end,
        function(w) w.inst.asleep = true end,
        function() S.time = S.time + 10 end,
        function(w) w.virtual = true end,
        function(w) w.inst.x = 10 end,
        function(w) w.job.target:Remove() end,
        function(w) w.job.target.asleep = true end,
        function(w) w.job.target.components.workable = resource("chop", 3).components.workable end,
        function(w) w.job.target:AddTag("stump") end,
        function(w) w.job.target.components.workable:SetWorkAction(ACTIONS.MINE) end,
        function(w) w.inst.animation = "hit" end,
    }) do
        local worker, sg, _, tool = workerAt("pigman", "chop", 12)
        worker:Step(.5)
        H.equal(worker.inst.animation,"atk")
        local mem = sg.statemem
        interrupt(worker)
        if sg.wait and sg.statemem==mem then sg:Advance() end
        H.equal(worker:SwingImpact(mem), false)
        H.equal(tool:GetWorkLeft(), 12)
        H.equal(worker.inst._pc_insert,nil)
        H.equal(worker.inst.facings,4)
        if sg.currentstate.name == "idle" then H.equal(sg.wait > 0, true)
        else H.equal(sg.wait, nil) end
    end
end)

H.test("Motion: base work checks the reservation, role changes during recovery, and resumes close to the tree", function()
    for _, interrupt in ipairs({ "windup", "recovery", "reassign" }) do
        local player = S.player()
        local baseinst, base = S.base(player)
        base.replant = false
        local pet = S.pet("pigman", player)
        local worker, sg = pet.components.pal_worker, attach(pet)
        local target, tool = resource("chop", 12)
        worker.base, worker.followonly, worker.plan = baseinst, false, { role = "chop" }
        assert(base:Reserve(target, pet))
        assert(worker:Assign({ kind = "chop", target = target }))
        target.x = 2.75
        sg:GoToState("work")
        H.equal(sg.currentstate.name, "idle")
        H.equal(sg.wait > 0, true)
        target.x = 1.2
        worker:Step(.5)
        if interrupt == "windup" then base:ReleaseTarget(target, pet) end
        sg:Advance()
        if interrupt ~= "windup" then
            H.equal(pet.animation,"atk")
            if interrupt == "recovery" then base:ReleaseTarget(target, pet)
            else worker.plan.role = "haul" end
            sg:Advance()
            H.equal(pet.animation,"idle_loop")
        end
        H.equal(tool:GetWorkLeft(), interrupt == "windup" and 12 or 9)
        H.equal(sg.currentstate.name, "idle")
        H.equal(worker.job, nil)
    end
end)

H.test("Motion: attack uses its species contact frame and never hits a replacement target", function()
    local player = S.player()
    for _, id in ipairs({ "pigman", "hound" }) do
        local pet, target = S.pet(id, player), S.entity("spider", 1)
        pet.components.pal_companion:Bind(player)
        pet.components.pal_genetics.career.mode = "combat"
        target:AddComponent("health")
        target:AddComponent("combat")
        local sg, combat, clip, hits = attach(pet), pet.components.combat, motion.Clip(pet, "attack"), 0
        local clock = motion.Timing(pet,"attack")
        function combat:DoAttack(victim)
            H.equal(victim, target)
            H.equal(pet.AnimState.at, clip.impact-(clip.preframes or 0))
            hits = hits + 1
        end
        combat.target = target
        graph.doattack(pet)
        local anticipation = math.max(1,math.floor(clock.impact*.35))
        H.equal(sg.wait, anticipation)
        H.equal(pet.facing.x, target.x)
        sg:Advance()
        H.equal(hits, 0)
        H.equal(sg.wait, clock.impact - anticipation)
        sg:Advance(1)
        H.equal(hits, 1)
        local recovery = math.min(clock.frames-1,math.max(clock.impact+1,math.floor(clock.frames*.75)))
        H.equal(sg.wait, recovery - clock.impact)
        sg:Advance()
        H.equal(sg.statemem.recovering, true)
        H.equal(sg:HasStateTag("busy"), false)
        H.equal(sg:HasStateTag("attack"), false)
        H.equal(sg.wait, clock.frames - recovery)
        sg:Advance()
        graph.doattack(pet)
        combat.target = nil
        for _ = 1, 4 do if sg.currentstate.name == "attack" then sg:Advance() end end
        H.equal(hits, 1)
        H.equal(sg.currentstate.name, "idle")
    end
end)

H.test("Motion: simulation without a timed graph retains direct progress", function()
    local worker, _, _, tool = workerAt("pigman", "chop", 12)
    worker.inst.sg = nil
    worker:Step(10)
    H.equal(tool:GetWorkLeft(), 9)
end)

H.test("Motion: freight replaces a stale follow destination once and takes over the final waypoint", function()
    local player = S.player()
    local terminal, base = S.base(player, 3)
    local box, pet = S.box(player, base, "treasurechest", 216, 153), S.pet("beefalo", player)
    local worker, move = pet.components.pal_worker, pet.components.locomotor
    attach(pet)
    pet.x, pet.z, worker.base = 204, 153, terminal
    assert(pet.components.inventory:GiveItem(S.item("log", 12)))
    local function destination(x, z)
        return { GetPoint = function() return x, 0, z end }
    end
    local calls = 0
    function move:GoToPoint(point)
        calls = calls + 1
        self.dest = destination(point.x, point.z)
    end
    move.dest = destination(210, 142)
    assert(worker:Assign({ kind = "deliver", target = box, field = true }))
    worker:Step(.5)
    local x, _, z = move.dest:GetPoint()
    H.equal(x, 216)
    H.equal(z, 153)
    worker:Step(.5)
    H.equal(calls, 1)
    local job = worker.job
    job.alife_path, job.alife_index, job.alife_direction = { { x = 210, z = 153 } }, 1, 1
    worker:Step(.5)
    H.equal(calls, 2)
    pet.x = 210
    worker:Step(.5)
    H.equal(calls, 3)
    H.equal(job.alife_path, nil)
    box.x = 216.1
    worker:Step(.5)
    H.equal(calls, 3)
    box.x = 217
    worker:Step(.5)
    H.equal(calls, 4)
    H.equal(worker:CargoCount(), 12)
end)

local function untilContact(sg)
    if sg.statemem.preparing then sg:Advance() end
    H.equal(sg.currentstate.name, "work")
    H.equal(sg.statemem.hit, nil)
end

H.test("Motion: timed pick, farm and freight orders settle only at their contact frame", function()
    for _, case in ipairs({
        { "grassgekko", "plant", "dig" }, { "grassgekko", "water", "tend" },
        { "bunnyman", "tend", "tend" }, { "otter", "harvest", "pick" }, { "rabbit", "gather", "pick" },
        { "beefalo", "haul", "haul" }, { "beefalo", "deliver", "haul" }, { "crow", "haul", "work" },
        { "pigman", "haul", "pick", 13 }, { "pigman", "deliver", "pick", 13 },
    }) do
        S.reset()
        local id, kind, clip, contact = unpack(case)
        local player = S.player()
        local terminal, base = S.base(player, 3)
        local box, pet = S.box(player, base, "treasurechest", 1), S.pet(id, player)
        local worker, sg = pet.components.pal_worker, attach(pet)
        worker.base = terminal
        local completed, acted, target = 0, 0
        local function apply()
            H.equal(pet.animation, motion.Name(pet, clip))
            H.equal(pet.AnimState.at, contact or 15)
            acted = acted + 1
            return true
        end
        S.tilled["1:0"] = true
        if kind == "plant" then
            target = S.entity("farm_soil", 1)
            local seed = S.item("seeds", false)
            seed.components.farmplantable = { Plant = apply }
            assert(box.components.container:GiveItem(seed))
        elseif kind == "haul" then
            target = S.item("log", 3)
            target.x = 1
            pet:ListenForEvent("itemget", apply)
        elseif kind == "deliver" then
            assert(pet.components.inventory:GiveItem(S.item("log", 3)))
            target = box
            box:ListenForEvent("itemget", apply)
        else
            target = S.entity(kind == "gather" and "berrybush" or "farm_plant_carrot", 1)
            if kind ~= "gather" then target:AddTag("farm_plant") end
            if kind == "harvest" then target.asleep = true end
            if kind == "water" then TheWorld.components.farming_manager = { AddSoilMoistureAtPoint = apply }
            elseif kind == "tend" then
                target:AddTag("tendable_farmplant")
                target.components.farmplanttendable = { TendTo = apply }
            else target.components.pickable = { CanBePicked = function() return true end, Pick = apply } end
        end
        pet:ListenForEvent("pal_work_completed", function(_, data)
            H.equal(data.kind, kind)
            completed = completed + 1
        end)
        assert(worker:Assign({ kind = kind, target = target, field = true }))
        worker:Step(.5)
        untilContact(sg)
        H.equal(pet.animation, motion.Name(pet, clip))
        worker:Step(100)
        H.equal(acted, 0)
        sg:Advance()
        H.equal(acted, 1)
        H.equal(completed, 1)
        H.equal(worker.job, nil)
        H.equal(pet.events.pal_motion_cue.id, "impact")
        sg:Advance()
        H.equal(sg.currentstate.name, "idle")
        H.equal(acted, 1)
    end
end)

H.test("Motion: a garden point revalidates the flower bed, supplies and owner before one payment", function()
    for _, action in ipairs({ "plant", "missing", "occupied", "handoff", "cancel" }) do
        S.reset()
        local garden, items = require("palcraft/gardening"), require("palcraft/items")
        local player = S.player()
        local pet = S.pet("butterfly", player, 20)
        local inv, worker, sg = player.components.inventory, pet.components.pal_worker, attach(pet)
        local seeds, petals = S.item("seeds", 2), S.item("petals", 2)
        inv:GiveItem(seeds)
        inv:GiveItem(petals)
        local spawn, planted = SpawnPrefab, 0
        SpawnPrefab = function(name)
            if name ~= "planted_flower" then return spawn(name) end
            H.equal(pet.animation, "dig")
            H.equal(pet.AnimState.at, 15)
            planted = planted + 1
            local flower = S.entity("flower")
            flower:AddTag("flower")
            flower:AddComponent("pickable")
            return flower
        end
        assert(garden.Start(player, pet, { kind = "single", flower = "wild", x = 2, z = 0 }))
        local job = worker.quick
        local point = job.points[job.cursor]
        pet.Transform:SetPosition(point.x, 0, point.z)
        garden.Step(pet, .5)
        untilContact(sg)
        garden.Step(pet, 100)
        H.equal(items.Count(inv, "seeds"), 2)
        H.equal(planted, 0)
        local mem = sg.statemem
        if action == "missing" then inv:RemoveItem(petals)
        elseif action == "occupied" then S.entity("flower", point.x, point.z):AddTag("flower")
        elseif action == "handoff" then player.components.pal_garden.job = nil
        elseif action == "cancel" then worker.quick = nil end
        sg:Advance()
        H.equal(garden.Impact(pet, mem), false)
        local count = action == "plant" and 1 or 0
        H.equal(planted, count)
        H.equal(items.Count(inv, "seeds"), 2 - count)
        H.equal(items.Count(inv, "petals"), action == "missing" and 0 or 2 - count)
        H.equal(pet.components.pal_genetics.career.garden.used, count)
        if sg.wait then sg:Advance() end
        H.equal(sg.currentstate.name, "idle")
        SpawnPrefab = spawn
    end
end)

H.test("Motion: freight follows real stacks without posing as equipment or polling", function()
    local slots, alife = require("palcraft/motion_slots"), require("palcraft/pal_alife")
    local pet = S.pet("beefalo", S.player())
    pet:AddComponent("container")
    slots.Init(pet)
    pet.RefreshPalGear = slots.RefreshGear
    local worker, inv, pack = pet.components.pal_worker, pet.components.inventory, pet.components.container
    local tasks = #pet.tasks
    worker.work_tool = S.item("fishingrod", false)
    assert(inv:GiveItem(worker.work_tool))
    assert(pack:GiveItem(S.item("goldnugget", 20)))
    alife.DisplayCargo(pet, true)
    H.equal(worker:CargoCount(), 0)
    H.equal(pet._pc_cargo_layer, nil)
    local log = S.item("log", 1)
    assert(worker:Pickup(log))
    H.equal(pet._pc_cargo_layer, "slot_cargo_half")
    H.equal(pet.layers.SADDLE, true)
    H.equal(pet.overrides.swap_saddle.source, "pc_parcel_half")
    H.equal(pet.layers.slot_cargo, nil)
    H.equal(pet.layers.slot_cargo_half, nil)
    H.equal(pet._pal_gear:value(), "")
    local changes = pet.layer_changes
    log.components.stackable:SetStackSize(11)
    alife.DisplayCargo(pet, false)
    H.equal(pet.layer_changes, changes)
    log.components.stackable:SetStackSize(12)
    H.equal(pet._pc_cargo_layer, "slot_cargo")
    H.equal(pet.layers.SADDLE, true)
    H.equal(pet.overrides.swap_saddle.source, "pc_parcel_full")
    pet._pal_gear:set("pc_lunar_saddle")
    pet:RefreshPalGear()
    H.equal(pet.overrides.slot_pack, nil)
    H.equal(pet.overrides.swap_saddle.source, "pc_parcel_full")
    local split = log.components.stackable:Get(1)
    H.equal(pet._pc_cargo_layer, "slot_cargo_half")
    log.components.stackable:Put(split)
    H.equal(pet._pc_cargo_layer, "slot_cargo")
    slots.ApplyAppearance(pet, { stage = "evolved", form = "caravan_leader", shiny = true })
    H.equal(pet.build, "beefalo_build")
    H.equal(pet._pc_native_skin, "pc_gilt")
    H.equal(pet.overrides.beefalo_headbase.source, "pc_trail")
    H.equal(pet.overrides.beefalo_antler.source, "pc_gilt")
    H.equal(pet.overrides.slot_pack,nil)
    H.equal(pet.layers.SADDLE, true)
    H.equal(motion.Prepare(pet, "sig_charge"), "atk")
    H.equal(pet.build, "beefalo_build")
    H.equal(next(pet.override_builds or {}), nil)
    H.equal(pet._pc_cargo_layer, "slot_cargo")
    H.equal(pet.layers.SADDLE, true)
    H.equal(pet.overrides.swap_saddle.source, "pc_full")
    motion.Restore(pet)
    H.equal(pet.overrides.swap_saddle.source, "pc_full")
    H.equal(pet.overrides.swap_saddle.bank, "beefalo")
    slots.ApplyAppearance(pet, { stage = "evolved", form = "iron_horn_guard" })
    H.equal(pet.overrides.swap_saddle.source, "pc_plate_full")
    H.equal(pet._pc_cargo_layer, "slot_cargo")
    log.components.stackable:SetStackSize(11)
    H.equal(pet.overrides.swap_saddle.source, "pc_plate_half")
    require("palcraft/items").Drop(log, pet)
    H.equal(worker:Cargo(), nil)
    H.equal(pet._pc_cargo_layer, nil)
    H.equal(pet._pc_native_cargo, "pc_plate")
    H.equal(pet.overrides.beefalo_headbase.source, "pc_visor")
    H.equal(pet.overrides.beefalo_beard.source, "pc_beard")
    H.equal(pet.overrides.swap_saddle.source, "pc_plate")
    H.equal(pet.layers.SADDLE, true)
    slots.ApplyAppearance(pet, { stage = "evolved", form = "caravan_leader" })
    H.equal(pet.overrides.beefalo_beard, nil)
    H.equal(pet._pc_native_cargo, "pc_empty")
    H.equal(pet.layers.SADDLE, true)
    H.equal(pet.overrides.swap_saddle.source, "pc_empty")
    slots.ApplyAppearance(pet, { stage = "stage1" })
    H.equal(pet._pc_native_cargo, nil)
    H.equal(pet.layers.SADDLE, false)
    H.equal(pet.overrides.swap_saddle, nil)
    H.equal(pet.overrides.slot_pack,nil)
    H.equal(pet._pal_gear:value(), "pc_lunar_saddle")
    H.equal(#log.listeners.stacksizechange, 0)
    H.equal(#pet.tasks, tasks)
end)

H.test("Motion: loaded relay parcels regain their saved owner and unload from the pack", function()
    local player = S.player()
    local terminal, base = S.base(player, 3)
    local box, pet = S.box(player, base), S.pet("beefalo", false)
    pet:AddComponent("container")
    local worker, parcel = pet.components.pal_worker, S.item("log", 12)
    assert(pet.components.container:GiveItem(parcel))
    H.equal(worker:CargoCount(), 0)
    worker:OnLoad({ version = 4, base_id = base.id, route_cargo = parcel.GUID,
        plan = { role = "haul", destination = require("palcraft/logistics").ID(box) } })
    worker:LoadPostPass({ [parcel.GUID] = { entity = parcel } })
    local saved = S.data(player.userid, "beefalo")
    assert(pet.components.pal_companion:ApplyRecord(saved))
    H.equal(worker.base, terminal)
    H.equal(parcel._alife_route, saved.id)
    H.equal(worker:CargoCount(), 12)
    H.equal(pet._pc_cargo_layer, "slot_cargo")
    H.equal(worker:Unload(base, box), 12)
    H.equal(worker:CargoCount(), 0)
    H.equal(pet._pc_cargo_layer, nil)
    H.equal(require("palcraft/items").Count(box.components.container, "log"), 12)
end)

H.test("Motion: missing cargo refs are harmless and removed workers stop watching stack changes", function()
    local pet = S.pet("beefalo", S.player())
    local worker, item = pet.components.pal_worker, S.item("log", 12)
    require("palcraft/motion_slots").BindCargo(pet)
    assert(pet.components.inventory:GiveItem(item))
    H.equal(#item.listeners.stacksizechange, 1)
    worker:OnRemoveFromEntity()
    H.equal(#item.listeners.stacksizechange, 0)
    item.components.stackable:SetStackSize(2)
    H.equal(pet._pc_cargo_layer, nil)
    local empty = S.pet("beefalo", S.player("second"))
    empty.components.inventory = nil
    local unloaded = empty.components.pal_worker
    local saved = unloaded:OnSave()
    saved.route_cargo = -1
    unloaded:OnLoad(saved)
    unloaded:LoadPostPass(nil)
    S.runTasks(empty)
    H.equal(unloaded:Cargo(), nil)
    H.equal(unloaded:CargoCount(), 0)
    H.equal(empty._pc_cargo_layer, nil)
end)

H.test("Motion: a late client retains the real saddle and never binds painted gear to cattle", function()
    package.loaded["brains/pc_grassgekkobrain"] = {}
    require("ui_support")()
    local prefab = require("palcraft/companion_factory").Make(require("palcraft/species").Get("beefalo"))
    TheWorld.ismastersim = false
    TheNet.IsDedicated = function() return false end
    local pet = prefab.fn()
    pet._pal_gear:set("pc_large_pack")
    pet._pal_stage:set("evolved")
    pet.AnimState:OverrideSymbol("swap_saddle", "pc_ox_contract", "pc_full")
    pet.AnimState:Show("SADDLE")
    S.runTasks(pet)
    H.equal(pet._pc_effect_gear,nil)
    H.equal(pet.overrides.slot_pack,nil)
    H.equal(pet.layers.SADDLE, true)
    local changes = pet.layer_changes
    pet:PushEvent("pc_gear_dirty")
    H.equal(pet.layer_changes, changes)
    pet._pal_gear:set("pc_work_gear")
    pet:PushEvent("pc_gear_dirty")
    H.equal(pet.layers.slot_gear, false)
    H.equal(pet.layers.slot_pack, false)
    H.equal(pet.layers.SADDLE, true)
    H.equal(pet.overrides.swap_saddle.source, "pc_full")
    TheWorld.ismastersim = true
    TheNet.IsDedicated = function() return true end
    local server = prefab.fn()
    TheNet.IsDedicated = function() return false end
    H.equal(server.RefreshPalGear, nil)
    H.equal(server.listeners.pc_gear_dirty, nil)
    assert(server.components.inventory:GiveItem(S.item("log", 1)))
    H.equal(server.layers.SADDLE, true)
    H.equal(server.overrides.swap_saddle.source, "pc_parcel_half")
    H.equal(server._pc_effect_gear, nil)
    H.equal(server._pal_gear:value(), "")
end)

return { attach = attach, graph = graph }
