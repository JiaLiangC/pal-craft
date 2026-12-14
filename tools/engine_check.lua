-- Run from the dedicated console in a disposable world only:
-- dofile("../mods/pal-craft/tools/engine_check.lua")
assert(TheWorld ~= nil and TheWorld.ismastersim, "server world required")

local species = require("palcraft/species")
local record = require("palcraft/record")
local checks, failures = 0, 0
local cases = {}
local created = {}
local owner = "KU_palcraft_qa"
local portal = TheSim:FindFirstEntityWithTag("multiplayer_portal")
local origin = portal ~= nil and portal:GetPosition() or Vector3(0, 0, 0)

local function spawn(name)
    local inst = assert(SpawnPrefab(name), "cannot spawn " .. name)
    created[#created + 1] = inst
    inst.Transform:SetPosition(origin.x + 4, 0, origin.z + 4)
    return inst
end

local function check(name, fn)
    cases[#cases + 1] = { name = name, fn = fn }
end

for _, id in ipairs(species.Ordered) do
    check("companion animations and save round trip: " .. id, function()
        local pet = spawn(species.Get(id).prefab)
        pet.components.pal_companion:ApplyRecord({ version = 3, species = id,
            owner = owner, health = 0.37, tail = true, hunger = 63, sanity = 72,
            traits = { "nimble", "planar" } })
        for _, state in ipairs({ "idle", "walk", "run", "work", "attack", "hit", "sleep", "wake", "death" }) do
            pet.sg:GoToState(state)
            for angle = 0, 315, 45 do
                pet.Transform:SetRotation(angle)
                assert(pet.AnimState:GetCurrentAnimationLength() > 0,
                    id .. " missing animation in " .. state .. " at " .. angle .. " degrees")
            end
        end
        pet.sg:GoToState("idle")
        local data = pet:GetSaveRecord()
        local restored = assert(SpawnSaveRecord(data), "save restore failed")
        created[#created + 1] = restored
        return function()
            local clean = assert(restored.components.pal_companion:GetRecord(), "restored record rejected")
            assert(clean.owner == owner and clean.species == id, "identity changed")
            assert(math.abs(clean.health - 0.37) < 0.00001, "health changed")
            assert(math.abs(clean.hunger - 63) < 0.05 and math.abs(clean.sanity - 72) < 0.05, "needs changed")
            assert(clean.career.id == pet.components.pal_career.profile.id, "career changed")
            assert(#clean.traits == 2, "traits changed")
        end
    end)
end

for _, name in ipairs({ "pc_dark_terminal", "pc_pal_feeder", "pc_pal_bed", "pc_shadow_spa",
    "pc_flesh_nursery", "pc_pal_furnace", "pc_pal_storage", "pc_pal_workpost",
    "pc_pal_supply_crate", "pc_pal_workshop", "pc_pal_vein", "pc_pal_ration", "pc_pal_toolkit", "pc_pal_spiritfeed",
    "pc_pal_sphere", "pc_ancient_sphere", "pc_sphere_bag" }) do
    check("prefab and save round trip: " .. name, function()
        local inst = spawn(name)
        local restored = assert(SpawnSaveRecord(inst:GetSaveRecord()), "save restore failed")
        created[#created + 1] = restored
        assert(restored.prefab == name, "prefab changed")
    end)
end

check("furnace consumes the recipe once", function()
    local furnace = spawn("pc_pal_furnace")
    local container = furnace.components.container
    local rocks, charcoal = spawn("rocks"), spawn("charcoal")
    rocks.components.stackable:SetStackSize(3)
    assert(container:GiveItem(rocks) and container:GiveItem(charcoal), "cannot load furnace")
    assert(furnace.components.pal_furnace:Work(12), "smelting failed")
    local items = require("palcraft/items")
    assert(items.Count(container, "rocks") == 0 and items.Count(container, "charcoal") == 0, "inputs remain")
    assert(items.Count(container, "cutstone") == 1, "wrong output")
    assert(not furnace.components.pal_furnace:Work(12), "smelted without materials")
end)

check("release and projectile recall preserve identity and supplies", function()
    local player = spawn("wilson")
    player.userid = owner
    local ration = spawn("pc_pal_ration")
    ration.components.stackable:SetStackSize(20)
    assert(player.components.inventory:GiveItem(ration))
    local sphere = spawn("pc_pal_sphere")
    local capture = sphere.components.pal_capture
    capture:SetRecord(assert(record.Validate({ version = 3, species = "grassgekko",
        owner = owner, health = 0.37, tail = false, hunger = 63, sanity = 72 })))
    assert(player.components.inventory:GiveItem(sphere))
    assert(capture:Release(player), "release rejected")
    local registry = require("palcraft/registry")
    local pet
    for inst in registry.Owned(owner) do pet = inst break end
    assert(pet ~= nil and registry.Count(owner) == 1, "released companion missing")
    created[#created + 1] = pet
    local identity = pet.components.pal_career.profile.id
    assert(sphere._pal_bound:value() == identity, "sphere lost binding")
    local sanity = player.components.sanity.current
    assert(not capture:Throw(player, pet), "fresh release ignored recall cooldown")
    pet.components.pal_companion.recall_after = GetTime()
    assert(capture:Release(player), "bound sphere recall rejected")
    sphere.Transform:SetPosition(pet.Transform:GetWorldPosition())
    capture:Land(false)
    assert(not pet:IsValid() and registry.Count(owner) == 0, "recalled companion remains")
    assert(capture.record.career.id == identity and capture.record.tail == false, "recall changed record")
    assert(not capture:Release(player), "fresh recall ignored release cooldown")
    assert(math.abs(capture.record.health - 0.37) < 0.00001, "recall changed health")
    assert(player.components.sanity.current == sanity, "recall charged sanity")
    assert(ration.components.stackable:StackSize() == 20, "normal release charged supplies")
    assert(sphere.components.inventoryitem.owner == player, "recall lost the sphere")
end)

check("attack and lethal damage keep the true cause and location", function()
    local pig = spawn("pc_pal_pigman")
    pig.components.pal_companion:ApplyRecord({version = 3, species = "pigman", owner = owner, health = 1, tail = true})
    local hound = spawn("hound")
    pig.components.combat:GetAttacked(hound, 10)
    assert(pig._pc_hits and pig._pc_hits.count == 1, "missing hit event")
    pig.components.health:DoDelta(-2000, true, "pal_starvation")
    local archive = TheWorld.components.pal_society.archive
    assert(archive[#archive].cause == "饿死", "previous attacker wrongly credited")
end)

check("nursery auto slots, catalyst and one offspring", function()
    local nest = spawn("pc_flesh_nursery")
    local nursery, container = nest.components.pal_nursery, nest.components.container
    nursery.owner = owner
    local player = spawn("wilson")
    player.userid = owner
    local parents = {}
    for i = 1, 2 do
        parents[i] = spawn("pc_pal_sphere")
        parents[i].components.pal_capture:SetRecord(assert(record.Validate({ version = 3,
            species = "rabbit", owner = owner, health = 0.6, tail = true })))
        assert(container:GiveItem(parents[i]), "parent rejected without explicit slot")
    end
    assert(container:GiveItem(spawn("royal_jelly")), "jelly rejected without explicit slot")
    assert(nursery:Begin(player), "incubation rejected")
    assert(not container.canbeopened, "parents not locked")
    nursery:Finish()
    local offspring = assert(container:GetItemInSlot(5), "offspring missing")
    local clean = assert(record.Validate(offspring.components.pal_capture.record))
    assert(clean.species == "rabbit" and clean.owner == owner, "offspring identity changed")
    assert(container:GetItemInSlot(1) == parents[1] and container:GetItemInSlot(2) == parents[2], "parents consumed")
    assert(container:GetItemInSlot(3) == nil and container.canbeopened, "materials or lock incorrect")
    nursery:Finish()
    assert(container:GetItemInSlot(5) == offspring, "offspring duplicated")
    local restored = assert(SpawnSaveRecord(nest:GetSaveRecord()))
    created[#created + 1] = restored
    return function()
        local child = assert(restored.components.container:GetItemInSlot(5), "saved offspring fell out of output slot")
        assert(child.components.pal_capture.record.career.id == clean.career.id, "saved offspring changed")
    end
end)

check("burning nursery preserves both parent spheres", function()
    local nest = spawn("pc_flesh_nursery")
    local parents = { spawn("pc_pal_sphere"), spawn("pc_pal_sphere") }
    for _, sphere in ipairs(parents) do
        sphere.components.pal_capture:SetRecord(assert(record.Validate({ version = 3,
            species = "rabbit", owner = owner, health = 1, tail = true })))
        assert(nest.components.container:GiveItem(sphere))
    end
    nest.components.burnable.onburnt(nest)
    for _, sphere in ipairs(parents) do
        assert(sphere:IsValid() and sphere.components.inventoryitem.owner == nil, "parent sphere lost in fire")
        assert(sphere.components.pal_capture.record.owner == owner, "parent record lost")
    end
end)

PalCraftEngineQA = { checks = 0, failures = 0, done = false }
local function run(index)
    local case = cases[index]
    if case == nil then
        PalCraftEngineQA = { checks = checks, failures = failures, done = true }
        print(string.format("[Pal-Craft QA] RESULT %d checks, %d failures", checks, failures))
        return
    end
    local ok, result = pcall(case.fn)
    -- Components may finish OnLoad in a zero-delay task on the next frame.
    TheWorld:DoTaskInTime(0.1, function()
        if ok and type(result) == "function" then ok, result = pcall(result) end
        checks = checks + 1
        if not ok then failures = failures + 1 end
        print("[Pal-Craft QA] " .. (ok and "PASS " or "FAIL ") .. case.name .. (ok and "" or ": " .. tostring(result)))
        for i = #created, 1, -1 do
            if created[i]:IsValid() then created[i]:Remove() end
            created[i] = nil
        end
        TheWorld:DoTaskInTime(0, function() run(index + 1) end)
    end)
end
run(1)
