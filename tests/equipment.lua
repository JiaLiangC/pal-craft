local H, S = require("harness"), require("support")
local marks = require("palcraft/imprints")
local data = require("palcraft/bond_data")

local function setup(kind)
    S.reset()
    local owner, pet, building = S.player(), S.pet(), S.entity("pc_dark_terminal")
    AllPlayers = { owner }
    local base = {inst = building, workers = {[pet] = true}, radius = 40, owner = owner.userid, level = 1}
    building.components.pal_base_terminal = base
    require("palcraft/registry").AddBase(building)
    pet.pal_species = require("palcraft/species").Get(kind)
    local c = pet.components
    c.pal_companion.owner, c.pal_worker.base, c.pal_worker.followonly = owner.userid, building, false
    c.pal_upkeep = { data = require("palcraft/balance").Clean() }
    c.pal_sanity = { hunger = 90, IsShadow = function() return false end, CanAct = function() return true end }
    c.pal_bond = require("components/pal_bond")(pet)
    local store = S.entity("pc_pal_supply_crate")
    store.components.pal_storage_owner = { owner = owner.userid, auto = true, id = "box" }
    store.components.container = {slots = {}}
    base.candidates = { store }
    local function supply(cost)
        for id, count in pairs(cost) do
            for _ = 1, count do table.insert(store.components.container.slots, S.entity(id)) end
        end
    end
    return pet, owner, base, store, supply
end

H.test("imprints require valid traits, owner, materials, level and a fresh rank token", function()
    local pet, owner, base, store, supply = setup("pigman")
    local state = pet.components.pal_bond.data
    supply(marks.Specs.craft.prices[1])
    marks.Imprint(pet, base, S.player("KU_other"), "craft1")
    marks.Imprint(pet, base, owner, "ward1")
    marks.Imprint(pet, base, owner, "craft3")
    H.equal(state.craft, nil)
    H.equal(state.ward, nil)
    H.equal(base.ledger, nil)
    marks.Imprint(pet, base, owner, "craft1")
    H.equal(state.craft, 1)
    H.equal(state.charge, 1)
    H.equal(base.ledger[1].used.log, 4)
    supply(marks.Specs.craft.prices[1])
    supply(marks.Specs.craft.prices[2])
    marks.Imprint(pet, base, owner, "craft1")
    marks.Imprint(pet, base, owner, "craft2")
    H.equal(base.ledger[1].used.log, 4)
    H.equal(state.craft, 1)
    state.xp = 300
    marks.Imprint(pet, base, owner, "craft2")
    H.equal(state.craft, 2)
    H.equal(base.ledger[1].used.boards, 2)
    state.xp = 600
    marks.Imprint(pet, base, owner, "craft3")
    H.equal(state.craft, 2)
    H.equal(base.ledger[1].used.boards, 2)
end)

H.test("craft charge pays only from permitted warehouse stock while doing real work", function()
    local pet, owner, base, store, supply = setup("pigman")
    local state, day = pet.components.pal_bond.data, require("palcraft/calendar").SecondsPerDay()
    state.craft, state.charge = 3, 0
    local policy = store.components.pal_storage_owner
    supply(marks.Upkeep)
    local time = 0
    GetTime = function() return time end
    policy.auto = false
    H.equal(marks.Work(pet, "chop", day), 1)
    policy.auto, policy.reserve, time = true, 1, 11
    H.equal(marks.Work(pet, "chop", day), 1)
    policy.reserve, time = 0, 22
    H.equal(marks.Work(pet, "guard", day), 1)
    H.equal(base.ledger, nil)
    H.near(marks.Work(pet, "chop", day/4), 1.45)
    H.near(state.charge, .75)
    H.equal(data.Carry(pet), 11)
    H.equal(base.ledger[1].used.log, 2)
    H.equal(base.ledger[1].used.rocks, 1)
    H.equal(base.ledger[1].used.flint, 1)
    H.near(marks.Work(pet, "deliver", day*.75), 1.45)
    H.equal(data.Carry(pet), 8)
    H.equal(marks.Work(pet, "haul", 1), 1)
end)

H.test("guard marks use existing paid readiness, cap reductions and never duplicate kit spend", function()
    local pet, owner, base = setup("hound")
    local c = pet.components
    local armor
    c.health.externalabsorbmodifiers = {SetModifier = function(_, _, amount) armor = amount end,
        RemoveModifier = function() armor = nil end}
    H.near(marks.Combat(pet), 1)
    c.pal_bond.data.ward = 3
    H.near(marks.Combat(pet), 1.15)
    marks.Armor(pet)
    H.near(armor, .05)
    c.pal_upkeep.data.kit = .75
    H.near(marks.Combat(pet), 2)
    marks.Armor(pet)
    H.near(armor, .3)
    H.near(c.pal_upkeep.data.kit, .75)
    H.equal(base.ledger, nil)
    base.readiness = "rest"
    H.near(marks.Combat(pet), 1.15)
    c.pal_companion.owner = nil
    marks.Armor(pet)
    H.equal(armor, nil)
end)

H.test("sphere records preserve bound ranks and charge while malformed upgrades fail closed", function()
    local record = require("palcraft/record")
    local saved = S.data()
    saved.species = "pigman"
    saved.bond = { version = 1, xp = 650, trust = 30, craft = 3, charge = .28 }
    local clean = record.Validate(saved)
    H.equal(clean.bond.craft, 3)
    H.near(clean.bond.charge, .28)
    saved.bond.charge = 1.2
    H.equal(record.Validate(saved), nil)
    saved.bond.charge, saved.bond.craft = 1, 1.5
    H.equal(record.Validate(saved), nil)
    saved.bond.craft, saved.bond.ward = nil, 4
    H.equal(record.Validate(saved), nil)
end)
