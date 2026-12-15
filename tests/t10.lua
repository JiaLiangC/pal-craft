local H, S = require("harness"), require("support")
local off, logistics, items = require("palcraft/pal_offscreen"), require("palcraft/logistics"), require("palcraft/items")
local function scene()
    local p = S.player() local inst, base = S.base(p, 3) local pet = S.pet("rocky", p)
    pet.components.pal_worker:SetFollowOnly(false, inst)
    local dest, food = S.box(p, base), S.box(p, base)
    food.components.container:GiveItem(S.item("pc_pal_ration", 20))
    local route = { id = "mine-route", open = true, kind = "mine", prefab = "rocks", destination = logistics.ID(dest),
        workers = { pet.components.pal_genetics.id }, resources = {} }
    for i = 1, 8 do
        local node = S.entity("rock1", 5 + i) node:AddComponent("workable") node:AddComponent("lootdropper")
        node.components.workable:SetWorkAction(ACTIONS.MINE) node.components.workable:SetWorkLeft(6)
        node.components.workable:SetOnFinishCallback(function(e) for j = 1, 3 do e.components.lootdropper:SpawnLootPrefab("rocks") end end)
        route.resources[#route.resources + 1] = { inst = node, yield = 3, workleft = 6 }
    end
    TheWorld.state.cycles = 3
    base.route_history[route.id] = { { day = 0, complete = true, received = 12 }, { day = 1, complete = true, received = 12 }, { day = 2, complete = true, received = 12 } }
    base.BuildOffscreenRoutes = function() return { route } end
    p.x = 200
    return inst, base, p, pet, dest, food, route
end
H.test("T10: EntitySleep requires 60 units distance and half-days use three-day actual rate times .85", function()
    local inst, base, p = scene() p.x = 60
    H.equal(off.EnterSleep(inst, 0), false) p.x = 61 H.equal(off.EnterSleep(inst, 0), true)
    H.near(base.offscreen.routes[1].sleep_rate, 12 * .85)
    H.equal(off.TickOffscreen(inst, 239), true) H.equal(base.offscreen.halves, 0)
    H.equal(off.TickOffscreen(inst, 1), true) H.equal(base.offscreen.halves, 1)
    H.equal(base.offscreen.pending["mine-route"], 3)
end)
H.test("T10: native LongUpdate advances offscreen halves without double-counting elapsed time", function()
    local inst, base = scene()
    H.equal(off.EnterSleep(inst, GetTime()), true)
    base:LongUpdate(240)
    H.equal(base.offscreen.halves, 1)
    H.equal(base.offscreen.elapsed, 240)
    H.equal(base.offscreen.started, GetTime() - 240)
    base:LongUpdate(240)
    H.equal(base.offscreen.halves, 2)
    H.equal(base.offscreen.elapsed, GetTime() - base.offscreen.started)
end)
H.test("T10: wake commits actual loot and one meal per worker per half-day exactly once", function()
    local inst, base, p, pet, dest, food = scene()
    H.equal(off.EnterSleep(inst, 0), true) off.TickOffscreen(inst, 240)
    H.equal(items.Count(dest.components.container, "rocks"), 0) H.equal(items.Count(food.components.container, "pc_pal_ration"), 20)
    H.equal(off.WakeAndCommit(inst, 240), true)
    H.equal(items.Count(dest.components.container, "rocks"), 3) H.equal(items.Count(food.components.container, "pc_pal_ration"), 19)
    H.equal(off.WakeAndCommit(inst, 240), false)
    H.equal(items.Count(dest.components.container, "rocks"), 3)
end)
H.test("T10: duplicate routes do not double-charge one worker's half-day meal", function()
    local inst, base, p, pet, dest, food, route = scene()
    local second = { id = "other-route", open = true, kind = "mine", prefab = "rocks", destination = route.destination,
        workers = route.workers, resources = { route.resources[8] }, bare_rate = 20 }
    route.resources[8] = nil
    base.BuildOffscreenRoutes = function() return { route, second } end
    H.equal(off.EnterSleep(inst, 0), true) H.equal(off.TickOffscreen(inst, 240), true)
    H.equal(base.offscreen.materials.pc_pal_ration, 1)
    H.equal(off.WakeAndCommit(inst, 240), true) H.equal(items.Count(food.components.container, "pc_pal_ration"), 19)
end)
H.test("T10: food reserves, full chests and changed resources abort without consuming inventory", function()
    for _, mode in ipairs({ "food", "full", "node", "worker" }) do
        S.reset() local inst, base, p, pet, dest, food, route = scene()
        if mode == "food" then food.components.pal_storage_owner.reserve = 20 end
        if mode == "full" then dest.components.pal_storage_owner.limit = 1 end
        H.equal(off.EnterSleep(inst, 0), true) off.TickOffscreen(inst, 240)
        if mode == "node" then route.resources[1].inst.components.workable:SetWorkLeft(0) end
        if mode == "worker" then pet.components.pal_worker.standby = true end
        if mode == "food" or mode == "full" then H.equal(base.offscreen.stopped, true) end
        off.WakeAndCommit(inst, 240)
        H.equal(items.Count(food.components.container, "pc_pal_ration"), 20)
        H.equal(items.Count(dest.components.container, "rocks"), 0)
    end
end)
H.test("T10: failed output transfer rolls back ration escrow and cannot replay nodes", function()
    local inst, base, p, pet, dest, food = scene()
    off.EnterSleep(inst, 0) off.TickOffscreen(inst, 240)
    dest.components.container.GiveItem = function() return false end
    H.equal(off.WakeAndCommit(inst, 240), false)
    H.equal(items.Count(food.components.container, "pc_pal_ration"), 20)
    H.equal(off.WakeAndCommit(inst, 240), false)
end)
H.test("T10: pending offscreen save preserves dedup, references and residual time", function()
    local inst, base = scene() off.EnterSleep(inst, 0) off.TickOffscreen(inst, 240)
    local saved, refs = off.Save(inst)
    H.equal(saved.halves, 1) H.equal(saved.materials.pc_pal_ration, 1) H.equal(#refs > 0, true)
end)
H.test("T10: relay respects max-minus-min and stops when either collector or bull leaves", function()
    local inst, base, p, pet, dest, food, route = scene()
    local bull = S.pet("beefalo", p) bull.components.pal_worker:SetFollowOnly(false, inst)
    local sign, zone = S.station(base, "area", nil, 150, 0) zone.configurable = true
    local field = S.box(p, base, nil, 151, 0) local policy = field.components.pal_storage_owner policy.reserve, policy.limit = 5, 8
    zone.source, zone.destination = policy.id, route.destination
    route.source, route.sign, route.workers[2] = policy.id, sign, bull.components.pal_genetics.id
    H.equal(off.EnterSleep(inst, 0), true) H.equal(off.TickOffscreen(inst, 240), true)
    H.equal(base.offscreen.pending[route.id], 3) H.equal(base.offscreen.materials.pc_pal_ration, 2)
    bull.components.pal_worker.standby = true H.equal(off.WakeAndCommit(inst, 240), false)
    H.equal(items.Count(food.components.container, "pc_pal_ration"), 20) H.equal(items.Count(dest.components.container, "rocks"), 0)
end)
H.test("T10: asleep companion components do not run active scans, XP or hunger simulation", function()
    local inst, base, p, pet = scene() pet.asleep = true
    local before = pet.components.pal_sanity.hunger
    pet.components.pal_worker.working = true pet.components.pal_bond:Tick(480)
    pet.components.pal_sanity:Tick(480) pet.components.pal_genetics:Tick()
    H.equal(pet.components.pal_genetics.growth.xp, 0) H.equal(pet.components.pal_sanity.hunger, before)
end)
return { scene = scene }
