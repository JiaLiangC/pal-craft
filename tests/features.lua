local H = require("harness")
local S = require("support")
local records = require("palcraft/record")
local traits = require("palcraft/traits")

H.test("version one records migrate with full initial hunger and sanity", function()
    local data = records.Validate(S.data())
    H.equal(data.version, 3)
    H.equal(data.hunger, 100)
    H.equal(data.sanity, 100)
    H.equal(#data.traits, 0)
end)

H.test("genetics accepts four distinct slots and rejects duplicates or unknown traits", function()
    H.equal(traits.Clean({ "nimble", "nimble" }), nil)
    H.equal(traits.Clean({ "unknown" }), nil)
    H.equal(traits.Clean({ "nimble", "glutton", "fragile", "picky", "planar" }), nil)
    H.equal(#traits.Clean({ "nimble", "glutton", "fragile", "planar" }), 4)
    for _ = 1, 20 do
        local offspring = traits.Breed({ "shadowworker", "nimble" }, { "perpetual", "picky" })
        H.equal(traits.Clean(offspring) ~= nil, true)
    end
end)

H.test("records preserve breakdown time and reject unbounded needs or strike data", function()
    local data = S.data()
    data.version, data.hunger, data.sanity, data.breakdown, data.strike = 2, 12, 0, 43, 8
    local clean = records.Validate(data)
    H.equal(clean.breakdown, 43)
    H.equal(clean.strike, 8)
    data.strike = 100
    H.equal(records.Validate(data), nil)
    data.strike, data.hunger = 0, -1
    H.equal(records.Validate(data), nil)
end)

H.test("work mode tables retain the requested speed, hunger and sanity tradeoffs", function()
    local modes = require("palcraft/tuning").MODES
    H.near(modes[1].speed, 0.8)
    H.near(modes[1].sanity, 24)
    H.near(modes[2].sanity, -12)
    H.near(modes[3].speed, 1.6)
    H.near(modes[3].hunger, 1.8)
    H.near(modes[3].sanity, -48)
end)

H.test("species cover both capture tiers and the dual elemental mutation", function()
    local species = require("palcraft/species")
    H.equal(species.FromWild("grassgekko").tier, 1)
    H.equal(species.FromWild("otter").skills.harvest, 3)
    H.equal(species.FromWild("rocky").tier, 2)
    H.equal(species.FromWild("deerclops"), nil)
    H.equal(species.FromWild("frostfirehound"), nil)
    H.equal(species.Get("frostfirehound").skills.kindle, 2)
    H.equal(species.Get("frostfirehound").skills.cool, 2)
end)

local function workplace_world()
    S.reset()
    for _, name in ipairs({ "pal_worker", "pal_career", "pal_workplace", "pal_base_terminal" }) do
        package.loaded["components/" .. name] = nil
    end
    local function netvar()
        return { set = function(self, value) self.current = value end }
    end
    local function base()
        local inst = S.entity("pc_base_terminal")
        inst._pal_mode = netvar()
        inst.components.pal_base_terminal = require("components/pal_base_terminal")(inst)
        inst.components.pal_base_terminal.owner = "KU_test"
        inst.components.pal_base_terminal.nextscan = math.huge
        return inst
    end
    local function pet(kind)
        local inst = S.pet()
        inst.pal_species = require("palcraft/species").Get(kind or "penguin")
        inst._pal_followonly = netvar()
        inst.components.pal_companion.owner = "KU_test"
        inst.components.locomotor = { Stop = function() end, GoToPoint = function() end }
        inst.components.pal_genetics = require("components/pal_genetics")(inst)
        inst.components.pal_worker = require("components/pal_worker")(inst)
        inst.components.pal_sanity = require("components/pal_sanity")(inst)
        inst.components.pal_career = require("components/pal_career")(inst)
        inst.components.pal_career.stretched = true
        inst.components.pal_career.profile.personality = "hardy"
        inst.sg = {
            currentstate = { name = "idle" },
            HasStateTag = function(self, tag)
                return (tag == "idle" and self.currentstate.name == "idle")
                    or ((tag == "busy" or tag == "palworking") and self.currentstate.name == "work")
            end,
            GoToState = function(self, name) self.currentstate = { name = name } end,
        }
        return inst
    end
    return base, pet
end

H.test("a returning primary reclaims a cooling post from its reserve", function()
    local newbase, newpet = workplace_world()
    local base, primary, reserve = newbase(), newpet(), newpet()
    local terminal = base.components.pal_base_terminal
    local fridge = S.entity("icebox")
    fridge.tags.fridge = true
    fridge.components.container = { slots = {} }
    fridge.components.preserver = { perish_rate_multiplier = 0.5,
        SetPerishRateMultiplier = function(self, value) self.perish_rate_multiplier = value end }
    local workplace = require("components/pal_workplace")(fridge)
    fridge.components.pal_workplace = workplace
    workplace.role, workplace.base = "cool", terminal.id
    terminal.candidates = { fridge }
    for _, inst in ipairs({ primary, reserve }) do
        inst.components.pal_worker.base = base
        terminal.workers[inst] = true
    end
    H.equal(workplace:Assign(primary, false), true)
    H.equal(workplace:Assign(reserve, true), true)
    primary.components.pal_career.profile.break_left = 10
    terminal:Dispatch()
    H.equal(primary.components.pal_worker.job, nil)
    H.equal(reserve.components.pal_worker:Step(0.5), true)
    H.near(fridge.components.preserver.perish_rate_multiplier, 0)
    primary.components.pal_career.profile.break_left = 0
    H.equal(reserve.components.pal_worker:Step(0.5), false)
    H.equal(reserve.components.pal_career.status, "standby")
    H.equal(terminal.reservations[fridge], nil)
    H.equal(fridge._pal_cooler, nil)
    H.near(fridge.components.preserver.perish_rate_multiplier, 0.5)
    terminal:Dispatch()
    H.equal(primary.components.pal_worker.job.target, fridge)
    H.equal(reserve.components.pal_worker.job, nil)
end)

H.test("removing a former base does not detach workers that moved to another base", function()
    local newbase, newpet = workplace_world()
    local old, current, pet, remaining = newbase(), newbase(), newpet(), newpet()
    local worker = pet.components.pal_worker
    old.components.pal_base_terminal.workers[pet] = true
    old.components.pal_base_terminal.workers[remaining] = true
    remaining.components.pal_worker.base = old
    worker.base = current
    current.components.pal_base_terminal.workers[pet] = true
    local target = S.entity("icebox")
    worker:Assign({ kind = "cool", target = target })
    remaining.components.pal_worker:Assign({ kind = "cool", target = target })
    current.components.pal_base_terminal:Reserve(target, pet)
    old.components.pal_base_terminal:Reserve(target, remaining)
    old:Remove()
    H.equal(worker.base, current)
    H.equal(worker.job.target, target)
    H.equal(current.components.pal_base_terminal.reservations[target][pet], true)
    H.equal(remaining.components.pal_worker.base, nil)
    H.equal(remaining.components.pal_worker.job, nil)
    H.equal(old.components.pal_base_terminal.reservations[target], nil)
end)

H.test("two-slot smelting releases only the reserve displaced by a returning primary", function()
    local newbase, newpet = workplace_world()
    local base = newbase()
    local terminal = base.components.pal_base_terminal
    local furnace = S.entity("pc_pal_furnace")
    furnace.components.pal_furnace = { CanSmelt = function() return true end, Work = function() return true end }
    furnace.components.pal_workplace = require("components/pal_workplace")(furnace)
    local workplace = furnace.components.pal_workplace
    workplace.role, workplace.base, workplace.capacity = "smelt", terminal.id, 2
    terminal.candidates = { furnace }
    local primary, returning, reserve, standby = newpet("lavae"), newpet("lavae"), newpet("lavae"), newpet("lavae")
    for i, inst in ipairs({ primary, returning, reserve, standby }) do
        inst.components.pal_worker.base = base
        terminal.workers[inst] = true
        H.equal(workplace:Assign(inst, i > 2), true)
    end
    returning.components.pal_career.profile.break_left = 10
    terminal:Dispatch()
    H.equal(primary.components.pal_worker:Step(0.5), true)
    H.equal(reserve.components.pal_worker:Step(0.5), true)
    H.equal(standby.components.pal_worker.job, nil)
    returning.components.pal_career.profile.break_left = 0
    H.equal(reserve.components.pal_worker:Step(0.5), false)
    H.equal(primary.components.pal_worker:Step(0.5), true)
    terminal:Dispatch()
    H.equal(returning.components.pal_worker.job.target, furnace)
    H.equal(terminal.reservations[furnace][primary], true)
    H.equal(terminal.reservations[furnace][returning], true)
    H.equal(terminal.reservations[furnace][reserve], nil)
end)

H.test("fixed specialists can still unload cargo before returning to their post", function()
    local newbase, newpet = workplace_world()
    local base, pet = newbase(), newpet()
    local worker = pet.components.pal_worker
    worker.base = base
    local post = S.entity("icebox")
    post.components.pal_workplace = require("components/pal_workplace")(post)
    post.components.pal_workplace.role = "cool"
    post.components.pal_workplace.base = base.components.pal_base_terminal.id
    H.equal(post.components.pal_workplace:Assign(pet, false), true)
    local cargo, storage = S.entity("berries"), S.entity("treasurechest")
    cargo.components.inventoryitem = { owner = pet }
    pet.components.inventory = {
        itemslots = { cargo },
        RemoveItem = function(self, item)
            self.itemslots[1], item.components.inventoryitem.owner = nil, nil
            return item
        end,
    }
    storage.components.container = { GiveItem = function(_, item) storage.received = item return true end }
    H.equal(pet.components.pal_career:JobAllowed("deliver", storage), false)
    worker:Assign({ kind = "deliver", target = storage })
    H.equal(worker:Step(2), false)
    H.equal(storage.received, cargo)
    H.equal(worker.job, nil)
    H.equal(pet.components.pal_career.profile.totals.transported, 1)
end)
