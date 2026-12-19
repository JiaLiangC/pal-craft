local H, S = require("harness"), require("support")
local gear = require("palcraft/pal_gear")
H.test("T05: native owner removal distinguishes the companion pack from working cargo", function()
    local p = S.player() local pet = S.pet("pigman", p) pet:AddComponent("container")
    local packed, cargo = S.item("berries"), S.item("log")
    pet.components.container:GiveItem(packed) pet.components.inventory:GiveItem(cargo)
    H.equal(packed.components.inventoryitem:RemoveFromOwner(true), packed)
    H.equal(pet.components.container:GetItemSlot(packed), nil)
    H.equal(packed.components.inventoryitem.owner, nil)
    H.equal(pet.components.inventory:GetItemSlot(cargo), 1)
    pet.components.container:GiveItem(packed)
    require("palcraft/items").Drop(packed, pet)
    H.equal(pet.components.container:GetItemSlot(packed), nil)
    H.equal(packed:IsValid(), true)
    H.equal(cargo.components.inventoryitem:RemoveFromOwner(true), cargo)
    H.equal(pet.components.inventory:GetItemSlot(cargo), nil)
end)
H.test("T05: native LongUpdate consumes actual meals without starving stocked awake pets", function()
    local p = S.player() local pet = S.pet("pigman", p)
    local feeder = S.entity("pc_pal_feeder") feeder:AddComponent("container") feeder:AddComponent("pal_feeder")
    feeder:AddComponent("pal_storage_owner") feeder.components.pal_storage_owner.owner = p.userid
    feeder.components.container:GiveItem(S.item("pc_pal_ration", 40))
    local fed = 0 pet:ListenForEvent("pal_fed", function() fed = fed + 1 end)
    pet.components.pal_sanity:LongUpdate(480 * 10)
    H.equal(fed > 0, true)
    H.equal(require("palcraft/items").Count(feeder.components.container, "pc_pal_ration"), 40 - fed)
    H.equal(pet.components.pal_sanity.hunger > 0, true)
    H.equal(pet.components.health:IsDead(), false)
    local hunger = pet.components.pal_sanity.hunger
    pet.asleep = true pet.components.pal_sanity:LongUpdate(480)
    H.equal(pet.components.pal_sanity.hunger, hunger)
end)
H.test("T05: fourteen single-slot items enforce each independent Boss prerequisite", function()
    H.equal(#gear.Ordered, 14)
    local tiers = {}
    for _, id in ipairs(gear.Ordered) do
        local def = gear.Gear[id] tiers[def.tier] = (tiers[def.tier] or 0) + 1 H.equal(def.slot, "gear")
        if def.tier > 1 then
            H.equal(gear.IsUnlocked(id, {}), false)
            local progress = {}
            for _, boss in ipairs(def.bosses_all or {}) do progress[boss] = { count = 1 } end
            if def.bosses_any then progress[def.bosses_any[1]] = true end
            H.equal(gear.IsUnlocked(id, progress), true)
            for _, boss in ipairs(def.bosses_all or {}) do local missing = S.copy(progress) missing[boss] = nil H.equal(gear.IsUnlocked(id, missing), false) end
        else H.equal(gear.IsUnlocked(id, {}), true) end
    end
    H.equal(tiers[1], 6) H.equal(tiers[3], 3) H.equal(tiers[4], 5)
end)
H.test("T05: manual equip consumes one item and returns the old item; forbidden equip preserves it", function()
    local p = S.player() local pet = S.pet("pigman", p)
    local first, second, locked = S.spawn("pc_work_gear"), S.spawn("pc_warm_bell"), S.spawn("pc_void_fang")
    for _, item in ipairs({ first, second, locked }) do p.components.inventory:GiveItem(item) end
    H.equal(pet.components.pal_bond:Equip(p, first.prefab, first), true)
    H.equal(first:IsValid(), false) H.equal(pet.components.pal_genetics.gear, "pc_work_gear")
    H.equal(pet.components.pal_bond:Equip(p, locked.prefab, locked), false) H.equal(locked:IsValid(), true)
    H.equal(pet.components.pal_bond:Equip(p, second.prefab, second), true)
    H.equal(p.components.inventory:Has("pc_work_gear", 1), true)
    H.equal(pet.components.pal_genetics.gear, "pc_warm_bell") H.equal(pet._pal_gear:value(), "pc_warm_bell")
end)
H.test("T05: ownership, distance and spawn failure cannot eat an equipment item", function()
    local p = S.player() local pet = S.pet("pigman", p) local item = S.spawn("pc_work_gear") p.components.inventory:GiveItem(item)
    H.equal(pet.components.pal_bond:Equip(S.player("KU_thief"), item.prefab, item), false)
    pet.x = 99 H.equal(pet.components.pal_bond:Equip(p, item.prefab, item), false) pet.x = 0
    H.equal(pet.components.pal_bond:Equip(p, item.prefab, item), true)
    item = S.spawn("pc_warm_bell") p.components.inventory:GiveItem(item)
    local spawn = SpawnPrefab SpawnPrefab = function(id) if id == "pc_work_gear" then return nil end return spawn(id) end
    H.equal(pet.components.pal_bond:Equip(p, item.prefab, item), false) H.equal(item:IsValid(), true)
    H.equal(pet.components.pal_genetics.gear, "pc_work_gear")
end)
H.test("T05: growth and equipment add no upkeep tax; sleep restores mood and life", function()
    local pet = S.pet("pigman", nil, 20) local needs = pet.components.pal_sanity
    local hunger = require("palcraft/pal_growth").GetStats(pet).hunger
    gear.Equip(pet, "pc_work_gear") H.equal(require("palcraft/pal_growth").GetStats(pet).hunger, hunger)
    needs.mood = 0 pet.components.health:SetPercent(.1)
    TheWorld.state.isnight, TheWorld.state.timeinphase = true, 0
    needs:BeginSleep() TheWorld.state.timeinphase = 1 needs:UpdateSleep(1)
    H.equal(needs.mood >= 50, true) H.equal(pet.components.health:GetPercent() >= .6, true)
    H.equal(pet.components.pal_upkeep, nil)
end)
H.test("T05: working speed and cargo use multiplicative v4 stats and separate supply slots", function()
    local p = S.player() local pet = S.pet("pigman", p)
    local w = pet.components.pal_worker H.equal(w:Capacity(), 20)
    require("palcraft/pal_gear").Equip(pet, "pc_large_pack") H.equal(w:Capacity(), 26)
    pet.components.pal_genetics:SetAbilities({ "huge_power" }) H.equal(w:Capacity(), 32)
    pet:AddComponent("container") pet.components.container:GiveItem(S.item("berries", 40))
    H.equal(w:LoadCount(), 0) H.equal(w:HasRoom(), true)
    pet.components.inventory:GiveItem(S.item("log", 32)) H.equal(w:LoadCount(), 32) H.equal(w:HasRoom(), false)
    require("palcraft/pal_gear").Equip(pet, "pc_work_gear")
    pet.components.pal_genetics.career.aptitude_offset = 0
    local stats = require("palcraft/pal_growth").GetStats(pet, "chop")
    H.near(stats.base_work, .55 + .0045 * 140 * 120 / 110)
    H.near(stats.work, stats.base_work * 1.2 * 1.18)
    H.equal(require("containers").params.pc_pal_pack_12 ~= nil, true)
end)
H.test("T05: feeder shares food effects with held feeding and sleep pauses starvation damage", function()
    local p = S.player() local pet = S.pet("pigman", p)
    local needs = pet.components.pal_sanity needs.hunger, needs.mood = 50, 50
    local food = S.item("meatballs") food:AddComponent("edible") food.components.edible.hungervalue = 20
    food._pal_camp_aroma = true p.components.inventory:GiveItem(food)
    H.equal(require("components/pal_feeder").Feed(pet, food, p), true)
    H.equal(needs.hunger, 70) H.equal(needs.mood >= 60, true)
    H.equal(pet.components.pal_genetics.career.meal_day, 0)
    needs.hunger, needs.sleeping = 0, true local hp = pet.components.health.currenthealth
    needs:Tick(480) H.equal(pet.components.health.currenthealth, hp)
end)
