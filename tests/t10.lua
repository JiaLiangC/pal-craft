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

local function mineField(species, kinds)
    local p = S.player()
    local inst, base = S.base(p, 3)
    local pet = S.pet(species, p)
    local w = pet.components.pal_worker
    assert(w:SetFollowOnly(false, inst))
    local dest, food = S.box(p, base), S.box(p, base)
    dest.components.container.maxslots = 40 -- Harness containers do not merge stacks.
    food.components.container:GiveItem(S.item("pc_pal_ration", 20))
    local _, zone = S.station(base, "area", nil, 7, 0)
    zone.configurable = true
    w.plan, w.route_open = { role = "mine", area = zone.id, destination = logistics.ID(dest) }, true
    for _, kind in ipairs(kinds) do
        local product = kind[2]
        for i = 1, 6 do
            local node = S.entity(kind[1], 5 + i)
            node:AddComponent("workable") node:AddComponent("lootdropper")
            node.components.workable:SetWorkAction(ACTIONS.MINE)
            node.components.workable:SetWorkLeft(6)
            node.components.workable:SetOnFinishCallback(function(e)
                for j = 1, 2 do e.components.lootdropper:SpawnLootPrefab(product) end
            end)
        end
    end
    base:Scan()
    p.x = 200
    return inst, base, pet, dest, food, zone
end

H.test("T10: route creation respects aptitude, hard-rock permission, guard duty and work zone", function()
    local inst, base, pet = mineField("mole", { { "rock2", "rocks" } })
    H.equal(#base:BuildOffscreenRoutes(), 0)
    H.equal(off.EnterSleep(inst, 0), false)
    S.reset()
    inst, base, pet = mineField("butterfly", { { "rock1", "rocks" } })
    H.equal(#base:BuildOffscreenRoutes(), 0)
    S.reset()
    inst, base, pet = mineField("mole", { { "rock1", "rocks" } })
    H.equal(#base:BuildOffscreenRoutes(), 1)
    pet._pal_defense = {}
    H.equal(off.EnterSleep(inst, 0), false)
    pet._pal_defense = nil
    H.equal(require("palcraft/pal_skills").SetMode(pet, "combat"), true)
    H.equal(off.CanVirtualize(pet), false)
    H.equal(off.EnterSleep(inst, 0), false)
    H.equal(require("palcraft/pal_skills").SetMode(pet, "work"), true)
    pet.components.pal_worker.plan.area = nil
    H.equal(#base:BuildOffscreenRoutes(), 0)
end)

H.test("T10: switching duty, job or zone invalidates pending ore without consuming meals or nodes", function()
    for _, change in ipairs({ "mode", "job", "zone", "guard" }) do
        S.reset()
        local inst, base, pet, dest, food, zone = mineField("rocky", { { "rock2", "rocks" } })
        H.equal(off.EnterSleep(inst, 0), true)
        H.equal(off.TickOffscreen(inst, 240), true)
        local node = base.offscreen.node_order[1].inst
        if change == "mode" then assert(require("palcraft/pal_skills").SetMode(pet, "combat"))
        elseif change == "job" then pet.components.pal_worker.plan.role = "haul"
        elseif change == "zone" then zone.unbound = true
        else pet._pal_defense = {} end
        H.equal(off.WakeAndCommit(inst, 240), false)
        H.equal(node.components.workable:GetWorkLeft(), 6)
        H.equal(items.Count(dest.components.container, "rocks"), 0)
        H.equal(items.Count(food.components.container, "pc_pal_ration"), 20)
    end
end)

H.test("T10: four new products share one fallback workday and preserve measured route throughput", function()
    local kinds = { { "rock1", "rocks" }, { "rock_moon", "moonrocknugget" },
        { "rock_ice", "ice" }, { "moonglass_rock", "moonglass" } }
    local inst, base, pet, dest, food = mineField("rocky", kinds)
    H.equal(off.EnterSleep(inst, 0), true)
    H.equal(#base.offscreen.routes, 4)
    for _, route in ipairs(base.offscreen.routes) do H.near(route.sleep_rate, 24 * .7 / 4) end
    H.equal(off.TickOffscreen(inst, 240), true)
    H.equal(off.WakeAndCommit(inst, 240), true)
    for _, kind in ipairs(kinds) do H.equal(items.Count(dest.components.container, kind[2]), 2) end
    H.equal(items.Count(food.components.container, "pc_pal_ration"), 19)
    S.reset()
    inst, base, pet = mineField("rocky", kinds)
    TheWorld.state.cycles = 3
    base.route_history[pet.components.pal_genetics.id .. ":rocks"] = {
        { day = 0, complete = true, received = 12 }, { day = 1, complete = true, received = 12 },
        { day = 2, complete = true, received = 12 } }
    H.equal(off.EnterSleep(inst, 0), true)
    local total = 0
    for _, route in ipairs(base.offscreen.routes) do
        if route.prefab == "rocks" then H.near(route.sleep_rate, 12 * .85) end
        total = total + route.sleep_rate
    end
    H.near(total, 24 * .7)
end)
H.test("T10: loaded legacy product rates are shared once, repeat loads keep pending work intact", function()
    local inst, base = mineField("rocky", { { "rock1", "rocks" }, { "rock_ice", "ice" } })
    H.equal(off.EnterSleep(inst, 0), true)
    for pass = 1, 2 do
        local saved, refs = off.Save(inst)
        local ents = {}
        for _, guid in ipairs(refs) do ents[guid] = { entity = Ents[guid] } end
        if pass == 1 then
            for _, route in ipairs(saved.routes) do route.sleep_rate = 16.8 end
        end
        H.equal(off.Load(inst, saved, ents), true)
        for _, route in ipairs(base.offscreen.routes) do H.near(route.sleep_rate, 24 * .7 / 2) end
        if pass == 1 then H.equal(off.TickOffscreen(inst, 240), true) end
    end
    for _, route in ipairs(base.offscreen.routes) do H.equal(base.offscreen.pending[route.id], 4) end
    H.equal(off.WakeAndCommit(inst, 240), true)
end)

H.test("T10: two collectors cannot claim two full days from one shared relay hauler", function()
    local inst, base, p, _, _, _, first = scene()
    local collector, bull = S.pet("rocky", p), S.pet("beefalo", p)
    assert(collector.components.pal_worker:SetFollowOnly(false, inst))
    assert(bull.components.pal_worker:SetFollowOnly(false, inst))
    local sign, zone = S.station(base, "area", nil, 150, 0)
    local field = S.box(p, base, nil, 151, 0)
    zone.configurable, zone.source, zone.destination = true, logistics.ID(field), first.destination
    first.bare_rate, first.source, first.sign = 24, zone.source, sign
    first.workers[2] = bull.components.pal_genetics.id
    local second = { id = "second", kind = "mine", prefab = "rocks", destination = first.destination,
        bare_rate = 24, open = true, source = zone.source, sign = sign, resources = { table.remove(first.resources) },
        workers = { collector.components.pal_genetics.id, first.workers[2] } }
    base.route_history = {}
    base.BuildOffscreenRoutes = function() return { first, second } end
    H.equal(off.EnterSleep(inst, 0), true)
    H.near(first.sleep_rate, 24 * .7 / 2)
    H.near(second.sleep_rate, 24 * .7 / 2)
    H.equal(off.TickOffscreen(inst, 240), true)
    H.equal(base.offscreen.materials.pc_pal_ration, 3)
    H.equal(require("palcraft/pal_skills").SetMode(bull, "combat"), true)
    H.equal(off.WakeAndCommit(inst, 240), false)
end)
H.test("T10: invalidated gathering areas never silently fall back to another area or the camp", function()
    for _, change in ipairs({ "unbound", "removed", "overlap" }) do
        S.reset()
        local inst, base, pet, dest, food, zone = mineField("rabbit", {})
        local worker = pet.components.pal_worker
        worker.plan.role = "gather"
        local node = S.entity("berrybush", 5)
        local fresh = true
        node.components.pickable = { product = "berries", numtoharvest = 1,
            CanBePicked = function() return fresh end,
            Pick = function(_, collector)
                fresh = false
                collector.components.inventory:GiveItem(S.item("berries"))
            end }
        base:Scan()
        H.equal(#base:BuildOffscreenRoutes(), 1)
        H.equal(off.EnterSleep(inst, 0), true)
        H.equal(off.TickOffscreen(inst, 240), true)
        if change == "unbound" then zone.unbound = true
        elseif change == "removed" then zone.inst:Remove()
        else
            local _, other = S.station(base, "area", nil, 8, 0)
            other.configurable = true
            worker.plan.area = other.id
        end
        if change ~= "overlap" then H.equal(#base:BuildOffscreenRoutes(), 0) end
        H.equal(off.WakeAndCommit(inst, 240), false)
        H.equal(fresh, true)
        H.equal(items.Count(dest.components.container, "berries"), 0)
        H.equal(items.Count(food.components.container, "pc_pal_ration"), 20)
    end
end)

local function mixedStock()
    local inst, base, p, _, dest, food, rocks = scene()
    local pig = S.pet("pigman", p)
    assert(pig.components.pal_worker:SetFollowOnly(false, inst))
    dest.components.container.maxslots = 40
    for _ = 1, 2 do assert(dest.components.container:GiveItem(S.item("log", 40))) end
    base.replant = false
    logistics.ApplySupply(base, "winter", 3)
    base.production_targets.rocks = 3
    local wood = { id = "wood", open = true, kind = "chop", prefab = "log", destination = logistics.ID(dest),
        workers = { pig.components.pal_genetics.id }, bare_rate = 12, resources = {} }
    for i = 1, 4 do
        local tree = S.entity("evergreen", 6 + i)
        tree:AddTag("tree")
        tree.components.growable = { stage = 3 }
        tree:AddComponent("workable") tree:AddComponent("lootdropper")
        tree.components.workable:SetWorkAction(ACTIONS.CHOP)
        tree.components.workable:SetWorkLeft(5)
        tree.components.workable:SetOnFinishCallback(function(e)
            for j = 1, 3 do e.components.lootdropper:SpawnLootPrefab("log") end
        end)
        wood.resources[i] = { inst = tree, yield = 3, workleft = 5 }
    end
    base.BuildOffscreenRoutes = function() return { rocks, wood } end
    return inst, base, dest.components.container, food.components.container, rocks, wood
end

H.test("T10: a full ore line does not stall the winter wood target or spend extra food", function()
    local inst, base, dest, food, rocks, wood = mixedStock()
    assert(off.EnterSleep(inst, 0))
    assert(off.TickOffscreen(inst, 480))
    H.equal(base.offscreen.pending[rocks.id], 3)
    H.equal(base.offscreen.pending[wood.id], 6)
    H.equal(base.offscreen.materials.pc_pal_ration, 3)
    assert(off.WakeAndCommit(inst, 480))
    H.equal(items.Count(dest, "log"), 86)
    H.equal(items.Count(dest, "rocks"), 3)
    H.equal(items.Count(food, "pc_pal_ration"), 17)
end)

H.test("T10: a late ore delivery or a zero target keeps only the independent wood batch", function()
    for _, stop in ipairs({ "zero", "delivery" }) do
        S.reset()
        local inst, base, dest, food, rocks = mixedStock()
        assert(off.EnterSleep(inst, 0))
        assert(off.TickOffscreen(inst, 240))
        H.equal(base.offscreen.pending[rocks.id], 3)
        if stop == "zero" then base.production_targets.rocks = 0
        else assert(dest:GiveItem(S.item("rocks", 3))) end
        assert(off.WakeAndCommit(inst, 240))
        H.equal(items.Count(dest, "rocks"), stop == "zero" and 0 or 3)
        H.equal(items.Count(dest, "log"), 83)
        H.equal(rocks.resources[1].inst.components.workable:GetWorkLeft(), 6)
        H.equal(items.Count(food, "pc_pal_ration"), 19)
    end
end)

H.test("T10: miners share the target room and never consume a node for a partial batch", function()
    local inst, base, _, dest, food, zone = mineField("rocky", { { "rock2", "rocks" } })
    local other = S.pet("rocky", base.owner)
    local worker = other.components.pal_worker
    assert(worker:SetFollowOnly(false, inst))
    worker.plan, worker.route_open = { role = "mine", area = zone.id, destination = logistics.ID(dest) }, true
    base.production_targets.rocks = 5
    H.equal(#base:BuildOffscreenRoutes(), 2)
    assert(off.EnterSleep(inst, 0))
    assert(off.TickOffscreen(inst, 240))
    H.equal(#base.offscreen.node_order, 2)
    assert(off.WakeAndCommit(inst, 240))
    H.equal(items.Count(dest.components.container, "rocks"), 4)
    H.equal(items.Count(food.components.container, "pc_pal_ration"), 19)
end)

H.test("T10: a remote worker uses winter goals, transit and whole-node limits on a real route", function()
    for _, case in ipairs({ { "chop", 160, 80, 83 }, { "chop", 0, 0, 0 },
        { "mine", 50, 49, 49 }, { "mine", 50, 48, 50 } }) do
        S.reset()
        local kind, goal, initial, expected = unpack(case)
        local chop = kind == "chop"
        local player = S.player()
        local inst, base = S.base(player, 3)
        local pet = S.pet(chop and "pigman" or "rocky", player)
        local worker = pet.components.pal_worker
        assert(worker:SetFollowOnly(false, inst))
        local box = S.box(player, base)
        local bin = box.components.container
        bin:GiveItem(S.item("pc_pal_ration", 20))
        local n, key = chop and 3 or 2, chop and "log" or "rocks"
        for left = initial, 1, -40 do bin:GiveItem(S.item(key, math.min(left, 40))) end
        local _, zone = S.station(base, "area", nil, 350, 0)
        zone.configurable = true
        worker.plan, worker.route_open = { area = zone.id, role = kind, destination = logistics.ID(box) }, true
        player.x, pet.x = 600, 350
        pet.components.locomotor.walkspeed = 4
        base.replant = false
        base.alife_graph[pet.components.pal_genetics.id] = { path = { { x = 350, z = 0 }, { x = 0, z = 0 } } }
        base.production_targets[key], base.production_active[key] = goal, true
        local node = S.entity(chop and "evergreen" or "rock1", 350)
        if chop then node:AddTag("tree") node.components.growable = { stage = 3 } end
        node:AddComponent("workable") node:AddComponent("lootdropper")
        node.components.workable:SetWorkLeft(5)
        node.components.workable:SetWorkAction(chop and ACTIONS.CHOP or ACTIONS.MINE)
        node.components.workable:SetOnFinishCallback(function(e)
            e:AddTag("stump")
            for i = 1, n do e.components.lootdropper:SpawnLootPrefab(key) end
        end)
        base:Scan()
        for _ = 1, 140 do S.advance(2) off.Tick(base, 2) end
        H.equal(worker.virtual, true)
        H.equal(items.Count(bin, key), expected)
        H.equal(node:HasTag("stump"), expected > initial)
        H.equal(items.Count(bin, "pc_pal_ration"), expected > initial and 19 or 20)
    end
end)
return { scene = scene }
