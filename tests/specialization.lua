local H = require("harness")
local species = require("palcraft/species")
local ecology = require("palcraft/ecology")
local balance = require("palcraft/balance")
local traits = require("palcraft/traits")
local S = require("support")

H.test("all species have at most two jobs and ordinary secondary jobs remain level one", function()
    for _, kind in pairs(species.All) do
        local count, strong = 0, 0
        for _, level in pairs(kind.skills) do count = count + 1 if level > 1 then strong = strong + 1 end end
        H.equal(count <= 2, true)
        H.equal(strong <= (kind.rare and 2 or 1), true)
    end
    H.equal(species.Get("rocky").skills.chop, nil)
    H.equal(species.Get("bee").skills.plant, nil)
    H.equal(species.Get("bunnyman").skills.gather, nil)
end)

H.test("species food preferences and material diets reject inappropriate resources", function()
    H.equal(ecology.CanMaterial("rocky", "rocks"), true)
    H.equal(ecology.CanMaterial("rook", "gears"), true)
    H.equal(ecology.CanMaterial("butterfly", "gears"), false)
    H.equal(ecology.CanMaterial("beefalo", "cutgrass"), true)
    H.equal(ecology.CanMaterial("rabbit", "cutgrass"), false)
    S.reset()
    local cow = S.entity("cow")
    cow.pal_species = species.Get("beefalo")
    local meat = S.entity("meat")
    meat.components.edible = { foodtype = "MEAT" }
    H.equal(ecology.FoodValues(cow, meat), nil)
end)

H.test("secondary growth stays capped and weak mining cannot open hard ore", function()
    H.equal(ecology.WorkCap(1) < ecology.WorkCap(3), true)
    local miner = { pal_species = species.Get("mole") }
    H.equal(ecology.AllowsTarget(miner, "mine", { prefab = "rock2" }), false)
    H.equal(ecology.AllowsTarget(miner, "mine", { prefab = "rock1" }), true)
end)

H.test("supplies and low needs reduce output before the day based strike threshold", function()
    local data = balance.Clean({ version = 2, low = 0 })
    H.near(balance.Efficiency(data, 100, 100), 1)
    data.low = balance.WARNING_TIME
    H.near(balance.Efficiency(data, 100, 100), 0.85)
    H.equal(balance.Efficiency(data, 25, 20) < 0.85, true)
    data.low = balance.STRIKE_TIME
    H.equal(balance.Efficiency(data, 100, 100), 0)
end)

H.test("old upkeep seconds migrate to game days and comic traits retain four slots", function()
    local calendar = require("palcraft/calendar")
    local data = balance.Clean({ version = 1, work = calendar.ToSeconds(1), low = calendar.ToSeconds(0.5) })
    H.equal(data.version, 2)
    H.near(data.work, 1)
    H.near(data.low, 0.5)
    H.equal(#traits.Clean({ "innate_worker", "slacker", "paid_break", "offshift_hero" }), 4)
    H.equal(traits.Clean({ "innate_worker", "slacker", "paid_break", "offshift_hero", "picky" }), nil)
end)

H.test("following and stationed counts keep a separate hard limit for all living owned pals", function()
    S.reset()
    local registry = require("palcraft/registry")
    local base, pets = S.entity("pc_dark_terminal"), {}
    for i = 1, 5 do
        pets[i] = S.pet()
        pets[i].components.pal_companion:ApplyRecord(S.data())
    end
    pets[2].components.pal_worker.followonly, pets[2].components.pal_worker.base = false, base
    pets[3].components.pal_worker.standby = true
    pets[4].components.pal_sanity = { IsShadow = function() return true end }
    pets[5].components.pal_upkeep = { data = { deserted = true } }
    H.equal(registry.CountFollowing("KU_test"), 1)
    H.equal(registry.CountFollowing("KU_test", pets[1]), 0)
    H.equal(registry.CountStationed("KU_test", base), 1)
    H.equal(registry.Count("KU_test"), 5)
end)

H.test("legacy excess followers migrate deterministically to standby without losing cargo or ownership", function()
    S.reset()
    local player = S.player()
    AllPlayers = { player }
    local registry, pets = require("palcraft/registry"), {}
    for _, id in ipairs({ "pal-c", "pal-a", "pal-b" }) do
        local pet = S.pet()
        pet.components.pal_companion:ApplyRecord(S.data())
        registry.IndexCareer(pet, id)
        pet.components.inventory = { cargo = id }
        pets[#pets + 1] = pet
    end
    registry.ReconcileFollowers(player.userid)
    H.equal(pets[2].components.pal_worker.followonly, true)
    H.equal(pets[1].components.pal_worker.standby, true)
    H.equal(pets[3].components.pal_worker.standby, true)
    H.equal(pets[1].components.follower.leader, nil)
    H.equal(pets[1].components.inventory.cargo, "pal-c")
    H.equal(pets[3].components.pal_companion.owner, player.userid)
    H.equal(registry.CountFollowing(player.userid), 1)
    registry.ReconcileFollowers(player.userid)
    H.equal(registry.CountFollowing(player.userid), 1)
    H.equal(pets[2].components.pal_worker.followonly, true)
    H.equal(registry.Count(player.userid), 3)
end)

H.test("sphere records preserve overwork debt, shadow risk and breakdown through release", function()
    S.reset()
    local records = require("palcraft/record")
    local source = S.data()
    source.sanity, source.breakdown, source.overwork, source.shadow_risk = 0, 123, 3.5, true
    local clean = records.Validate(source)
    H.near(clean.overwork, 3.5)
    H.equal(clean.shadow_risk, true)
    H.equal(records.Validate(S.data()).shadow_risk, false)
    source.overwork = -1
    H.equal(records.Validate(source), nil)
    source.overwork, source.shadow_risk = 3.5, "true"
    H.equal(records.Validate(source), nil)
    local player = S.player()
    AllPlayers = { player }
    local _, capture = S.sphere(player)
    capture:SetRecord(clean)
    local restored
    SpawnPrefab = function()
        restored = S.pet()
        for _, name in ipairs({ "_pal_hunger", "_pal_sanity", "_pal_state" }) do restored[name] = { set = function() end } end
        package.loaded["components/pal_sanity"] = nil
        restored.components.pal_sanity = require("components/pal_sanity")(restored)
        return restored
    end
    H.equal(capture:Release(player), true)
    local roundtrip = restored.components.pal_companion:GetRecord()
    H.near(roundtrip.overwork, 3.5)
    H.equal(roundtrip.shadow_risk, true)
    H.equal(roundtrip.breakdown, 123)
    H.equal(restored.components.pal_sanity.stage, "broken")
end)

H.test("thermal adventure abilities stop outside their range, under hunger and while on standby", function()
    S.reset()
    local player, pet = S.player(), S.pet()
    pet.pal_species = species.Get("firehound")
    pet.components.pal_companion.owner, pet.components.pal_companion._player = player.userid, player
    pet.components.pal_sanity = { hunger = 100, CanAct = function() return true end, IsShadow = function() return false end }
    pet.components.pal_upkeep = { data = {}, Efficiency = function() return 1 end }
    pet.components.heater = { SetThermics = function(self, warm, cold) self.warm, self.cold = warm, cold end }
    TheWorld.state.temperature = -10
    pet.components.pal_companion:UpdateAdventureAbilities()
    H.equal(pet.components.heater.warm, true)
    H.near(pet.components.heater.heat, 45)
    pet.x = 5
    pet.components.pal_companion:UpdateAdventureAbilities()
    H.equal(pet.components.heater.heat, nil)
    pet.x, pet.components.pal_sanity.hunger = 0, 20
    pet.components.pal_companion:UpdateAdventureAbilities()
    H.equal(pet.components.heater.heat, nil)
    pet.components.pal_sanity.hunger = 100
    pet.components.pal_worker.standby = true
    pet.components.pal_companion:UpdateAdventureAbilities()
    H.equal(pet.components.heater.heat, nil)
    pet.components.pal_worker.standby = false
    pet.pal_species, TheWorld.state.temperature = species.Get("icehound"), 80
    pet.components.pal_companion:UpdateAdventureAbilities()
    H.equal(pet.components.heater.cold, true)
    H.near(pet.components.heater.heat, 15)
    pet.components.pal_upkeep.Efficiency = function() return 0.5 end
    pet.components.pal_companion:UpdateAdventureAbilities()
    H.near(pet.components.heater.heat, 47.5)
    pet.pal_species = species.Get("frostfirehound")
    player.components.temperature = { GetCurrent = function() return 35 end }
    pet.components.pal_companion:UpdateAdventureAbilities()
    H.equal(pet.components.heater.heat, nil)
end)

H.test("recalling a cargo companion drops both inventories before storing its private identity", function()
    S.reset()
    local player = S.player()
    AllPlayers = { player }
    local ball, capture = S.sphere(player)
    local pet = S.pet()
    pet.components.pal_companion:ApplyRecord(S.data())
    pet.pal_species = species.Get("beefalo")
    local dropped = 0
    local function drop()
        H.equal(pet:IsValid(), true)
        dropped = dropped + 1
    end
    pet.components.inventory, pet.components.container = { DropEverything = drop }, { DropEverything = drop }
    H.equal(capture:Throw(player, pet), true)
    ball.Transform:SetPosition(pet.x, 0, pet.z)
    capture:Land(false)
    H.equal(dropped, 2)
    H.equal(pet:IsValid(), false)
    H.equal(capture.record.owner, player.userid)
    H.equal(capture.record.species, "beefalo")
end)

H.test("ordinary stationed employees retaliate locally without joining the owner's attacks", function()
    S.reset()
    local player, pet = S.player(), S.pet()
    AllPlayers = { player }
    pet.components.pal_companion:ApplyRecord(S.data())
    local base = S.entity("pc_dark_terminal")
    base.components.pal_base_terminal = { radius = 100 }
    pet.components.pal_worker.base, pet.components.pal_worker.followonly = base, false
    local threat = S.entity("hound", 2)
    threat.components.combat = {}
    local rules = require("palcraft/rules")
    H.equal(rules.CanFight(pet, threat), false)
    player:PushEvent("onattackother", { target = threat })
    H.equal(pet.components.combat.target, nil)
    pet:PushEvent("attacked", { attacker = threat })
    H.equal(pet.components.combat.target, threat)
    GetTime = function() return 11 end
    H.equal(rules.CanFight(pet, threat), false)
    pet.components.pal_worker.base, pet.components.pal_worker.standby = nil, true
    H.equal(rules.CanFight(pet, threat), false)
end)

H.test("an adventure guard warns and engages hostile threats without attacking neutral wildlife", function()
    S.reset()
    local player, pet = S.player(), S.pet()
    AllPlayers = { player }
    pet.components.pal_companion:ApplyRecord(S.data())
    pet.pal_species = species.Get("hound")
    pet.components.pal_sanity = { hunger = 100, CanAct = function() return true end, IsShadow = function() return false end }
    local threat, rabbit = S.entity("hound", 4), S.entity("rabbit", 2)
    threat.tags.hostile = true
    threat.components.combat, rabbit.components.combat = {}, {}
    local previous = TheSim
    TheSim = { FindEntities = function() return { rabbit, threat } end }
    pet.components.pal_companion:UpdateAdventureAbilities()
    H.equal(pet.components.combat.target, threat)
    H.equal(type(player.message), "string")
    pet.components.combat.target, player.message = nil, nil
    pet.components.pal_sanity.hunger = 20
    pet.components.pal_companion:UpdateAdventureAbilities()
    H.equal(pet.components.combat.target, nil)
    H.equal(player.message, nil)
    TheSim = previous
end)

H.test("breeding guarantees a known parental trait without adding random traits or extra slots", function()
    S.roll(0.99, function()
        local child = traits.Breed({ "shadowworker", "nimble" }, { "perpetual", "picky" })
        H.equal(child[1], "shadowworker")
        child = traits.Breed({ "shadowworker", "nimble" }, { "perpetual", "picky" }, true)
        H.equal(child[1], "shadowworker")
        H.equal(child[2], "perpetual")
        H.equal(#child <= 4, true)
        H.equal(#traits.Breed({}, {}), 0)
    end)
    local catalog = require("palcraft/career_data")
    local old = catalog.New("grassgekko")
    old.totals.food_consumed, old.daily.wait, old.totals.materials_consumed = nil, nil, nil
    local migrated = catalog.Clean(old)
    H.equal(migrated.totals.food_consumed, 0)
    H.equal(migrated.daily.wait, 0)
    H.equal(migrated.totals.materials_consumed, 0)
end)

local function nursery_fixture(firstkind, secondkind, ingredient, count)
    local inst = S.entity("pc_flesh_nursery")
    inst._pal_ready, inst._pal_progress = { set = function() end }, { set = function() end }
    local container = { inst = inst, slots = {}, Close = function() end }
    function container:GetItemInSlot(slot) return self.slots[slot] end
    inst.components.container = container
    package.loaded["components/pal_nursery"] = nil
    inst.components.pal_nursery = require("components/pal_nursery")(inst)
    inst.components.pal_nursery.owner = "KU_test"
    for slot, kind in ipairs({ firstkind, secondkind }) do
        local sphere, capture = S.sphere()
        local data = S.data()
        data.species, data.traits = kind, slot == 1 and { "nimble" } or { "perpetual" }
        capture:SetRecord(data)
        container.slots[slot] = sphere
    end
    local function material(amount)
        local item = S.entity(ingredient)
        item.components.inventoryitem = { owner = inst,
            RemoveFromOwner = function() container.slots[3] = nil return item end }
        item.components.stackable = { count = amount,
            StackSize = function(self) return self.count end,
            Get = function(self, take) self.count = self.count - take return material(take) end }
        return item
    end
    container.slots[3] = material(count or 1)
    return inst.components.pal_nursery, container
end

H.test("ordinary breeding uses three honey and one day while keeping both parental spheres", function()
    S.reset()
    local player = S.player()
    local nursery, container = nursery_fixture("grassgekko", "leif", "honey", 2)
    H.equal(nursery:Begin(player), false)
    H.equal(container.slots[3].components.stackable:StackSize(), 2)
    container.slots[3].components.stackable.count = 3
    H.equal(nursery:Begin(player), true)
    H.equal(container.slots[1]:IsValid(), true)
    H.equal(container.slots[2]:IsValid(), true)
    H.equal(container.slots[3], nil)
    H.near(nursery.endtime, require("palcraft/calendar").ToSeconds(1))
    H.equal(nursery.offspring.traits[1], "nimble")
    H.equal(nursery:Begin(player), false)
end)

H.test("advanced elemental breeding has a saved tenth-attempt guarantee shared across nurseries", function()
    S.reset()
    package.loaded["components/pal_society"] = nil
    local Society = require("components/pal_society")
    TheWorld.components.pal_society = Society(TheWorld)
    local player = S.player()
    S.roll(0.99, function()
        for attempt = 1, 10 do
            local nursery, container = nursery_fixture("firehound", "icehound", "royal_jelly", 1)
            H.equal(nursery:Begin(player), true)
            H.equal(container.slots[3], nil)
            H.equal(nursery.offspring.species == "frostfirehound", attempt == 10)
            H.equal(nursery.offspring.traits[1], "nimble")
            H.equal(nursery.offspring.traits[2], "perpetual")
            H.near(nursery.endtime, require("palcraft/calendar").ToSeconds(3))
            if attempt == 9 then
                local saved = TheWorld.components.pal_society:OnSave()
                TheWorld.components.pal_society = Society(TheWorld)
                TheWorld.components.pal_society:OnLoad(saved)
                H.equal(TheWorld.components.pal_society:MutationMisses(player.userid), 9)
            end
        end
        H.equal(TheWorld.components.pal_society:MutationMisses(player.userid), 0)
    end)
end)
