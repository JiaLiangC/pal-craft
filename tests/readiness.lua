local H = require("harness")
local S = require("support")
local balance = require("palcraft/balance")
local readiness = require("palcraft/readiness")

local function camp()
    S.reset()
    package.loaded["palcraft/logistics"] = nil
    local owner, pet, inst = S.player(), S.pet(), S.entity("pc_dark_terminal")
    AllPlayers = { owner }
    local base = { inst = inst, workers = { [pet] = true }, radius = 36, owner = owner.userid, level = 2 }
    inst.components.pal_base_terminal = base
    local registry = require("palcraft/registry")
    registry.AddBase(inst)
    pet.pal_species = require("palcraft/species").Get("hound")
    local c = pet.components
    c.pal_companion.owner, c.pal_companion._player = owner.userid, owner
    c.pal_worker.base, c.pal_worker.followonly = inst, false
    c.pal_upkeep = { data = balance.Clean() }
    c.pal_sanity = { hunger = 100, overwork = 0, CanAct = function() return true end, IsShadow = function() return false end }
    c.pal_career = { profile = { id = "my_guard" }, DutyAvailable = function() return true end,
        AddMetric = function() end, Emote = function() end }
    registry.IndexCareer(pet, "my_guard")
    local crate = S.entity("pc_pal_supply_crate")
    crate.components.pal_storage_owner = { owner = owner.userid, auto = true, id = "supplies" }
    local slots = {}
    crate.components.container = { slots = slots }
    base.candidates = { crate }
    local function stock()
        for _, name in ipairs({ "log", "log", "rocks", "cutgrass", "cutgrass" }) do
            slots[#slots + 1] = S.entity(name)
        end
    end
    return base, owner, pet, stock, crate
end

H.test("everyday animals no longer need a maintenance kit for first release", function()
    for _, name in ipairs({ "pigman", "bunnyman", "mole", "rocky", "beefalo", "spider_warrior" }) do
        H.equal(balance.Species(name).license, nil)
        H.equal(balance.Species(name).maintenance, nil)
    end
    H.equal(balance.Species("rook").maintenance.pc_pal_toolkit, 1)
    H.equal(balance.Species("firehound").maintenance.pc_pal_spiritfeed, 1)
end)

H.test("guards pay authorized stores once, save carried supplies, and use a single hunger rate", function()
    local base, owner, pet, stock, crate = camp()
    local c = pet.components
    stock()
    stock()
    H.equal(readiness.Snapshot(base).stock, 2)
    c.pal_worker.returning = true
    readiness.Tick(pet, .25)
    H.equal(readiness.CanPatrol(pet), false)
    H.equal(readiness.Snapshot(base).stock, 2)
    c.pal_worker.returning = nil
    H.near(readiness.HungerMultiplier(pet), 1.8)
    H.near(readiness.CombatMultiplier(pet), 1)
    readiness.Tick(pet, .25)
    H.near(c.pal_upkeep.data.kit, .75)
    H.near(readiness.CombatMultiplier(pet), 1.1)
    H.equal(readiness.Snapshot(base).stock, 1)
    c.pal_upkeep.data = balance.Clean(c.pal_upkeep.data)
    c.pal_worker.job = { kind = "guard" }
    H.near(readiness.HungerMultiplier(pet), 2)
    c.combat.target = S.entity("hound")
    H.near(readiness.HungerMultiplier(pet), 3)
    readiness.Tick(pet, .25)
    H.near(c.pal_upkeep.data.kit, .25)
    H.equal(readiness.Snapshot(base).stock, 1)
    pet.pal_species = require("palcraft/species").Get("spider_warrior")
    H.near(readiness.HungerMultiplier(pet), 3.5)
    H.equal(balance.Clean({version = 2, kit = 1.2}), nil)
    H.equal(balance.Clean({version = 2, kit_shortage = 0 / 0}), nil)
    crate.components.pal_storage_owner.auto = false
    H.equal(readiness.Snapshot(base).stock, 0)
    H.equal(owner._ration_stock.count, 40)
end)

H.test("policies are owner-only, lower supplies halt patrols but leave self-defense and recovery", function()
    local base, owner, pet, stock = camp()
    local c = pet.components
    readiness.Handle(base, S.player("KU_guest"), "readiness_set", "full")
    H.equal(readiness.Clean(base.readiness), "normal")
    readiness.Handle(base, owner, "readiness_set", "full")
    H.near(readiness.Snapshot(base).daily, 2.5)
    readiness.Tick(pet, .4)
    H.equal(readiness.CanPatrol(pet), false)
    H.equal(readiness.Snapshot(base).alert ~= nil, true)
    local threat = S.entity("hound", 1)
    threat.components.combat = {}
    H.equal(require("palcraft/rules").CanFight(pet, threat), false)
    pet:PushEvent("attacked", {attacker = threat})
    H.equal(c.combat.target, threat)
    c.combat.target = nil
    stock()
    readiness.Tick(pet, .1)
    H.equal(readiness.CanPatrol(pet), true)
    H.near(readiness.CombatMultiplier(pet), 1.35)
    readiness.Tick(pet, .1)
    H.near(c.pal_sanity.overwork, .1)
    readiness.Handle(base, owner, "readiness_set", "rest")
    H.equal(readiness.CanPatrol(pet), false)
    H.near(readiness.HungerMultiplier(pet), .6)
    local remaining = c.pal_upkeep.data.kit
    readiness.Tick(pet, .25)
    H.near(c.pal_upkeep.data.kit, remaining)
    H.near(readiness.CombatMultiplier(pet), 1)
    readiness.Handle(base, owner, "readiness_set", "high")
    H.near(readiness.Snapshot(base).daily, 1.5)
    c.health.currenthealth = 15
    H.equal(readiness.CanPatrol(pet), false)
    readiness.Tick(pet, .5)
    H.near(c.health.currenthealth, 25)
    c.pal_sanity.hunger = 45
    readiness.Tick(pet, .5)
    H.near(c.health.currenthealth, 25)
end)

H.test("convoy guards follow local carriers and cannot withdraw from a distant base", function()
    local base, owner, pet, stock = camp()
    local c = pet.components
    local carrier = S.pet()
    carrier.components.pal_worker.base = base.inst
    carrier.components.pal_worker.job = { kind = "deliver" }
    base.workers[carrier] = true
    readiness.Handle(base, owner, "readiness_escort", "my_guard")
    H.equal(readiness.Escort(pet), carrier)
    H.equal(readiness.Anchor(pet), carrier)
    stock()
    carrier.x, pet.x = 90, 91
    local threat = S.entity("hound", 91)
    threat.components.combat = {}
    H.equal(require("palcraft/rules").CanFight(pet, threat), true)
    readiness.Tick(pet, .1)
    H.equal(readiness.CanPatrol(pet), false)
    H.equal(readiness.Snapshot(base).stock, 1)
    carrier.components.pal_worker.base = nil
    H.equal(readiness.Escort(pet), nil)
    pet.x = 0
    readiness.Tick(pet, .1)
    H.equal(readiness.Snapshot(base).stock, 0)
    H.equal(readiness.CanPatrol(pet), true)
    c.pal_worker.base, c.pal_worker.followonly = nil, true
    H.near(readiness.HungerMultiplier(pet), 2.5)
    H.near(readiness.CombatMultiplier(pet), 1.1)
    stock()
    pet.x, owner.x = 90, 91
    readiness.Tick(pet, 1)
    readiness.Tick(pet, .1)
    H.near(readiness.CombatMultiplier(pet), 1)
    H.equal(readiness.Snapshot(base).stock, 1)
end)
