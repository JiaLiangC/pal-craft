local H, S = require("harness"), require("support")
local ai = require("palcraft/utility_ai")
local preferences = require("palcraft/work_preferences")

local function member(p, base, id)
    local pet = S.pet(id or "beefalo", p)
    local w = pet.components.pal_worker
    w.base, w.followonly = base.inst, false
    base.workers[pet] = true
    return pet, w
end

local function spa(p, base, x)
    local station = S.station(base, "home", "pc_shadow_spa", x)
    station:AddComponent("pal_rest")
    station.components.pal_rest.owner, station.components.pal_rest.spa = p.userid, true
    return station, station.components.pal_rest
end

local function feeder(p, base, x)
    local station = S.station(base, "area", "pc_pal_feeder", x)
    station:AddComponent("container")
    station:AddComponent("pal_supply")
    station.components.pal_supply.owner = p.userid
    station:AddComponent("pal_feeder")
    assert(station.components.container:GiveItem(S.item("pc_pal_ration", 2)))
    return station
end

H.test("Utility: appetite, injury and permission change the winner without side effects", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet, w = member(p, base)
    local spring, seats = spa(p, base, 7)
    local food = feeder(p, base, 4)
    local needs = pet.components.pal_sanity
    pet.components.health:SetPercent(.2)
    needs.hunger = 5
    local mode, target, reason = ai.Choose(w)
    H.equal(mode, "recover") H.equal(reason, "eat") H.equal(target, food)
    H.equal(needs.hunger, 5)
    needs.hunger = 60
    mode, target, reason = ai.Choose(w)
    H.equal(reason, "spa") H.equal(target, spring)
    H.equal(next(seats.arrivals), nil) H.equal(next(seats.sleepers), nil)
    seats.owner = "unrelated"
    H.equal(ai.Recovery(w), food)
    food.components.pal_supply.owner = "unrelated"
    H.equal(ai.Recovery(w), nil)
end)

H.test("Utility: a spa shares three places between travellers and bathers, not twenty", function()
    local p = S.player()
    local _, base = S.base(p, 5)
    local site, rest = spa(p, base, 10)
    local pets, workers = {}, {}
    for i = 1, 20 do
        local pet, w = member(p, base)
        pets[i], workers[i] = pet, w
        pet.components.health:SetPercent(.2)
        local mode, target, reason = ai.Choose(w)
        H.equal(mode, "recover")
        H.equal(target, i <= 3 and site or nil)
        assert(w:RecoveryStep(target, reason))
        H.equal(rest.arrivals[pet] ~= nil, i <= 3)
        H.equal(pet._pal_sleeping, nil)
    end
    H.equal(next(rest.sleepers), nil)
    pets[1].x = site.x
    assert(workers[1]:RecoveryStep(site, "spa"))
    H.equal(rest.arrivals[pets[1]], nil)
    H.equal(rest.sleepers[pets[1]] ~= nil, true)
    H.equal(rest:CanRest(pets[4]), false)
    workers[2]:ExitRoutine()
    H.equal(rest:CanRest(pets[4]), true)
    assert(workers[4]:RecoveryStep(site, "spa"))
    pets[4]:PushEvent("freeze")
    H.equal(rest.arrivals[pets[4]], nil)
    S.advance(ai.LEASE + .1)
    rest:Tick(0)
    H.equal(next(rest.arrivals), nil)
    H.equal(workers[3].rest_reservation, nil)
    H.equal(rest.sleepers[pets[1]] ~= nil, true)
end)

H.test("Utility: recovery keeps a close incumbent, avoids stalled paths and forgets on handoff", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet, w = member(p, base)
    pet.components.health:SetPercent(.2)
    local a, first = spa(p, base, 9)
    local b = spa(p, base, 10)
    H.equal(ai.Recovery(w), a)
    assert(w:RecoveryStep(a, "spa"))
    b.x = 8
    H.equal(ai.Recovery(w), a)
    S.advance(ai.STALL + .1)
    H.equal(w:RecoveryStep(a, "spa"), false)
    H.equal(first.arrivals[pet], nil)
    H.equal(ai.Recovery(w), b)
    H.equal(w:OnSave()._failed_paths, nil)
    S.advance(ai.RETRY + .1)
    H.equal(ai.Avoid(w, a), false)
    ai.Failed(w, b)
    w:ForgetDecisions()
    H.equal(ai.Avoid(w, b), false)
    w.virtual = true
    H.equal(ai.Choose(w), "wait")
    H.equal(w:RecoveryStep(b, "spa"), false)
end)

H.test("Utility: contact rechecks the moving scavenge circle but keeps a manual work area fixed", function()
    local quick = require("palcraft/quick")
    local p = S.player()
    local pet = S.pet("pigman", p)
    local w, log = pet.components.pal_worker, S.item("log")
    log.x = 39
    assert(w:StartScavenge())
    assert(quick.Step(pet, .5))
    H.equal(w.job.target, log)
    pet.x, p.x = 39, -2
    H.equal(w:Complete(), false)
    H.equal(log.components.inventoryitem.owner, nil)
    p.x = 39
    quick.StartAt(p, pet, "haul", 39, 0, 5)
    H.equal(w.quick.kind, "haul")
    assert(quick.Step(pet, .5))
    p.x = -2
    assert(w:Complete())
    H.equal(w:Cargo(), log)
end)

H.test("Utility: a real delivery survives urgent recovery; optional meals cannot steal it", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet, w = member(p, base)
    local cargo, box = S.item("log", 12), S.box(p, base)
    assert(pet.components.inventory:GiveItem(cargo))
    local food = feeder(p, base, 5)
    local job = base:JobFor(pet)
    H.equal(job.kind, "deliver") H.equal(job.target, box)
    assert(base:Reserve(box, pet))
    assert(w:Assign(job))
    pet.components.pal_sanity.hunger = 35
    H.equal(ai.Choose(w), "job")
    pet.components.pal_sanity.hunger = 5
    local mode, target, reason = ai.Choose(w)
    H.equal(mode, "recover") H.equal(target, food)
    assert(w:RecoveryStep(target, reason))
    H.equal(base.reservations[box], nil)
    H.equal(w:Cargo(), cargo) H.equal(w:CargoCount(), 12)
    pet.components.pal_sanity.hunger = 90
    w:ExitRoutine()
    H.equal(base:JobFor(pet).kind, "deliver")
    H.equal(w:Cargo(), cargo)
end)

H.test("Utility: only free choices compete; safety and fixed orders stay outside scoring", function()
    local p = S.player()
    local _, base = S.base(p)
    local pet, w = member(p, base, "pigman")
    local food = feeder(p, base, 1)
    local target = S.entity("log", 15)
    w.job, w.deadline = { kind="haul", target=target }, 100
    pet.components.pal_sanity.hunger = 49
    H.equal(ai.Choose(w), "job")
    pet.components.pal_sanity.hunger = 25
    local mode, place = ai.Choose(w)
    H.equal(mode, "recover") H.equal(place, food)
    w.plan = {role="haul"}
    H.equal(ai.Choose(w), "job")
    pet._pal_defense = {kind="evacuate", target=target}
    H.equal(ai.Choose(w), "defense")
    pet._pal_defense = nil
    pet.pal_combat_order = {type="retreat"}
    H.equal(ai.Choose(w), "wait")
    pet.pal_combat_order = nil
    w.standby = true
    H.equal(ai.Choose(w), "hold")
end)

H.test("Utility: invitation probes do not consume the camp's daily quota", function()
    local player = S.player()
    local pet = S.pet("pigman", player)
    pet.components.pal_companion:Bind(player)
    local w, society = pet.components.pal_worker, TheWorld.components.pal_society
    pet.x = 6
    pet.components.pal_genetics.nature = "quiet"
    H.equal(ai.Choose(w), "follow")
    pet.components.pal_genetics.nature = "lively"
    H.equal(ai.Choose(w), "leisure")
    H.equal(society.invitations[player.userid], nil)
    H.equal(ai.Choose(w), "leisure")
    assert(w:LeisureStep())
    H.equal(society.invitations[player.userid], TheWorld.state.cycles)
end)

H.test("Utility: invalid facilities, standby and freeze relinquish only our reservation and path", function()
    local player = S.player()
    local _, base = S.base(player)
    local pet, w = member(player, base)
    local site, seats = spa(player, base, 9)
    local move = pet.components.locomotor
    function move:GoToPoint(p) self.dest = p end
    function move:Stop() self.dest = nil end
    pet.components.health:SetPercent(.2)
    assert(w:RecoveryStep(site, "spa"))
    H.equal(move.dest.x, site.x)
    site:AddTag("fire")
    H.equal(w:RecoveryStep(site, "spa"), false)
    H.equal(move.dest, nil)
    H.equal(next(seats.arrivals), nil)
    site:RemoveTag("fire")
    assert(w:RecoveryStep(site, "spa"))
    local replacement = Vector3(15, 0, 1)
    move:GoToPoint(replacement)
    pet:PushEvent("freeze")
    H.equal(move.dest, replacement)
    H.equal(next(seats.arrivals), nil)
    assert(w:RecoveryStep(site, "spa"))
    assert(w:SetStandby(true))
    H.equal(next(seats.arrivals), nil)
    H.equal(ai.Choose(w), "hold")
end)

H.test("Utility: only the owner's current work preference is editable, never another camp or an active duty", function()
    local owner, visitor = S.player(), S.player("KU_guest")
    local _, base = S.base(owner)
    base.members[visitor.userid] = true
    local _, another = S.base(owner)
    local pet, worker = member(owner, base, "pigman")
    H.equal(preferences.Get(worker,"chop"),"priority")
    H.equal(preferences.Get(worker,"haul"),"spare")
    H.equal(preferences.Set(base,visitor,pet,"chop","priority","blocked"),false)
    H.equal(preferences.Set(another,owner,pet,"chop","priority","blocked"),false)
    H.equal(preferences.Set(base,owner,pet,"mine","spare","priority"),false)
    H.equal(preferences.Set(base,owner,pet,"guard","spare","blocked"),false)
    worker.virtual = true
    H.equal(preferences.Set(base,owner,pet,"chop","priority","spare"),false)
    worker.virtual = nil
    worker.plan = {role="chop"}
    H.equal(preferences.Set(base,owner,pet,"chop","priority","blocked"),false)
    worker.plan = nil
    worker.job = {kind="relay_load"}
    H.equal(preferences.Set(base,owner,pet,"haul","spare","blocked"),false)
    worker.job = nil
    H.equal(preferences.Get(worker,"chop"),"priority")
    assert(preferences.Set(base,owner,pet,"chop","priority","spare"))
    H.equal(preferences.Set(base,owner,pet,"chop","priority","blocked"),false)
    H.equal(preferences.Get(worker,"chop"),"spare")
end)

H.test("Utility: blocking all normal jobs survives a v4 round trip and reopening one resumes dispatch", function()
    local owner = S.player()
    local _, base = S.base(owner)
    local pet, worker = member(owner,base,"rabbit")
    local bush = S.entity("sapling",2)
    bush.components.pickable = {CanBePicked=function() return true end}
    base.candidates = {bush}
    H.equal(base:JobFor(pet).target,bush)
    assert(preferences.Set(base,owner,pet,"gather","priority","blocked"))
    assert(preferences.Set(base,owner,pet,"haul","spare","blocked"))
    H.equal(preferences.AllDisabled(worker),true)
    H.equal(base:JobFor(pet),nil)
    H.equal(worker.status_text,"等待指令")
    H.equal(worker:Assign({kind="gather",target=bush}),false)
    H.equal(preferences.Allowed(worker,"deliver"),true)
    local saved = assert(pet.components.pal_companion:GetRecord())
    H.equal(saved.version,4)
    H.equal(saved.career.work_preferences.gather,"blocked")
    local invalid = S.copy(saved)
    invalid.career.work_preferences.mine = "priority"
    H.equal(require("palcraft/record").Validate(invalid),nil)
    invalid = S.copy(saved)
    invalid.career.work_preferences.gather = "unknown"
    H.equal(require("palcraft/record").Validate(invalid),nil)
    base.workers[pet] = nil
    pet:Remove()
    local restored, w = member(owner,base,"rabbit")
    assert(restored.components.pal_companion:ApplyRecord(saved))
    H.equal(preferences.AllDisabled(w),true)
    H.equal(base:JobFor(restored),nil)
    assert(preferences.Set(base,owner,restored,"gather","blocked","priority"))
    H.equal(preferences.AllDisabled(w),false)
    H.equal(preferences.Allowed(w,"relay_load"),false)
    H.equal(base:JobFor(restored).target,bush)
    H.equal(saved.career.work_preferences.gather,"blocked")
    local updated = assert(restored.components.pal_companion:GetRecord())
    H.equal(updated.career.work_preferences.gather,"priority")
    H.equal(updated.career.work_preferences.haul,"blocked")
end)

H.test("Utility: tier outranks score; ties are independent of iteration order", function()
    local first, second = S.entity("log", 4), S.entity("log", 4)
    H.equal(ai.Better(first, 5, second, 5, 1, 1), true)
    H.equal(ai.Better(second, 5, first, 5, 1, 1), false)
    H.equal(ai.Better(second, 1000, first, 1, 1, 2), false)
    H.equal(ai.Better(second, 1, first, 1000, 2, 1), true)
end)
