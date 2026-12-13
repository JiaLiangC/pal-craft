local H, S = require("harness"), require("support")
H.test("follower slots use the highest owned base in this shard, not allied bases", function()
    S.reset()
    local r, tuning = require("palcraft/registry"), require("palcraft/tuning")
    local old = tuning.COMPANION_LIMIT
    tuning.COMPANION_LIMIT = 25
    local base = S.entity("pc_dark_terminal")
    base.components.pal_base_terminal = { level = 5, owner = "KU_test" }
    r.AddBase(base)
    H.equal(r.FollowerLimit("KU_other"), 1)
    H.equal(r.FollowerLimit("KU_test"), 5)
    base.components.pal_base_terminal.level = 2
    H.equal(r.FollowerLimit("KU_test"), 2)
    tuning.COMPANION_LIMIT = old
    H.equal(r.FollowerLimit("KU_test"), 1)
end)

H.test("cargo recall needs confirmation and a late pickup cancels it", function()
    S.reset()
    local player, pet = S.player(), S.pet()
    pet.components.pal_companion:ApplyRecord(S.data())
    local _, capture = S.sphere(player)
    local bag = { slots = { S.entity("log") }, DropEverything = function(self) self.slots = {} end }
    pet.components.container = bag
    local recall = require("palcraft/recall")
    local ask = recall.Ask
    recall.Ask = function(p, target, component, loads, manifest)
        p._pc_recall = { serial = 1, pet = target, capture = component, manifest = manifest, until_time = 30 }
    end
    H.equal(capture:Throw(player, pet), true)
    recall.Resolve(player, 1, "cancel")
    H.equal(pet:IsValid(), true)
    H.equal(capture:Throw(player, pet), true)
    recall.Resolve(player, 1, "drop")
    bag.slots[2] = S.entity("twigs")
    capture:Land(false)
    H.equal(capture.record, nil)
    H.equal(#bag.slots, 2)
    H.equal(capture:Throw(player, pet), true)
    recall.Resolve(player, 1, "drop")
    recall.Ask = ask
    capture:Land(false)
    H.equal(pet:IsValid(), false)
    H.equal(#bag.slots, 0)
end)

H.test("quick commands reject strangers and distant owners before changing state", function()
    S.reset()
    local p, pet = S.player(), S.pet()
    pet.components.pal_companion:ApplyRecord(S.data())
    pet.components.pal_sanity = { IsShadow = function() return false end }
    local w = pet.components.pal_worker
    function w:SetStandby(value) self.standby = value end
    local q = require("palcraft/quick")
    q.Handle(S.player("KU_other"), pet, "stay")
    H.equal(w.standby, nil)
    p.x = 12
    q.Handle(p, pet, "stay")
    H.equal(w.standby, nil)
    p.x = 1
    q.Handle(p, pet, "stay")
    H.equal(w.standby, true)
end)

local function fieldScenario(fn)
    S.reset()
    local player, pet = S.player(), S.pet()
    pet.components.pal_companion:ApplyRecord(S.data())
    pet.pal_species = require("palcraft/species").Get("pigman")
    pet.components.pal_sanity = { hunger = 80, sanity = 70, IsShadow = function() return false end }
    pet.components.pal_career = {
        profile = {id = "pal-orders", duty_role = "chop"},
        Name = function() return "test" end,
        StatusText = function() return "waiting" end,
        DutySnapshot = function() return { label = "work" } end,
    }
    local w = pet.components.pal_worker
    w.standby = true
    function w:SetStandby(value) self.standby, self.quick = value, nil end
    function w:CanTakeOrder() return not self.reason, self.reason end
    function w:LoadCount() return self.amount or 0 end
    function w:InterruptRest() self.awake = true end
    local previous, previousActions = TheSim, ACTIONS
    ACTIONS = { CHOP = {} }
    local targets = {}
    TheSim = { FindEntities = function() return targets end }
    local ok, reason = pcall(fn, player, pet, w, targets, require("palcraft/quick"))
    TheSim, ACTIONS = previous, previousActions
    if not ok then error(reason) end
end

H.test("field menu explains missing supplies and never interrupts a failed selection", function()
    fieldScenario(function(player, pet, w, targets, quick)
        local inv = player.components.inventory
        for _, item in pairs(inv.itemslots) do inv:RemoveItem(item) end
        local menu = quick.Snapshot(player, pet)
        H.equal(menu.blocked.feed ~= nil, true)
        H.equal(menu.blocked.chop ~= nil, true)
        H.equal(menu.blocked.area, nil)
        H.equal(menu.blocked.duty ~= nil, true)
        w.reason = "needs food"
        H.equal(quick.Snapshot(player, pet).blocked.area, w.reason)
        H.equal(quick.Handle(player, pet, "chop"), w.reason)
        w.reason = nil
        quick.StartAt(player, pet, "chop", 0, 0, 4)
        H.equal(w.standby, true)
        H.equal(w.quick, nil)
    end)
end)

H.test("a valid nearby forest order wakes standby while retaining the permanent job", function()
    fieldScenario(function(player, pet, w, targets, quick)
        local tree = S.entity("evergreen", 8)
        targets[1] = tree
        tree.tags.tree = true
        tree.components.growable = { stage = 3 }
        tree.components.workable = { CanBeWorked = function() return true end, GetWorkAction = function() return ACTIONS.CHOP end }
        quick.StartAt(player, pet, "chop", 25, 0, 4)
        quick.StartAt(player, pet, "chop", 0, 0, 99)
        quick.StartAt(player, pet, "chop", 0/0, 0, 4)
        quick.StartAt(S.player("KU_other"), pet, "chop", 0, 0, 4)
        H.equal(w.quick, nil)
        quick.StartAt(player, pet, "chop", 8, 0, 4)
        H.equal(w.quick.target, tree)
        H.equal(w.quick.area.radius, 16)
        H.equal(w.standby, false)
        H.equal(w.awake, true)
        H.equal(pet.components.pal_career.profile.duty_role, "chop")
    end)
end)

H.test("quick work ranges are independent of skills and reject stale resets", function()
    fieldScenario(function(player, pet, w, targets, quick)
        package.loaded["components/pal_career"] = nil
        package.loaded["components/pal_workplace"] = nil
        local home = S.entity("pc_dark_terminal")
        local base = { id = "base-range", owner = player.userid, radius = 80, inst = home, Dispatch = function() end }
        home.components.pal_base_terminal = base
        require("palcraft/registry").AddBase(home)
        w.base = home
        pet.components.pal_sanity.hunger = 100
        function w:NightRestDue() return false end
        local career = require("components/pal_career")(pet)
        pet.components.pal_career = career
        local sign = S.entity("pc_pal_workpost", 120)
        local zone = require("components/pal_workplace")(sign)
        sign.components.pal_workplace = zone
        zone.builder, zone.base, zone.route_name = player.userid, base.id, "North"
        zone.primary[1], zone.forest_mode = "pal-existing", "protect"
        local menu = quick.Snapshot(player, pet)
        H.equal(#menu.sites, 1)
        H.equal(menu.sites[1].role, nil)
        quick.Handle(player, pet, "duty", "chop")
        quick.Handle(player, pet, "site", zone.id)
        H.equal(career.profile.duty_role, "chop")
        H.equal(career.profile.station, zone.id)
        quick.Handle(player, pet, "auto")
        H.equal(career.profile.station, zone.id)
        quick.Handle(player, pet, "duty", "chop")
        quick.Handle(player, pet, "clear_area", "old-id")
        H.equal(career.profile.station, zone.id)
        quick.Handle(player, pet, "clear_area", zone.id)
        H.equal(career.profile.station, nil)
        H.equal(career.profile.duty_role, "chop")
        H.equal(#zone.primary, 1)
    end)
end)

H.test("camp orders check live authorization and never open a distant pack", function()
    fieldScenario(function(player, pet, w, targets, quick)
        local home = S.entity("pc_dark_terminal")
        home.components.pal_base_terminal = { id = "base-quick", owner = player.userid, radius = 100, inst = home }
        require("palcraft/registry").AddBase(home)
        package.loaded["palcraft/management"] = nil
        pet.components.container = { Open = function() error("remote bag access") end }
        w.base, w.standby, pet.x = home, false, 200
        quick.Handle(player, pet, "bag", "", "base-quick")
        quick.Handle(player, pet, "follow", "", "base-quick")
        H.equal(w.base, home)
        player.x = 13
        quick.Handle(player, pet, "stay", "", "base-quick")
        H.equal(w.standby, false)
        player.x = 0
        quick.Handle(player, pet, "stay", "", "base-quick")
        H.equal(w.standby, true)
    end)
end)
