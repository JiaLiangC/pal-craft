-- Disposable dedicated world only. Uses real components with explicit accelerated dt.
-- dofile("../mods/pal-craft/tools/economy_check.lua")
assert(TheWorld ~= nil and TheWorld.ismastersim, "server world required")
local calendar = require("palcraft/calendar")
local species = require("palcraft/species")
local record = require("palcraft/record")
local registry = require("palcraft/registry")
local economy = require("palcraft/economy")
local items = require("palcraft/items")
local cases, created = {}, {}
local owner = "KU_pal_economy_qa"
local origin = TheSim:FindFirstEntityWithTag("multiplayer_portal"):GetPosition()
local function near(actual, expected, message)
    assert(math.abs(actual - expected) < 0.0001, (message or "value") .. ": " .. tostring(actual) .. " ~= " .. tostring(expected))
end
local function pause(inst)
    inst:StopBrain("pal_economy_qa")
    for name, component in pairs(inst.components) do
        if name:sub(1, 4) == "pal_" then
            for _, key in ipairs({ "task", "_task", "_poll" }) do
                if component[key] ~= nil then component[key]:Cancel() component[key] = nil end
            end
        end
    end
    return inst
end
local function track(inst)
    created[#created + 1] = assert(inst)
    return pause(inst)
end
local function spawn(prefab)
    local inst = track(assert(SpawnPrefab(prefab), "cannot spawn " .. prefab))
    inst.Transform:SetPosition(origin.x + 4, 0, origin.z + 4)
    return inst
end
local function stack(prefab, count, container)
    local item = spawn(prefab)
    item.components.stackable:SetStackSize(count)
    if container ~= nil then assert(container:GiveItem(item), "cannot store " .. prefab) end
    return item
end
local function base()
    local inst = spawn("pc_dark_terminal")
    inst.components.pal_base_terminal.owner = owner
    inst.components.pal_base_terminal.nextscan = math.huge
    return inst
end
local function supply(rations)
    local inst = spawn("pc_pal_supply_crate")
    inst.components.pal_supply.owner = owner
    while rations > 0 do
        local amount = math.min(rations, 40)
        stack("pc_pal_ration", amount, inst.components.container)
        rations = rations - amount
    end
    return inst
end
local function pet(id, terminal)
    local inst = spawn(species.Get(id).prefab)
    inst.components.pal_companion:ApplyRecord(assert(record.Validate({ version = 3, species = id,
        owner = owner, health = 0.6, tail = true, hunger = 100, sanity = 100 })))
    local career = inst.components.pal_career
    career.profile.personality, career.profile.shift, career.stretched = "hardy", "day", true
    if terminal ~= nil then
        inst.components.pal_worker.base = terminal
        terminal.components.pal_base_terminal.workers[inst] = true
    end
    return inst
end
local function advance(upkeep, days)
    local total = calendar.ToSeconds(days)
    while total > 0.000001 do
        local dt = math.min(5, total)
        economy.Invalidate(owner)
        upkeep:Tick(dt)
        total = total - dt
    end
end
local function add(name, fn) cases[#cases + 1] = { name = name, fn = fn } end
local function observe(name, data)
    local encoded = require("json").encode(data)
    print("[Pal-Craft Economy] OBSERVE " .. name .. " " .. encoded)
end

add("supply transaction rolls back a partial extraction", function()
    local stock = supply(10)
    local charcoal = stack("charcoal", 3, stock.components.container)
    local original, calls = charcoal.components.stackable.Get, 0
    charcoal.components.stackable.Get = function(self, amount)
        calls = calls + 1
        if calls == 2 then return nil end
        return original(self, amount)
    end
    assert(not economy.SpendSources(economy.WorkshopSources(stock), { charcoal = 2 }), "failed extraction charged supplies")
    assert(calls == 2, "rollback did not exercise a partial payment")
    charcoal.components.stackable.Get = original
    assert(items.Count(stock.components.container, "charcoal") == 3, "rollback lost charcoal")
    assert(items.Count(stock.components.container, "pc_pal_ration") == 10, "rollback touched unrelated supplies")
end)

add("thirty accelerated working days pay ten three-day maintenance bills", function()
    local terminal, stock = base(), supply(20)
    terminal.components.pal_base_terminal.level = 2
    stack("pc_pal_toolkit", 40, stock.components.container)
    local inst = pet("pigman", terminal)
    inst.components.pal_worker.working = true
    advance(inst.components.pal_upkeep, 30 + 5 / calendar.SecondsPerDay())
    assert(items.Count(stock.components.container, "pc_pal_toolkit") == 30, "maintenance charged incorrectly")
    assert(inst.components.pal_upkeep.state == 0, "supplied worker entered shortage")
    assert(items.Count(stock.components.container, "pc_pal_ration") == 20, "maintenance ate the ration reserve")
end)

add("level-one staff do not accrue industrial debt or pay maintenance", function()
    local terminal, stock = base(), supply(20)
    stack("pc_pal_toolkit", 4, stock.components.container)
    local inst = pet("pigman", terminal)
    local upkeep = inst.components.pal_upkeep
    upkeep.data.work = 2
    inst.components.pal_worker.working = true
    inst.components.pal_sanity.mode = 3
    advance(upkeep, 20)
    near(upkeep.data.work, 2, "starter base accumulated industrial debt")
    assert(items.Count(stock.components.container, "pc_pal_toolkit") == 4, "starter base charged industrial maintenance")
    assert(inst.components.pal_worker:EffectiveMode() == 2, "starter base enabled 996")
end)

add("base upgrades pay local costs once and expose the three capacity tiers", function()
    local inst, stock, player = base(), supply(0), spawn("wilson")
    player.userid = owner
    local terminal, container = inst.components.pal_base_terminal, stock.components.container
    assert(terminal:WorkerLimit() == 3 and terminal:SupportCapacity() == 4, "incorrect starter capacity")
    stack("boards", 4, container)
    stack("cutstone", 4, container)
    stack("goldnugget", 4, container)
    assert(terminal:Upgrade(player), "first upgrade rejected local materials")
    assert(terminal.level == 2 and terminal:WorkerLimit() == 5 and terminal:SupportCapacity() == 8, "incorrect middle capacity")
    assert(items.Count(container, "boards") == 0 and items.Count(container, "goldnugget") == 0, "first upgrade did not pay once")
    stack("boards", 8, container)
    stack("cutstone", 8, container)
    stack("nightmarefuel", 4, container)
    assert(terminal:Upgrade(player), "second upgrade rejected local materials")
    assert(terminal.level == 3 and terminal:WorkerLimit() == 8 and terminal:SupportCapacity() == 12, "incorrect final capacity")
    assert(not terminal:Upgrade(player), "maximum level upgraded again")
    assert(items.Count(container, "boards") == 0 and items.Count(container, "nightmarefuel") == 0, "second upgrade did not pay once")
end)

add("ordinary shortages remain recoverable while explicit overwork can cause desertion", function()
    local terminal = base()
    local inst = pet("rabbit", terminal)
    local upkeep, identity = inst.components.pal_upkeep, inst.components.pal_career.profile.id
    inst.components.pal_sanity.hunger = 20
    advance(upkeep, 2.01)
    assert(upkeep.state == 1, "warning threshold missed")
    advance(upkeep, 3)
    assert(upkeep.state == 2 and not inst.components.pal_sanity:CanAct(), "strike threshold missed")
    advance(upkeep, 5)
    assert(not upkeep.data.deserted and inst:IsValid(), "ordinary shortage caused irreversible desertion")
    inst.components.pal_sanity.shadow_risk = true
    inst.components.pal_sanity.overwork = require("palcraft/tuning").OVERWORK_SHADOW_DAYS
    advance(upkeep, 0.01)
    assert(upkeep.data.deserted and inst.components.pal_companion.owner == nil, "desertion missed")
    assert(inst.components.pal_worker.base == nil and registry.Count(owner) == 0, "deserter kept a base or owner slot")
    advance(upkeep, 2.01)
    assert(not inst:IsValid() and registry.Pal(identity) == nil, "expired deserter remained registered")
end)

add("recovery starts immediately and rest accelerates shortage recovery", function()
    local terminal = base()
    local inst = pet("rabbit", terminal)
    local upkeep = inst.components.pal_upkeep
    upkeep:Apply({ version = 2, low = 6 })
    supply(20)
    advance(upkeep, 0.25)
    near(upkeep.data.low, 5.5, "recovery did not start immediately")
    inst.components.pal_worker.rest_target = terminal
    advance(upkeep, 0.25)
    near(upkeep.data.low, 4.5, "rest did not accelerate recovery")
    assert(upkeep.state == 1, "recovered worker stayed on strike")
end)

add("work-break cycles restore duty without resetting proficiency", function()
    local terminal = base()
    local inst = pet("rabbit", terminal)
    local career, worker = inst.components.pal_career, inst.components.pal_worker
    for _ = 1, 8 do
        career:Work("gather", calendar.ToSeconds(0.5))
        career:Tick(0)
        near(career.profile.break_left, calendar.ToSeconds(0.25), "break duration")
        assert(not worker:CanWork(), "scheduled break did not stop work")
        assert(worker:RecoveryStep(), "break did not enter recovery")
        career:Tick(calendar.ToSeconds(0.25))
        assert(career:DutyAvailable(), "break never completed")
        worker:ExitRoutine()
    end
    near(career.profile.totals.work, calendar.ToSeconds(4), "work history")
    near(career.profile.xp.gather, calendar.ToSeconds(4), "proficiency")
end)

add("seed retrieval and planting consume exactly one real seed", function()
    local terminal = base()
    local inst = pet("grassgekko", terminal)
    local chest, soil = spawn("pc_pal_storage"), spawn("farm_soil")
    stack("seeds", 3, chest.components.container)
    terminal.components.pal_base_terminal.candidates = { chest, soil }
    local job = assert(terminal.components.pal_base_terminal:JobFor(inst), "no planting job")
    assert(job.kind == "plant" and job.source == chest, "wrong planting source")
    inst.components.pal_worker:Assign(job)
    assert(inst.components.pal_worker:Step(0.5), "seed retrieval failed")
    assert(inst.components.pal_worker.job.seed ~= nil, "seed was not carried")
    inst.components.pal_worker:Step(2)
    assert(not soil:IsValid(), "soil was not planted")
    assert(items.Count(chest.components.container, "seeds") == 2 and items.InventoryCount(inst) == 0, "seed conservation failed")
    local x, y, z = inst.Transform:GetWorldPosition()
    for _, crop in ipairs(TheSim:FindEntities(x, y, z, 1, { "farm_plant" })) do track(crop) end
end)

add("berry gathering delivers the real harvest into storage", function()
    local terminal = base()
    local inst = pet("rabbit", terminal)
    local chest, bush = spawn("pc_pal_storage"), spawn("berrybush")
    terminal.components.pal_base_terminal.candidates = { chest, bush }
    local worker = inst.components.pal_worker
    worker:Assign(assert(terminal.components.pal_base_terminal:JobFor(inst)))
    worker:Step(2)
    local cargo = assert(items.FirstCargo(inst), "harvest missing")
    local count = items.InventoryCount(inst)
    local job = assert(terminal.components.pal_base_terminal:JobFor(inst))
    assert(job.kind == "deliver" and job.target == chest, "harvest was not routed to storage")
    worker:Assign(job)
    worker:Step(2)
    assert(items.Count(chest.components.container, cargo.prefab) == count and items.InventoryCount(inst) == 0, "delivery conservation failed")
end)

add("fifty release-recall cycles preserve identity, limits and licence costs", function()
    base()
    local stock, player = supply(120), spawn("wilson")
    player.userid = owner
    stack("pc_pal_toolkit", 1, stock.components.container)
    local sphere = spawn("pc_pal_sphere")
    local capture = sphere.components.pal_capture
    local original = assert(record.Validate({ version = 3, species = "pigman", owner = owner,
        health = 0.37, tail = false, hunger = 63, sanity = 72, overwork = 1.4, shadow_risk = true,
        career = require("palcraft/career_data").New("pigman") }))
    capture:SetRecord(original)
    assert(player.components.inventory:GiveItem(sphere))
    for iteration = 1, 50 do
        if iteration > 1 then
            assert(not capture:Release(player), "fresh recall bypassed cooldown")
            capture.record.release_at = GetTime()
        end
        assert(capture:Release(player), "release failed at cycle " .. iteration)
        local inst
        for candidate in registry.Owned(owner) do inst = candidate break end
        assert(inst ~= nil and registry.Count(owner) == 1, "release count leaked")
        track(inst)
        assert(inst.components.pal_career.profile.id == original.career.id, "release changed identity")
        assert(not capture:Throw(player, inst), "fresh release bypassed cooldown")
        inst.components.pal_companion.recall_after = GetTime()
        assert(capture:Throw(player, inst), "recall rejected")
        sphere.Transform:SetPosition(inst.Transform:GetWorldPosition())
        capture:Land(false)
        assert(not inst:IsValid() and registry.Count(owner) == 0 and registry.Pal(original.career.id) == nil, "recall left a registration")
        assert(capture.record.career.id == original.career.id and capture.record.tail == false, "recall changed identity")
        near(capture.record.health, 0.37, "recall health")
        near(capture.record.overwork, 1.4, "recall cleared long-term pressure")
        assert(capture.record.shadow_risk, "recall cleared overwork risk")
    end
    assert(items.Count(stock.components.container, "pc_pal_ration") == 120, "release incorrectly charged a ration fee")
    assert(items.Count(stock.components.container, "pc_pal_toolkit") == 1, "ordinary release charged supplies")
end)

add("recall freezes breakdown and retains accumulated shortage", function()
    local inst = pet("rabbit")
    inst.components.pal_upkeep:Apply({ version = 2, low = 4, work = 1.7, stable = 0.4 })
    inst.components.pal_sanity:Breakdown()
    inst.components.pal_sanity.deadline = GetTime() + 100
    local saved = assert(inst.components.pal_companion:GetRecord())
    near(saved.breakdown, 100, "stored breakdown")
    near(saved.upkeep.low, 4, "stored shortage")
    inst:Remove()
    local restored = pet("rabbit")
    restored.components.pal_companion:ApplyRecord(saved)
    near(restored.components.pal_sanity.deadline - GetTime(), 100, "released breakdown")
    near(restored.components.pal_upkeep.data.low, 4, "released shortage")
    assert(restored.components.pal_sanity.stage == "broken", "recall cured breakdown")
end)

add("active incubation save restores the same child and remaining timer", function()
    local nest = spawn("pc_flesh_nursery")
    local nursery, container = nest.components.pal_nursery, nest.components.container
    nursery.owner = owner
    for _ = 1, 2 do
        local sphere = spawn("pc_pal_sphere")
        sphere.components.pal_capture:SetRecord(assert(record.Validate({ version = 3, species = "rabbit", owner = owner, health = 1, tail = true })))
        assert(container:GiveItem(sphere))
    end
    stack("royal_jelly", 1, container)
    local player = spawn("wilson")
    player.userid = owner
    assert(nursery:Begin(player))
    nursery:Schedule(100)
    local child = nursery.offspring.career.id
    local saved = nest:GetSaveRecord()
    nest:Remove()
    local restored = track(assert(SpawnSaveRecord(saved)))
    return function()
        local resumed = restored.components.pal_nursery
        assert(resumed.offspring.career.id == child, "incubation rerolled child")
        assert(not restored.components.container.canbeopened, "restored parents unlocked")
        assert(resumed.endtime - GetTime() > 99 and resumed.endtime - GetTime() <= 100, "incubation remaining time changed")
        resumed:Finish()
        local sphere = assert(restored.components.container:GetItemInSlot(5), "restored incubation produced no child")
        assert(sphere.components.pal_capture.record.career.id == child, "finished child changed identity")
    end
end)

add("feeding cannot lower level-three capacity or remove worker allocation", function()
    local terminal = base()
    terminal.components.pal_base_terminal.level = 3
    local feeder = spawn("pc_pal_feeder")
    feeder.components.pal_supply.owner = owner
    stack("pc_pal_ration", 24, feeder.components.container)
    local pals = {}
    for _ = 1, 6 do pals[#pals + 1] = pet("hound", terminal) end
    local before = economy.Budget(owner, terminal, true)
    pals[1].components.pal_sanity.hunger = 60
    feeder.components.pal_feeder:FeedNearby()
    local after = economy.Budget(owner, terminal, true)
    local allowed = 0
    for _ in pairs(after.allowed) do allowed = allowed + 1 end
    observe("ration_reserve_feeding", { before_food = before.food, before_capacity = before.capacity,
        after_food = after.food, after_capacity = after.capacity, used = after.used, allowed_pals = allowed, total_pals = #pals })
    assert(before.capacity == 12 and after.capacity == 12 and allowed == 6, "feeding removed worker allocation")
end)

add("private feeders require explicit membership and revoke sharing immediately", function()
    local terminal = base()
    local feeder = spawn("pc_pal_feeder")
    feeder.components.pal_supply.owner = owner
    stack("pc_pal_ration", 4, feeder.components.container)
    local inst = pet("rabbit")
    inst.components.pal_companion.owner = "KU_other_economy_qa"
    registry.IndexOwner(inst, "KU_other_economy_qa")
    inst.components.pal_sanity.hunger = 60
    feeder.components.pal_feeder:FeedNearby()
    local remaining = items.Count(feeder.components.container, "pc_pal_ration")
    observe("foreign_feeder", { stock_owner = owner, pet_owner = inst.components.pal_companion.owner,
        rations_before = 4, rations_after = remaining, hunger_after = inst.components.pal_sanity.hunger })
    assert(remaining == 4, "private feeder supplied a foreign pet")
    terminal.components.pal_base_terminal:SetMember("KU_other_economy_qa", true)
    feeder.components.pal_feeder:FeedNearby()
    assert(items.Count(feeder.components.container, "pc_pal_ration") == 3, "authorized member could not share food")
    terminal.components.pal_base_terminal:SetMember("KU_other_economy_qa", false)
    inst.components.pal_sanity.hunger = 60
    feeder.components.pal_feeder:FeedNearby()
    assert(items.Count(feeder.components.container, "pc_pal_ration") == 3, "revocation did not stop sharing")
end)

add("a satiated anxious pet does not consume food that cannot calm it", function()
    local feeder = spawn("pc_pal_feeder")
    feeder.components.pal_supply.owner = owner
    stack("pc_pal_ration", 4, feeder.components.container)
    local inst = pet("rabbit")
    inst.components.pal_sanity.hunger, inst.components.pal_sanity.sanity = 100, 10
    for _ = 1, 3 do feeder.components.pal_feeder:FeedNearby() end
    assert(items.Count(feeder.components.container, "pc_pal_ration") == 4, "satiated pet wasted hunger-only food")
    near(inst.components.pal_sanity.sanity, 10, "ration cannot calm anxiety")
    stack("taffy", 1, feeder.components.container)
    feeder.components.pal_feeder:FeedNearby()
    assert(items.Count(feeder.components.container, "taffy") == 0, "calming food ignored")
    assert(inst.components.pal_sanity.sanity > 10, "calming food had no effect")
end)

add("observe production and needs by work mode on cooling and kindling", function()
    local terminal = base()
    terminal.components.pal_base_terminal.level = 3
    supply(20)
    for _, id in ipairs({ "penguin", "firehound" }) do
        local inst = pet(id, terminal)
        local worker, sanity = inst.components.pal_worker, inst.components.pal_sanity
        inst.components.pal_career.satisfaction = 60
        local target = spawn(id == "penguin" and "icebox" or "cookpot")
        if id == "firehound" then
            for _ = 1, 4 do stack("berries", 1, target.components.container) end
            target.components.stewer:StartCooking(nil)
        end
        local first_output
        for mode = 1, 3 do
            sanity.mode, sanity.hunger, sanity.sanity = mode, 100, 80
            worker:Assign({ kind = id == "penguin" and "cool" or "kindle", target = target })
            local before = id == "firehound" and target.components.stewer:GetTimeToCook() or 0
            assert(worker:Step(0.5), "mode worker did not work")
            local output = id == "firehound" and before - target.components.stewer:GetTimeToCook()
                or target.components.preserver.perish_rate_multiplier
            if first_output ~= nil then near(output, first_output, "service output changed by mode") end
            first_output = output
            sanity:Tick(calendar.ToSeconds(0.1))
            local upkeep = inst.components.pal_upkeep
            local previous_wear = upkeep.data.work
            economy.Invalidate(owner)
            upkeep:Tick(calendar.ToSeconds(0.1))
            near((upkeep.data.work - previous_wear) / 0.1, 1, "unchanged service output incurred extra wear")
            observe("mode_" .. id, { mode = mode, output = output, hunger_used = 100 - sanity.hunger,
                sanity_delta = sanity.sanity - 80, wear_per_day = (upkeep.data.work - previous_wear) / 0.1,
                environment_multiplier = require("palcraft/ecology").WorkMultiplier(inst) })
            worker:CancelJob()
        end
    end
end)

add("real clock phase changes stop the day shift and enable nocturnal duty", function()
    local terminal = base()
    local day, night = pet("rabbit", terminal), pet("spider_warrior", terminal)
    night.components.pal_career.profile.shift = "night"
    assert(day.components.pal_worker:CanWork(), "day shift unavailable during day")
    assert(not night.components.pal_worker:CanWork(), "night shift available during day")
    TheWorld:PushEvent("ms_setclocksegs", { day = 10, dusk = 4, night = 2 })
    TheWorld:PushEvent("ms_setphase", "night")
    return function()
        assert(TheWorld.state.isnight, "clock did not enter night")
        assert(not day.components.pal_worker:CanWork(), "day shift continued during night")
        assert(night.components.pal_worker:CanWork(), "nocturnal night shift unavailable")
        TheWorld:PushEvent("ms_setclocksegs", { day = 16, dusk = 0, night = 0 })
        TheWorld:PushEvent("ms_setphase", "day")
    end
end)

add("automatic ration crafting reserves real seeds that a planter can retrieve", function()
    local terminal = base()
    local workshop = spawn("pc_pal_workshop")
    workshop.components.pal_supply.owner = owner
    local auto, container = workshop.components.pal_autosupply, workshop.components.container
    stack("berries", 3, container)
    stack("seeds", 6, container)
    auto:Tick(20)
    assert(items.Count(container, "pc_pal_ration") == 4 and items.Count(container, "seeds") == 3, "ration recipe did not reserve seeds")
    local inst, soil = pet("grassgekko", terminal), spawn("farm_soil")
    terminal.components.pal_base_terminal.candidates = { workshop, soil }
    local job = assert(terminal.components.pal_base_terminal:JobFor(inst))
    assert(job.kind == "plant" and job.source == workshop, "reserved seeds could not be routed to planting")
    inst.components.pal_worker:Assign(job)
    assert(inst.components.pal_worker:Step(0.5), "reserved seed retrieval stopped during " .. tostring(TheWorld.state.phase))
    inst.components.pal_worker:Step(2)
    assert(not soil:IsValid() and items.Count(container, "seeds") == 2, "reserved seed was not planted")
    auto:Tick(20)
    assert(items.Count(container, "pc_pal_ration") == 4, "producer consumed the seed reserve")
    assert(auto:GetStatus().missing.seeds == 4, "seed reserve shortage was not explained")
    local x, y, z = inst.Transform:GetWorldPosition()
    for _, crop in ipairs(TheSim:FindEntities(x, y, z, 1, { "farm_plant" })) do track(crop) end
end)

add("automatic production draws only from the local workshop and explicit supply warehouse", function()
    base()
    local workshop, remote, ordinary = spawn("pc_pal_workshop"), supply(0), spawn("pc_pal_storage")
    workshop.components.pal_supply.owner = owner
    remote.Transform:SetPosition(origin.x + 1000, 0, origin.z + 1000)
    for _, inst in ipairs({ remote, ordinary }) do
        stack("berries", 3, inst.components.container)
        stack("seeds", 6, inst.components.container)
    end
    local auto = workshop.components.pal_autosupply
    auto:Tick(20)
    assert(auto.status == "missing_materials", "producer took remote or ordinary chest materials")
    local localstock = supply(0)
    stack("berries", 3, localstock.components.container)
    stack("seeds", 6, localstock.components.container)
    auto:Tick(20)
    assert(items.Count(workshop.components.container, "pc_pal_ration") == 4, "local warehouse ingredients were ignored")
    for _, inst in ipairs({ remote, ordinary }) do
        assert(items.Count(inst.components.container, "berries") == 3 and items.Count(inst.components.container, "seeds") == 6, "producer stole unrelated materials")
    end
end)

add("production queue survives saving and a full output without paying twice", function()
    base()
    local workshop = spawn("pc_pal_workshop")
    workshop.components.pal_supply.owner = owner
    stack("berries", 3, workshop.components.container)
    stack("seeds", 6, workshop.components.container)
    workshop.components.pal_autosupply:Tick(5)
    local saved = workshop:GetSaveRecord()
    workshop:Remove()
    local restored = track(assert(SpawnSaveRecord(saved)))
    return function()
        local auto, container = restored.components.pal_autosupply, restored.components.container
        near(auto.progress, 5, "queued progress was lost")
        assert(items.Count(container, "berries") == 0 and items.Count(container, "seeds") == 3, "queued materials changed during load")
        while container:NumItems() < container:GetNumSlots() do stack("rocks", 40, container) end
        auto:Tick(15)
        assert(auto.status == "output_full" and auto:GetStatus().progress == 100, "full output discarded the queued batch")
        container:RemoveItemBySlot(container:GetNumSlots()):Remove()
        auto:Tick(0)
        assert(items.Count(container, "pc_pal_ration") == 4 and auto.recipe == nil, "queued output was lost or duplicated")
        assert(auto.consumed.berries == 3 and auto.consumed.seeds == 3 and auto.produced.pc_pal_ration == 4, "queue paid twice")
    end
end)

add("industrial 996 produces a bounded gain even when training and traits hit the standard cap", function()
    local terminal = base()
    terminal.components.pal_base_terminal.level = 2
    local inst = pet("rocky", terminal)
    inst.components.pal_genetics:SetTraits({ "shadowworker", "innate_worker", "pretend_stable" })
    inst.components.pal_career.profile.xp.mine = calendar.ToSeconds(7)
    inst.components.pal_career.satisfaction = 100
    local vein = spawn("pc_pal_vein")
    local worker = inst.components.pal_worker
    local values = {}
    for _, mode in ipairs({ 2, 3 }) do
        inst.components.pal_sanity.mode = mode
        worker:Assign({ kind = "mine", target = vein })
        assert(worker:Step(0.5), "production completed before speed could be measured")
        values[#values + 1] = worker.progress
        worker:CancelJob()
    end
    assert(values[2] > values[1] and values[2] <= values[1] * 1.6 + 0.00001, "996 had no bounded production gain")
end)

add("harvested berries feed the crew before filling a nearer matching chest", function()
    local terminal = base()
    local inst, chest, feeder, bush = pet("rabbit", terminal), spawn("pc_pal_storage"), spawn("pc_pal_feeder"), spawn("berrybush")
    feeder.components.pal_supply.owner = owner
    feeder.Transform:SetPosition(origin.x + 10, 0, origin.z + 4)
    stack("berries", 1, chest.components.container)
    terminal.components.pal_base_terminal.candidates = { chest, feeder, bush }
    local worker = inst.components.pal_worker
    worker:Assign(assert(terminal.components.pal_base_terminal:JobFor(inst)))
    worker:Step(2)
    local cargo = assert(items.FirstCargo(inst), "berry harvest missing")
    local job = assert(terminal.components.pal_base_terminal:JobFor(inst))
    assert(job.kind == "deliver" and job.target == feeder, "near matching chest starved the feeder")
    worker:Assign(job)
    inst.Transform:SetPosition(feeder.Transform:GetWorldPosition())
    worker:Step(2)
    assert(items.Count(feeder.components.container, "berries") > 0, "harvest did not reach feeder")
    inst.components.pal_sanity.hunger = 50
    feeder.components.pal_feeder:FeedNearby()
    assert(inst.components.pal_sanity.hunger > 50, "crew could not eat the real harvested food")
    assert(items.Count(chest.components.container, "berries") == 1, "harvest was routed into the matching chest")
    stack("pc_pal_ration", 12, feeder.components.container)
    assert(terminal.components.pal_base_terminal:StorageFor(spawn("berries")) == chest, "saturated feeder still took priority over storage")
end)

add("industrial supplies unlock at the upgraded base levels", function()
    local terminal, workshop = base(), spawn("pc_pal_workshop")
    workshop.components.pal_supply.owner = owner
    local auto, container = workshop.components.pal_autosupply, workshop.components.container
    auto:SetTarget("pc_pal_ration", 0)
    auto:SetTarget("pc_pal_toolkit", 2)
    auto:SetTarget("pc_pal_spiritfeed", 2)
    stack("rocks", 2, container)
    stack("twigs", 2, container)
    stack("flint", 1, container)
    auto:Tick(30)
    assert(auto.status == "locked" and items.Count(container, "pc_pal_toolkit") == 0, "starter base made industrial supplies")
    terminal.components.pal_base_terminal.level = 2
    auto:Tick(30)
    assert(items.Count(container, "pc_pal_toolkit") == 2, "middle base could not make tools")
    stack("nightmarefuel", 1, container)
    stack("petals", 4, container)
    stack("berries", 2, container)
    auto:Tick(40)
    assert(items.Count(container, "pc_pal_spiritfeed") == 0, "middle base made advanced supplies")
    terminal.components.pal_base_terminal.level = 3
    auto:Tick(40)
    assert(items.Count(container, "pc_pal_spiritfeed") == 2, "advanced base could not make spirit feed")
end)

add("repeated half-day 996 shifts accumulate risk despite normal half-day breaks", function()
    local terminal, stock = base(), supply(20)
    terminal.components.pal_base_terminal.level = 2
    local inst = pet("rabbit", terminal)
    local worker, needs, career = inst.components.pal_worker, inst.components.pal_sanity, inst.components.pal_career
    career.satisfaction = 60
    needs.mode = 3
    local trace = {}
    local function segment(working, days)
        worker.working = working
        career:SetStatus(working and "working" or "offshift")
        local remaining = calendar.ToSeconds(days)
        while remaining > 0.000001 do
            local dt = math.min(2, remaining)
            needs:Tick(dt)
            remaining = remaining - dt
        end
    end
    for day = 1, 4 do
        if day > 1 then
            for _ = 1, 2 do
                local ration = stock.components.container:FindItem(function(item) return item.prefab == "pc_pal_ration" end)
                assert(ration ~= nil and needs:Feed(ration, nil, false), "pressure test could not provide real food")
            end
        end
        segment(true, 0.5)
        segment(false, 0.5)
        trace[#trace + 1] = { day = day, overwork = needs.overwork, sanity = needs.sanity, risk = needs.shadow_risk }
    end
    observe("long_term_996", trace)
    assert(needs.overwork >= require("palcraft/tuning").OVERWORK_SHADOW_DAYS and needs.shadow_risk, "normal night rest erased accumulated 996 pressure")
    assert(needs.stage == "normal" and needs.sanity > 0, "pressure trajectory became an unavoidable early collapse")
    local before = needs.overwork
    needs.mode = 2
    segment(true, 0.5)
    assert(needs.overwork < before and needs.overwork > 0, "standard work did not gradually lower pressure")
    assert(items.Count(stock.components.container, "pc_pal_ration") == 14, "pressure trajectory food was not conserved")
end)

add("active rest and an improved home relieve pressure without a calming or recall reset", function()
    local terminal = base()
    terminal.components.pal_base_terminal.level = 2
    local inst = pet("rabbit", terminal)
    local worker, needs, career = inst.components.pal_worker, inst.components.pal_sanity, inst.components.pal_career
    needs.overwork, needs.shadow_risk, needs.hunger, needs.sanity = 2, true, 100, 100
    worker.recovering = true
    assert(worker:NeedsRecovery(), "full needs instantly cancelled requested pressure recovery")
    career:SetStatus("resting")
    needs:Tick(calendar.ToSeconds(0.25))
    local outdoor = 2 - needs.overwork
    local home = spawn("pc_pal_bed")
    home.components.pal_rest.owner = owner
    home.components.pal_workplace.base = terminal.components.pal_base_terminal.id
    home.components.pal_workplace.quality = 2
    assert(home.components.pal_workplace:Assign(inst, false))
    worker.rest_target, needs.overwork = home, 2
    needs:Tick(calendar.ToSeconds(0.25))
    assert(2 - needs.overwork > outdoor and needs.overwork > 0, "improved home did not provide stronger gradual recovery")
    needs.overwork, needs.sanity = 1.4, 0
    needs:Breakdown()
    needs:Calm(20)
    assert(needs.stage == "normal" and needs.shadow_risk, "calming erased accumulated risk")
    near(needs.overwork, 1.4, "calming pressure")
    local saved = assert(inst.components.pal_companion:GetRecord())
    inst:Remove()
    local restored = pet("rabbit", terminal)
    restored.components.pal_companion:ApplyRecord(saved)
    near(restored.components.pal_sanity.overwork, 1.4, "stored pressure")
    assert(restored.components.pal_sanity.shadow_risk, "storing a record cleared pressure risk")
end)

PalCraftEconomyQA = { checks = 0, failures = 0, done = false, accelerated = true }
local function cleanup()
    for i = #created, 1, -1 do
        local inst = created[i]
        if inst:IsValid() then
            for _, name in ipairs({ "container", "inventory" }) do
                local component = inst.components[name]
                for _, item in pairs(component ~= nil and (component.slots or component.itemslots) or {}) do
                    if item:IsValid() then item:Remove() end
                end
            end
            inst:Remove()
        end
        created[i] = nil
    end
    economy.Invalidate(owner)
end
local function run(index)
    local case = cases[index]
    if case == nil then
        PalCraftEconomyQA.done = true
        print(string.format("[Pal-Craft Economy] RESULT %d checks, %d failures", PalCraftEconomyQA.checks, PalCraftEconomyQA.failures))
        return
    end
    local ok, result = pcall(case.fn)
    TheWorld:DoTaskInTime(0.1, function()
        if ok and type(result) == "function" then ok, result = pcall(result) end
        PalCraftEconomyQA.checks = PalCraftEconomyQA.checks + 1
        if not ok then PalCraftEconomyQA.failures = PalCraftEconomyQA.failures + 1 end
        print("[Pal-Craft Economy] " .. (ok and "PASS " or "FAIL ") .. case.name .. (ok and "" or ": " .. tostring(result)))
        cleanup()
        TheWorld:DoTaskInTime(0.1, function() run(index + 1) end)
    end)
end
TheWorld:PushEvent("ms_setclocksegs", { day = 16, dusk = 0, night = 0 })
TheWorld:DoTaskInTime(0, function() run(1) end)
