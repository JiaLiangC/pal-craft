local H = require("harness")
local S = require("support")

local function setup()
    S.reset()
    STRINGS = { NAMES = { LOG = "木头", TREASURECHEST = "木箱" } }
    local player = S.player("KU_owner")
    AllPlayers = { player }
    local inst = S.entity("pc_dark_terminal")
    local base = { inst = inst, owner = player.userid, id = "test-base", level = 1, members = {},
        radius = 32, workers = {}, candidates = {} }
    inst.components.pal_base_terminal = base
    require("palcraft/registry").AddBase(inst)
    return base, player, require("palcraft/logistics"), require("palcraft/economy")
end

local function chest(owner, prefab, x)
    local inst = S.entity(prefab or "treasurechest", x or 2)
    local container = { slots = {}, GetNumSlots = function() return 9 end,
        CanAcceptCount = function() return 40 end }
    inst.components.container = container
    inst.components.pal_storage_owner = require("components/pal_storage_owner")(inst)
    if prefab == "pc_pal_supply_crate" or prefab == "pc_pal_workshop" then
        package.loaded["components/pal_supply"] = nil
        inst.components.pal_supply = require("components/pal_supply")(inst)
    end
    if owner then inst:PushEvent("onbuilt", { builder = owner }) end
    function container:GiveItem(item)
        self.slots[item.GUID] = item
        item.components.inventoryitem = { owner = inst, RemoveFromOwner = function(component)
            self.slots[item.GUID] = nil
            component.owner = nil
            return item
        end }
        return true
    end
    return inst, inst.components.pal_storage_owner
end
H.test("world rename checks ownership and distance on save, without requiring a terminal", function()
    local _, owner = setup()
    local places = require("palcraft/place_names")
    local box, storage = chest(owner, "pc_pal_storage", 75)
    local sign = S.entity("pc_pal_workpost", 76)
    sign.components.pal_workplace = { inst = sign, builder = owner.userid, id = "post-1000" }
    owner.x = 76
    for _, inst in ipairs({box, sign}) do
        local c = places.CanRename(owner, inst)
        H.equal(c ~= nil, true)
        local stranger = S.player("KU_other")
        stranger.x = 76
        H.equal(places.CanRename(stranger, inst), nil)
        local function begin()
            owner._pc_rename = {token = 1, id = c.id, inst = inst, label = places.Name(c)}
        end
        begin()
        owner.x = 0
        places.SaveNearby(owner, 1, "too far")
        owner.x = 76
        H.equal(places.Name(c) == "too far", false)
        begin()
        places.SaveNearby(owner, 1, "北林")
        places.SaveNearby(owner, 1, "stale")
        H.equal(places.Name(c), "北林")
    end
    H.equal(storage:OnSave().box_name, "北林")
    H.equal(sign.components.pal_workplace.route_name, "北林")
end)

local function add(inst, prefab, count)
    for _ = 1, count do inst.components.container:GiveItem(S.entity(prefab)) end
end

H.test("chest names persist, replicate and stay tied to the original warehouse", function()
    local base, owner, logistics = setup()
    local a, first = chest(owner, "pc_pal_storage", 4)
    local _, second = chest(owner, "pc_pal_storage", -4)
    local names = require("palcraft/place_names")
    local list = logistics.Snapshot(base).warehouses
    H.equal(list[1].location ~= list[2].location, true)
    H.equal(names.Name(first):find(first.id:sub(-4), 1, true) ~= nil, true)
    local renamed
    a._pc_place_name = {set = function(_, value) renamed = value end}
    logistics.Handle(base, owner, "warehouse_name", "  海边木材箱  ", first.id)
    H.equal(renamed, "海边木材箱")
    local guest = S.player("KU_friend")
    base.members[guest.userid] = true
    logistics.Handle(base, guest, "warehouse_name", "other", first.id)
    for _, bad in ipairs({" ", "　", "x\ny", string.rep("箱", 13), string.char(228,184)}) do
        logistics.Handle(base, owner, "warehouse_name", bad, first.id)
    end
    local saved = first:OnSave()
    first.box_name = nil
    first:OnLoad(saved)
    H.equal(first.box_name, "海边木材箱")
    H.equal(second.box_name, nil)
    H.equal(logistics.Find(base, first.id), a)
    H.equal(names.Short("海边木材箱", 3), "海边木…")
end)

H.test("warehouse rules are personal, local, bounded and saved independently of the chest contents", function()
    local base, owner, logistics = setup()
    local guest = S.player("KU_guest")
    base.members[guest.userid] = true
    local store, settings = chest(owner)
    local old, legacy = chest(nil)
    local outsider = chest(S.player("KU_stranger"))
    local far = chest(owner, "treasurechest", 50)
    H.equal(#logistics.Warehouses(base), 2)
    H.equal(logistics.Find(base, logistics.ID(outsider)), nil)
    H.equal(logistics.Find(base, logistics.ID(far)), nil)
    H.equal(logistics.Find(base, settings.id), store)
    logistics.Handle(base, owner, "warehouse_auto", "", legacy.id)
    H.equal(legacy.auto, false)
    H.equal(logistics.AllowsWithdrawal(base, old), false)
    logistics.Handle(base, guest, "warehouse_auto", "", settings.id)
    H.equal(settings.auto, false)
    logistics.Handle(base, owner, "warehouse_auto", "", settings.id)
    logistics.Handle(base, owner, "warehouse_filter", "wood", settings.id)
    logistics.Handle(base, owner, "warehouse_limit", "8", settings.id)
    logistics.Handle(base, owner, "warehouse_reserve", "4", settings.id)
    logistics.Handle(base, owner, "warehouse_limit", "-50", settings.id)
    logistics.Handle(base, owner, "warehouse_filter", "bad", settings.id)
    add(store, "log", 6)
    local wood = S.entity("log")
    wood.components.stackable = { StackSize = function() return 10 end }
    H.equal(logistics.Accepts(base, store, S.entity("rocks")), false)
    H.equal(logistics.Priority(store, wood), 500)
    local ok, room = logistics.Accepts(base, store, wood)
    H.equal(ok, true)
    H.equal(room, 2)
    H.equal(logistics.Available(base, store, "log"), 2)
    H.equal(logistics.Stock(base, "log"), 6)
    local saved = settings:OnSave()
    store:Remove()
    local restored, loaded = chest(nil)
    loaded:OnLoad(saved)
    H.equal(logistics.Find(base, settings.id), restored)
    H.equal(loaded.filter, "wood")
    H.equal(loaded.auto, true)
    H.equal(loaded.limit, 8)
    H.equal(loaded.reserve, 4)
    logistics.Handle(base, owner, "warehouse_filter", "closed", loaded.id)
    H.equal(logistics.Accepts(base, restored, wood), false)
    H.equal(#logistics.Snapshot(base).warehouses, 2)
end)

H.test("automation consumes only shared stock above each floor and never dips into the player's bag", function()
    local base, owner, logistics, economy = setup()
    local first, a = chest(owner, "pc_pal_supply_crate", 1)
    local second, b = chest(owner)
    add(first, "pc_pal_ration", 6)
    add(second, "pc_pal_ration", 8)
    a.reserve, b.reserve = 4, 4
    local prefab = "pc_pal_ration"
    H.equal(economy.Count(economy.Sources(owner.userid, base.inst), prefab), 2)
    H.equal(economy.Count(economy.Sources(owner.userid, owner), prefab), 0)
    H.equal(economy.Count(economy.ExplicitSources(owner.userid, base.inst), prefab), 42)
    H.equal(economy.Spend(owner.userid, { [prefab] = 3 }, base.inst), false)
    H.equal(owner._ration_stock.count, 40)
    H.equal(base.ledger, nil)
    b.auto = true
    local sources = economy.Sources(owner.userid, base.inst)
    H.equal(economy.Count(sources, prefab), 6)
    H.equal(economy.SpendSources(sources, { [prefab] = 6 }), true)
    H.equal(economy.Count(sources, prefab), 0)
    H.equal(logistics.Stock(base, prefab), 8)
    H.equal(base.ledger[1].used[prefab], 6)
    H.equal(economy.SpendExplicit(owner.userid, { [prefab] = 1 }, base.inst), true)
    H.equal(owner._ration_stock.count, 39)
    b.reserve, b.auto = 0, false
    H.equal(economy.SpendSources(sources, { [prefab] = 1 }), false)
    H.equal(base.ledger[1].used[prefab], 7)
end)

H.test("workshop counts finished goods in authorized stores and leaves the planting reserve alone", function()
    local base, owner, logistics = setup()
    local store, settings = chest(owner, "pc_pal_supply_crate")
    local workshop = chest(owner, "pc_pal_workshop")
    package.loaded["components/pal_autosupply"] = nil
    local production = require("components/pal_autosupply")(workshop)
    workshop.components.pal_autosupply = production
    production:SetTarget("pc_pal_ration", 4)
    add(store, "pc_pal_ration", 4)
    add(store, "berries", 3)
    add(store, "seeds", 6)
    production:Tick(1)
    H.equal(production.recipe, nil)
    H.equal(production:GetStatus().available.pc_pal_ration, 4)
    settings.auto = false
    production:Tick(1)
    H.equal(production.recipe, nil)
    H.equal(production:GetStatus().available.pc_pal_ration, 0)
    settings.auto = true
    production:SetTarget("pc_pal_ration", 8)
    production:Tick(1)
    H.equal(production.recipe, "ration")
    H.equal(logistics.Stock(base, "seeds"), 3)
    H.equal(logistics.Stock(base, "berries"), 0)
    H.equal(base.ledger[1].used.seeds, 3)
    H.equal(base.ledger[1].used.berries, 3)
    H.equal(production:Accepts("rocks"), false)
    production.enabled = false
    H.equal(production:Accepts("berries"), false)
end)

H.test("ledger groups successful inventory movements by game day and forgets stale or malformed entries", function()
    local base, _, logistics = setup()
    for day = 1, 8 do
        TheWorld.state.cycles = day - 1
        logistics.Record(base, "received", "log", 2)
        logistics.Record(base, "received", "log", 3)
        logistics.Record(base, "produced", "cutstone", 1)
    end
    logistics.Record(base, "used", "wrong key", 99)
    logistics.Record(base, "used", "log", -1)
    logistics.Record(base, "invalid", "log", 3)
    local saved = logistics.CleanLedger(base.ledger)
    H.equal(#saved, 7)
    H.equal(saved[1].day, 8)
    H.equal(saved[7].day, 2)
    H.equal(saved[1].received.log, 5)
    H.equal(saved[1].produced.cutstone, 1)
    H.equal(next(saved[1].used), nil)
    base.ledger[1].received.log = 100
    H.equal(saved[1].received.log, 5)
    saved[1].received.log = math.huge
    H.equal(logistics.CleanLedger(saved)[1].received.log, nil)
    TheWorld.state.cycles = 14
    H.equal(#logistics.Snapshot(base).history, 0)
    logistics.Record(base, "used", "berries", 1)
    H.equal(#base.ledger, 1)
    H.equal(logistics.Snapshot(base).history[1].used_count, 1)
end)

H.test("field staging stays separate from home stock and excludes unowned and foreign chests", function()
    local base, owner, logistics = setup()
    local sign = S.entity("pc_pal_workpost", 100)
    local near = chest(owner, "treasurechest", 101)
    local far = chest(owner, "dragonflychest", 112)
    chest(owner, "treasurechest", 113)
    chest(nil, "treasurechest", 102)
    chest(owner, "pc_pal_supply_crate", 102)
    local other = chest(S.player("KU_visitor"), "dragonflychest", 100)
    add(near, "log", 3)
    local fields = logistics.FieldStorage(base, sign)
    H.equal(#fields, 2)
    H.equal(fields[1], near)
    H.equal(fields[2], far)
    H.equal(logistics.Stock(base, "log"), 0)
    H.equal(logistics.Accepts(base, near, S.entity("log")), false)
    H.equal(logistics.FieldAccepts(base, sign, near, S.entity("log")), true)
    H.equal(logistics.FieldAccepts(base, sign, other, S.entity("log")), false)
    local second = S.entity("pc_dark_terminal", 101)
    second.components.pal_base_terminal = { inst = second, id = "other-base", radius = 4, owner = base.owner }
    require("palcraft/registry").AddBase(second)
    H.equal(#logistics.FieldStorage(base, sign), 1)
    H.equal(logistics.FieldAccepts(base, sign, near, S.entity("log")), false)
end)
