local H = require("harness")
local S = require("support")

local function scenario(fn)
    S.reset()
    for _, name in ipairs({ "palcraft/routes", "palcraft/logistics", "components/pal_base_terminal",
        "components/pal_workplace", "components/pal_worker", "components/pal_career", "components/pal_storage_owner" }) do
        package.loaded[name] = nil
    end
    local sim, actions, strings = TheSim, ACTIONS, STRINGS
    local found = {}
    TheSim = { FindEntities = function(_, x, y, z, radius)
        local nearby = {}
        for _, entity in ipairs(found) do
            if (entity.x - x) ^ 2 + (entity.z - z) ^ 2 <= radius ^ 2 then nearby[#nearby + 1] = entity end
        end
        return nearby
    end }
    ACTIONS, STRINGS = { CHOP = {}, MINE = {} }, { NAMES = {} }
    local owner = S.player()
    AllPlayers = { owner }
    local home = S.entity("pc_dark_terminal")
    home._pal_mode = { set = function() end }
    local base = require("components/pal_base_terminal")(home)
    home.components.pal_base_terminal, base.owner = base, owner.userid
    local post = S.entity("pc_pal_workpost", 254)
    local zone = require("components/pal_workplace")(post)
    post.components.pal_workplace = zone
    post:PushEvent("onbuilt", { builder = owner })
    local function spawn(id)
        local pet = S.pet()
        pet.pal_species = require("palcraft/species").Get(id)
        local c = pet.components
        c.pal_companion.owner = owner.userid
        require("palcraft/registry").IndexOwner(pet, owner.userid)
        c.pal_genetics = require("components/pal_genetics")(pet)
        c.pal_sanity = require("components/pal_sanity")(pet)
        c.pal_career = require("components/pal_career")(pet)
        c.pal_career.profile.personality = "hardy"
        c.pal_worker = require("components/pal_worker")(pet)
        c.pal_worker.base, base.workers[pet] = home, true
        c.inventory = { itemslots = {} }
        return pet
    end
    local chest = S.entity("treasurechest", 4)
    chest.components.container = { slots = {}, GetNumSlots = function() return 1 end,
        GetItemInSlot = function(self) return self.slots[1] end, CanTakeItemInSlot = function() return true end }
    chest.components.pal_storage_owner = require("components/pal_storage_owner")(chest)
    chest:PushEvent("onbuilt", { builder = owner })
    found[1] = chest
    local ok, err = pcall(fn, base, owner, zone, spawn, chest, found, require("palcraft/routes"))
    TheSim, ACTIONS, STRINGS = sim, actions, strings
    if not ok then error(err) end
end

H.test("field signs bind only to their owner's camp and keep routing settings across save/load", function()
    scenario(function(base, owner, zone, spawn, chest, found, routes)
        local other = S.player("KU_other")
        base:SetMember(other.userid, true)
        base:Scan()
        H.equal(zone.base, nil)
        routes.Handle(base, other, "route_bind", "", zone.id)
        H.equal(zone.base, nil)
        zone.builder = other.userid
        routes.Handle(base, owner, "route_bind", "", zone.id)
        H.equal(zone.base, nil)
        zone.builder = owner.userid
        H.equal(routes.Snapshot(base)[1].bound, false)
        routes.Handle(base, owner, "route_bind", "", zone.id)
        H.equal(routes.Managed(base, zone.inst), true)
        routes.Handle(base, owner, "route_name", "North", zone.id)
        routes.Handle(base, owner, "route_name", string.rep("x", 37), zone.id)
        local id = chest.components.pal_storage_owner.id
        routes.Handle(base, owner, "route_dest", id, zone.id)
        routes.Handle(base, owner, "route_dest", "unregistered", zone.id)
        local saved = zone:OnSave()
        zone.builder, zone.route_name, zone.destination = nil, nil, nil
        zone:OnLoad(saved)
        H.equal(zone.builder, owner.userid)
        H.equal(zone.route_name, "North")
        H.equal(zone.destination, id)
        H.equal(routes.Snapshot(base)[1].distance, 63.5)
        routes.Handle(base, owner, "route_unbind", "", zone.id)
        H.equal(zone.base, nil)
        H.equal(zone.destination, nil)
        H.equal(routes.Snapshot(base)[1].bound, false)
    end)
end)

H.test("work areas accept mixed skills and merge legacy workers without a capacity limit", function()
    scenario(function(base, owner, zone, spawn, _, _, routes)
        routes.Handle(base, owner, "route_bind", "", zone.id)
        local pig, cow, mole = spawn("pigman"), spawn("beefalo"), spawn("mole")
        H.equal(zone.role, "area")
        H.equal(zone:Assign(pig), true)
        H.equal(zone:Assign(cow), true)
        H.equal(zone:Assign(mole), true)
        local career = pig.components.pal_career
        H.equal(career:DutySnapshot().mode, "auto")
        H.equal(career:JobAllowed("haul", S.entity("rocks", 255)), true)
        H.equal(career:JobAllowed("chop", S.entity("evergreen", 255)), true)
        H.equal(cow.components.pal_career:SetDuty("haul", "only"), true)
        zone:OnLoad(zone:OnSave())
        local route = routes.Snapshot(base)[1]
        H.equal(#route.workers, 3)
        H.equal(route.role, nil)
        H.equal(route.workers[1].name, career:Name())
        H.equal(#route.haulers, 1)
        local saved = zone:OnSave()
        saved.role, saved.primary, saved.reserve = "plant", { career.profile.id }, { mole.components.pal_career.profile.id }
        zone:OnLoad(saved)
        H.equal(zone.role, "area")
        H.equal(#zone.primary, 3)
        H.equal(#zone.reserve, 0)
        H.equal(zone:RoleFor(mole), "mine")
        H.equal(cow.components.pal_career:GetStation(), zone.inst)
    end)
end)

H.test("field workers use the sign's area and deliver full batches home without bypassing filters", function()
    scenario(function(base, owner, zone, spawn, chest, found, routes)
        routes.Handle(base, owner, "route_bind", "", zone.id)
        local pig, cow = spawn("pigman"), spawn("beefalo")
        local cowid = cow.components.pal_career.profile.id
        H.equal(pig.components.pal_career:SetDuty("chop", "only"), true)
        H.equal(zone:Assign(pig), true)
        routes.Handle(base, owner, "route_haul", cowid, zone.id)
        H.equal(zone:RoleFor(cow), "haul")
        H.equal(zone:RoleFor(pig), "chop")
        H.equal(routes.Zone(base, cow), zone)
        H.equal(routes.Snapshot(base)[1].haulers[1].id, cowid)
        local tree = S.entity("evergreen", 260)
        tree.tags.tree = true
        tree.components.growable = { stage = 3, stages = { [3] = { name = "tall" } } }
        tree.components.workable = { CanBeWorked = function() return true end, GetWorkAction = function() return ACTIONS.CHOP end }
        local wood = S.entity("log", 256)
        wood.components.inventoryitem = { canbepickedup = true }
        found[2], found[3] = tree, wood
        base:Scan()
        H.equal(routes.InRange(base, pig, tree), true)
        H.equal(routes.InRange(base, pig, chest), false)
        H.equal(base:JobFor(pig).target, tree)
        H.equal(base:JobFor(cow).target, wood)
        local held = S.entity("log")
        cow.components.inventory.itemslots[1] = held
        cow.x = 258
        cow.components.pal_worker.CanBatch = function() return true end
        H.equal(base:JobFor(cow).kind, "haul")
        cow.components.pal_worker.CanBatch = function() return false end
        H.equal(base:JobFor(cow).kind, "deliver")
        H.equal(base:JobFor(cow).target, chest)
        routes.Handle(base, owner, "route_dest", chest.components.pal_storage_owner.id, zone.id)
        chest.components.container.slots[1] = S.entity("rocks")
        H.equal(base:JobFor(cow), nil)
        H.equal(cow.components.pal_career.status, "storage_full")
        H.equal(cow.components.inventory.itemslots[1], held)
        H.equal(base:JobFor(pig), nil)
        H.equal(pig.components.pal_career.status, "storage_full")
        routes.Handle(base, owner, "route_unbind", "", zone.id)
        H.equal(cow.components.pal_career:GetStation(), nil)
        H.equal(pig.components.pal_career:GetStation(), nil)
        H.equal(routes.InRange(base, pig, tree), false)
    end)
end)

H.test("a live smoulder preempts even an ongoing preferred cooling job", function()
    scenario(function(base, owner, zone, spawn, chest, found)
        local dog = spawn("icehound")
        local c = dog.components
        c.pal_career.profile.shift = "day"
        c.pal_career:SetDuty("cool", "prefer")
        local ember = S.entity("grass", 8)
        ember.tags.smolder = true
        found[2] = ember
        c.pal_worker:Assign({ kind = "cool", target = chest })
        base:Reserve(chest, dog)
        base:Dispatch()
        H.equal(c.pal_worker.job.kind, "extinguish")
        H.equal(c.pal_worker.job.target, ember)
        H.equal(base:CanReserve(chest), true)
        H.equal(base:CanReserve(ember), false)
    end)
end)

H.test("vanilla chest lets collectors buffer a load, a hauler deliver it and the owner switch back", function()
    scenario(function(base, owner, zone, spawn, chest, found, routes)
        local logistics = require("palcraft/logistics")
        local outpost = require("palcraft/outpost")
        local pig = spawn("pigman")
        local source = S.entity("treasurechest", 252)
        source.components.pal_storage_owner = require("components/pal_storage_owner")(source)
        local policy = source.components.pal_storage_owner
        source.components.container = { slots = {}, GetNumSlots = function() return 1 end,
            CanAcceptCount = function() return 1 end }
        source:PushEvent("onbuilt", {builder = owner})
        routes.Handle(base, owner, "route_bind", "", zone.id)
        pig.components.pal_career:SetDuty("chop", "only")
        zone:Assign(pig)
        local log = S.entity("log")
        log.components.inventoryitem = {owner = pig}
        base:Scan()
        H.equal(base:StorageFor(log, pig), chest)
        routes.Handle(base, owner, "route_source", policy.id, zone.id)
        H.equal(policy.auto, false)
        H.equal(routes.Snapshot(base)[1].sources[1].field, true)
        logistics.Handle(base, owner, "warehouse_filter", "ore", policy.id)
        H.equal(base:StorageFor(log, pig), nil)
        logistics.Handle(base, owner, "warehouse_filter", "wood", policy.id)
        chest.components.container.slots[1] = S.entity("rocks")
        H.equal(base:StorageFor(log, pig), source)
        local bag = pig.components.inventory
        bag.itemslots[1] = log
        function bag:RemoveItem(item) self.itemslots[1] = nil return item end
        function source.components.container:GiveItem(item)
            self.slots[1] = item
            item.components.inventoryitem = {owner = source, RemoveFromOwner = function(c)
                self.slots[1], c.owner = nil, nil
                return item
            end}
            return true
        end
        H.equal(pig.components.pal_worker:Unload(base, source), 1)
        H.equal(logistics.Stock(base, "log"), 0)
        local cow = spawn("beefalo")
        cow.x = source.x
        local cowid = cow.components.pal_career.profile.id
        routes.Handle(base, owner, "route_assign", cowid, zone.id)
        routes.Handle(base, owner, "route_assign", cowid, zone.id)
        H.equal(zone.haulers[1], cowid)
        H.equal(cow.components.pal_career:GetStation(), zone.inst)
        H.equal(cow.components.pal_career.profile.duty_role, "haul")
        function cow.components.inventory:GiveItem(item) self.itemslots[1] = item return true end
        H.equal(outpost.Load(base, cow, source), false)
        H.equal(source.components.container.slots[1], log)
        chest.components.container.slots[1] = nil
        H.equal(outpost.Load(base, cow, source), true)
        H.equal(base:JobFor(cow).target, chest)
        routes.Handle(base, owner, "route_source", "", zone.id)
        H.equal(base:StorageFor(log, pig), chest)
        H.equal(pig.components.pal_career.profile.duty_role, "chop")
        H.equal(zone.source, nil)
    end)
end)

H.test("field chest pickup rechecks authorization, reserve and destination before removing cargo", function()
    scenario(function(base, owner, zone, spawn, chest, found, routes)
        local outpost = require("palcraft/outpost")
        local pig, cow = spawn("pigman"), spawn("beefalo")
        local source = S.entity("pc_pal_storage", 252)
        source.components.pal_storage_owner = require("components/pal_storage_owner")(source)
        source.components.container = { slots = {}, GetNumSlots = function() return 9 end, CanAcceptCount = function() return 10 end }
        source:PushEvent("onbuilt", { builder = owner })
        local policy = source.components.pal_storage_owner
        routes.Handle(base, owner, "route_bind", "", zone.id)
        routes.Handle(base, owner, "route_dest", chest.components.pal_storage_owner.id, zone.id)
        routes.Handle(base, owner, "route_haul", cow.components.pal_career.profile.id, zone.id)
        routes.Handle(base, owner, "route_source", policy.id, zone.id)
        local logistics = require("palcraft/logistics")
        logistics.Handle(base, owner, "warehouse_name", "林场中转", policy.id)
        logistics.Handle(base, owner, "warehouse_name", "木材仓", zone.destination)
        local route = routes.Snapshot(base)[1]
        H.equal(route.sources[1].name, "林场中转")
        H.equal(route.source_label, "交接：林场中转")
        H.equal(route.destination, chest.components.pal_storage_owner.id)
        H.equal(logistics.Snapshot(base).warehouses[1].name, "木材仓")
        H.equal(zone.source, policy.id)
        H.equal(zone:OnSave().source, policy.id)
        H.equal(policy.auto, true)
        zone:Assign(pig)
        local item = S.entity("log")
        item.components.inventoryitem = { owner = source, RemoveFromOwner = function(self)
            self.owner, source.components.container.slots[1] = nil, nil
            return item
        end }
        H.equal(base:StorageFor(item, pig), source)
        source.components.container.slots[1] = item
        cow.x = source.x
        local bag = cow.components.inventory
        bag.GiveItem = function(self, cargo) self.itemslots[1] = cargo return true end
        H.equal(base:JobFor(cow).outpost, true)
        policy.auto = false
        H.equal(outpost.Load(base, cow, source), false)
        policy.auto, policy.reserve = true, 1
        H.equal(outpost.Load(base, cow, source), false)
        policy.reserve = 0
        chest.components.container.slots[1] = S.entity("rocks")
        H.equal(outpost.Load(base, cow, source), false)
        H.equal(source.components.container.slots[1], item)
        chest.components.container.slots[1] = nil
        H.equal(outpost.Load(base, cow, source), true)
        H.equal(base:JobFor(cow).target, chest)
        H.equal(bag.itemslots[1], item)
        H.equal(source.components.container.slots[1], nil)
        routes.Handle(base, owner, "route_source", "next", zone.id)
        H.equal(policy.auto, false)
        H.equal(zone.source, nil)
    end)
end)
