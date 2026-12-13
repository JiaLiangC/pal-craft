local S, H = require("support"), require("harness")
local species = require("palcraft/species")
local bond = require("palcraft/bond_data")

local function net()
    return { set = function(self, v) self.current = v end }
end

H.test("growth adds capacity and meal recovery without gating legacy jobs", function()
    S.reset()
    local player, pet = S.player(), S.pet()
    pet.pal_species = species.Get("pigman")
    pet._pal_tool, pet._pal_charm, pet._pal_level = net(), net(), net()
    local c = pet.components
    c.pal_career = { Name = function() return "Test" end }
    c.pal_companion.owner = player.userid
    c.pal_sanity = { IsShadow = function() return false end }
    c.pal_upkeep = { data = {} }
    c.locomotor = { SetExternalSpeedMultiplier = function(self, _, _, rate) self.speed = rate end,
        RemoveExternalSpeedMultiplier = function(self) self.speed = nil end }
    c.pal_bond = require("components/pal_bond")(pet)
    local b = c.pal_bond
    H.equal(bond.Carry(pet), 8)
    H.equal(b:Specialize(player, "grove"), false)
    c.health.currenthealth = 20
    b:OnMeal(true)
    H.equal(c.health.currenthealth, 20)
    b:OnLoad({ version = 1, trust = 25, xp = 600 })
    H.equal(bond.Carry(pet), 10)
    H.near(c.locomotor.speed, 1.05)
    b:OnMeal(false)
    H.equal(c.health.currenthealth, 20)
    b:OnMeal(true)
    H.equal(c.health.currenthealth, 23)
    b:OnLoad({ version = 1, trust = 25, xp = 900 })
    H.equal(b:Specialize(S.player("KU_other"), "runner"), false)
    H.equal(b:Specialize(player, "invalid"), false)
    H.equal(b:Specialize(player, "steady"), false)
    H.equal(b:Specialize(player, "runner"), true)
    H.near(c.locomotor.speed, 1.17)
    H.equal(b:Specialize(player, "freight"), true)
    H.near(c.locomotor.speed, 1.05)
    H.equal(bond.Carry(pet), 15)
    local record = S.data()
    record.species, record.bond = "pigman", b:OnSave()
    H.equal(require("palcraft/record").Validate(record).bond.specialty, "freight")
    record.bond.xp = 899
    H.equal(require("palcraft/record").Validate(record), nil)
    H.near(bond.Speed(species.Get("crow"), 5), 1.15)
    H.equal(bond.Capacity(species.Get("beefalo"), 10, "freight"), 75)
end)

H.test("patrol and combat grant guard experience without awarding idle time", function()
    S.reset()
    local pet = S.pet()
    pet.pal_species = species.Get("hound")
    local c = pet.components
    c.pal_companion.owner = "KU_test"
    c.pal_worker.followonly = false
    c.pal_upkeep = { data = {}, IsOnStrike = function() return false end }
    c.pal_sanity = { hunger = 100, sanity = 50, CanAct = function() return true end, IsShadow = function() return false end,
        Calm = function(self, amount) self.sanity = self.sanity + amount end }
    c.pal_bond = require("components/pal_bond")(pet)
    local dt = require("palcraft/calendar").ToSeconds(.25)
    c.pal_bond:Tick(dt)
    H.equal(c.pal_bond.data.xp, 0)
    c.pal_worker.job = { kind = "guard" }
    c.pal_bond:Tick(dt)
    H.near(c.pal_bond.data.xp, 12.5)
    c.combat.target = S.entity("hound")
    c.pal_bond:Tick(dt)
    H.near(c.pal_bond.data.xp, 37.5)
    c.pal_bond.data.xp, c.pal_bond.data.specialty = 900, "composure"
    c.pal_bond:Tick(dt)
    H.near(c.pal_sanity.sanity, 52)
end)

H.test("field abilities respect cooldowns and never advance a mature tree", function()
    S.reset()
    local oldsim, oldtime = TheSim, GetTime
    local found, now = {}, 0
    TheSim = { FindEntities = function() return found end }
    GetTime = function() return now end
    local ok, err = pcall(function()
        local field = require("palcraft/field_skills")
        local pet, owner = S.pet(), S.player()
        pet.pal_species = species.Get("mole")
        local hints = 0
        owner.components.talker = { Say = function() hints = hints + 1 end }
        found = { S.entity("rock1") }
        field.Tick(pet, true, owner)
        now = 21
        field.Tick(pet, true, owner)
        H.equal(hints, 1)
        now = 95
        field.Tick(pet, true, owner)
        H.equal(hints, 2)
        now = 110
        pet.pal_species = species.Get("bee")
        pet.components.pal_worker.working = true
        pet.components.pal_worker.job = {kind = "apiary"}
        local tended = 0
        found = { S.entity("farm_plant") }
        found[1].components.farmplanttendable = { TendTo = function() tended = tended + 1 return true end }
        field.Tick(pet)
        field.Tick(pet)
        H.equal(tended, 1)
        now = 160
        pet.pal_species = species.Get("leif")
        pet.components.pal_worker.job.kind = "water"
        local mature, young = S.entity("evergreen"), S.entity("evergreen")
        local growth = 0
        mature.components.growable = {stage = 3, targettime = 500, LongUpdate = function() error("aged mature tree") end}
        young.components.growable = {stage = 1, targettime = 500, LongUpdate = function(_, dt) growth = growth + dt end}
        found = {mature, young}
        field.Tick(pet)
        H.equal(growth, 10)
    end)
    TheSim, GetTime = oldsim, oldtime
    if not ok then error(err) end
end)

local function nest()
    S.reset()
    package.loaded["components/pal_nursery"] = nil
    local owner, inst = S.player(), S.entity("pc_flesh_nursery")
    inst._pal_ready, inst._pal_progress, inst._pal_misses, inst._pal_inheritance = net(), net(), net(), net()
    inst._pal_nursery_hint, inst._pal_parent_owner, inst._pal_trait_mask = net(), net(), net()
    local box = { slots = {}, Close = function() end, opened = true,
        IsOpenedBy = function(self) return self.opened end, GetItemInSlot = function(self, i) return self.slots[i] end }
    inst.components.container = box
    local nursery = require("components/pal_nursery")(inst)
    inst.components.pal_nursery, nursery.owner = nursery, owner.userid
    for i, kind in ipairs({ "firehound", "icehound" }) do
        local ball, capture = S.sphere()
        local record = S.data()
        record.species, record.career = kind, require("palcraft/career_data").New(kind)
        record.traits = i == 1 and { "nimble", "planar" } or { "perpetual", "picky" }
        capture:SetRecord(record)
        box.slots[i] = ball
    end
    for index, name in ipairs({ "royal_jelly", "opalpreciousgem" }) do
        local slot, item = index + 2, S.entity(name)
        item.components.inventoryitem = { owner = inst, RemoveFromOwner = function()
            box.slots[slot] = nil
            return item
        end }
        box.slots[slot] = item
    end
    return owner, nursery, box
end

H.test("nursery explains shortages and refreshes prompts when a stack changes in place", function()
    local owner, nursery, box = nest()
    local inst, honey = nursery.inst, box.slots[3]
    honey.prefab, box.slots[4] = "honey", nil
    honey.components.stackable = { count = 2, StackSize = function(self) return self.count end }
    nursery:Refresh()
    H.equal(inst._pal_ready.current, false)
    H.equal(inst._pal_nursery_hint.current:find("还缺 1 份", 1, true) ~= nil, true)
    local _, message = nursery:CycleParent(owner, 1)
    H.equal(message, inst._pal_nursery_hint.current)
    honey.components.stackable.count = 3
    honey:PushEvent("stacksizechange")
    H.equal(inst._pal_ready.current, true)
    H.equal(inst._pal_parent_owner.current, owner.userid)
    H.equal(inst._pal_nursery_hint.current, "")
    H.equal(inst._pal_trait_mask.current, 3)
    box.slots[2].components.pal_capture.record.traits = { "perpetual" }
    nursery:Refresh()
    H.equal(inst._pal_trait_mask.current, 1)
    box.slots[2].components.pal_capture.record.owner = "KU_other"
    nursery:Refresh()
    H.equal(inst._pal_ready.current, false)
    H.equal(inst._pal_nursery_hint.current:find("同一位玩家", 1, true) ~= nil, true)
    H.equal(inst._pal_parent_owner.current, "")
end)

H.test("nursery selection belongs to the owner and survives reload without editing the parents", function()
    local owner, nursery, box = nest()
    H.equal(nursery:CycleParent(S.player("KU_other"), 1), false)
    H.equal(nursery:CycleParent(owner, 3), false)
    box.opened = false
    H.equal(nursery:CycleParent(owner, 1), false)
    box.opened = true
    H.equal(nursery:CycleParent(owner, 1), true)
    H.equal(nursery:CycleParent(owner, 2), true)
    local saved = nursery:OnSave()
    nursery.selection = {}
    nursery:OnLoad(saved)
    S.roll(.99, function() H.equal(nursery:Begin(owner), true) end)
    H.equal(nursery.offspring.species, "frostfirehound")
    H.equal(nursery.offspring.traits[1], "planar")
    H.equal(nursery.offspring.traits[2], "picky")
    H.equal(box.slots[1].components.pal_capture.record.traits[1], "nimble")
    H.equal(box.slots[2].components.pal_capture.record.traits[1], "perpetual")
    H.equal(box.slots[3], nil)
    H.equal(box.slots[4], nil)
    H.equal(nursery:CycleParent(owner, 1), false)
end)

H.test("the nursery refuses an unnecessary gem or a mismatched pair without spending anything", function()
    local owner, nursery, box = nest()
    local jelly, gem = box.slots[3], box.slots[4]
    nursery.mutation_misses = require("palcraft/tuning").MUTATION_PITY - 1
    H.equal(nursery:Begin(owner), false)
    H.equal(box.slots[3], jelly)
    H.equal(box.slots[4], gem)
    nursery.mutation_misses = 0
    box.slots[1].components.pal_capture.record.species = "hound"
    H.equal(nursery:Begin(owner), false)
    H.equal(box.slots[3], jelly)
    H.equal(box.slots[4], gem)
end)
