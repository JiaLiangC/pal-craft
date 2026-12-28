local logistics = require("palcraft/logistics")
local skills = require("palcraft/pal_skills")
local talents = require("palcraft/talents")
local M = { ELECTRIC_INTERRUPT_COOLDOWN = 4, Skills = skills.Ordered, SkillNames = {} }
for _, id in ipairs(skills.Ordered) do M.SkillNames[id] = skills.Skills[id].name end
local has = skills.IsEquipped
M.Has = has
local function peers(pet) return require("palcraft/registry").Peers(pet) end
local seeds = { evergreen = "pinecone", evergreen_sparse = "pinecone", deciduoustree = "acorn", twiggytree = "twiggy_nut", palmconetree = "palmcone_seed" }
function M.SeedFor(tree) return tree and seeds[tree.prefab] end
function M.PlantSeed(base, pet, hole)
    local progress = require("palcraft/camp_progress")
    if TheWorld.ismastersim == false or not require("palcraft/access").CanUse(base, pet.components.pal_companion.owner)
        or not require("palcraft/pal_alife_policies").FarmTarget(hole, "plant") then return false end
    local source = base:SeedSource()
    local seed = source and base:TakeSeed(source)
    if not seed then return false end
    local prefab, plot = seed.prefab, progress.Plot(hole)
    if seed.components.farmplantable and seed.components.farmplantable:Plant(hole, pet) then
        logistics.Record(base, "used", prefab, 1)
        progress.Plant(base, plot)
        return true
    end
    if seed:IsValid() and (not source:IsValid() or not source.components.container:GiveItem(seed)) then
        require("palcraft/items").Drop(seed, pet)
    end
    return false
end
function M.CarriedSeed(pet, name)
    for _, slots in ipairs({ pet.components.inventory and pet.components.inventory.itemslots or {}, pet.components.container and pet.components.container.slots or {} }) do
        for _, item in pairs(slots) do if item:IsValid() and item.prefab == name and item.components.deployable then return item end end
    end
end
function M.Replant(base, pet, prefab, x, z)
    local name = seeds[prefab]
    if not base.replant or not name then return false end
    local seed = M.CarriedSeed(pet, name)
    if not seed then return false end
    for i = 0, 23 do
        local angle, radius = i % 8 * math.pi / 4, 4 + math.floor(i / 8) * 2
        local point = Vector3(x + math.cos(angle) * radius, 0, z + math.sin(angle) * radius)
        if not require("palcraft/forestry").ProtectedPoint(base, point.x, point.z) and seed.components.deployable:CanDeploy(point, nil, pet) then
            local piece = require("palcraft/items").TakeOne(seed)
            if not piece then return false end
            if piece.components.deployable:Deploy(point, pet) then logistics.Record(base, "used", name, 1) return true end
            if piece:IsValid() and not pet.components.inventory:GiveItem(piece) then require("palcraft/items").Drop(piece, pet) end
            return false
        end
    end
    return false
end
local function canTreat(pet, patient, spa, base)
    if not pet:IsValid() or not patient or not patient:IsValid() or not spa or not spa:IsValid()
        or not base or base.removed or not base.inst:IsValid() then return false end
    local worker, other, health = pet.components.pal_worker, patient.components.pal_worker, patient.components.health
    return worker and other and worker.base == base.inst and other.base == base.inst
        and not worker.standby and not worker.pending_release and not other.pending_release
        and (worker.virtual == true) == (other.virtual == true) and (other.virtual or other.rest_target == spa)
        and not pet._pal_sleeping and not pet._pal_defense and not patient._pal_defense
        and not pet.components.health:IsDead() and health and not health:IsDead()
        and not (health.IsInvincible and health:IsInvincible())
        and health.currenthealth < (health.GetMaxWithPenalty and health:GetMaxWithPenalty() or health.maxhealth)
        and not pet.components.combat.target and not patient.components.combat.target
        and pet:GetDistanceSqToInst(patient) <= 16 ^ 2 and patient:GetDistanceSqToInst(spa) <= 16 ^ 2
        and spa.components.pal_rest and spa.components.pal_rest.spa
        and base:IsMember(pet.components.pal_companion.owner) and base:IsMember(patient.components.pal_companion.owner)
        and require("palcraft/access").CanShare(pet, patient)
        and (patient._pal_aid_until or 0) <= GetTime() and (pet._pal_next_treat or 0) <= GetTime()
end

local function treat(pet, patient, spa, base)
    local health = patient.components.health
    local escrow = logistics.Extract(logistics.Sources(base), { honey = 1 })
    if not escrow then return false end
    if not canTreat(pet, patient, spa, base) or patient.components.health ~= health then
        logistics.Rollback(escrow)
        return false
    end
    local duo = require("palcraft/pal_world_loop")
    local paired = duo.CanPair(pet, patient, "heal")
    local bonus = base.district_cache and base.district_cache.bonuses.rest_recovery or 0
    local effect = require("palcraft/pal_growth").GetStats(pet).care
    local before = health.currenthealth
    local ok, err = pcall(health.DoDelta, health, health.maxhealth * 0.15 * effect * (1 + bonus) * (paired and 1.15 or 1), true, "pal_care")
    if health.currenthealth <= before then
        logistics.Rollback(escrow)
        if not ok then error(err, 0) end
        return false
    end
    pet._pal_next_treat = GetTime() + 10
    logistics.ConsumeEscrow(escrow, base)
    if not ok then error(err, 0) end
    if not pet:IsValid() or not patient:IsValid() or not spa:IsValid() or base.removed then return true end
    pet.components.pal_worker:NoteActivity("heal", spa)
    patient.components.pal_worker:NoteActivity("heal", spa)
    if paired then duo.TriggerDuoHandshake(pet, patient) end
    base:MarkActivity("healed", spa, pet)
    return true, health:GetPercent()
end

function M.Treat(pet, patient, spa)
    local worker = pet.components.pal_worker
    local base = worker and worker.base and worker.base.components.pal_base_terminal
    if TheWorld.ismastersim == false or pet._pal_treating or not canTreat(pet, patient, spa, base) then return false end
    pet._pal_treating = true
    local ok, applied, percent = pcall(treat, pet, patient, spa, base)
    pet._pal_treating = nil
    if not ok then error(applied, 0) end
    return applied, percent
end
function M.Cooperate(pet, kind, anchor)
    local worker = pet.components.pal_worker
    if not worker or not anchor then return end
    worker:NoteActivity(kind, anchor)
    local loop = require("palcraft/pal_world_loop")
    for other in peers(pet) do
        local ow = other:IsValid() and other.components.pal_worker
        if other ~= pet and ow and other:GetDistanceSqToInst(anchor) <= 20 ^ 2 then
            local job = ow.job
            if kind == "cooked" and job and job.kind == "cool"
                or kind == "smelted" and job and job.kind == "cool"
                or kind == "apiary" and ow.last_activity and ow.last_activity.kind == "farm" and GetTime() - ow.last_activity.time <= 30
                or kind == "replant" and ow.last_activity and ow.last_activity.kind == "water" and GetTime() - ow.last_activity.time <= 30 then ow:NoteActivity(kind, anchor) end
            loop.TriggerDuoHandshake(pet, other)
        end
    end
end
function M.WorkMultiplier(pet, kind)
    if kind == "chop" then
        if has(pet, "work_chant") then return 1.18 end
        for other in peers(pet) do
            if other:IsValid() and other ~= pet and other:GetDistanceSqToInst(pet) <= 24 ^ 2
                and other.components.pal_worker.working and has(other, "work_chant") then return 1.18 end
        end
    end
    if kind == "mine" and has(pet, "rock_smash") then return 1.20 end
    if (kind == "smelt" or kind == "kindle") and has(pet, "hearth_cook") then return 1.20 end
    if (kind == "haul" or kind == "deliver") and has(pet, "bulk_haul") then return 1.25 end
    return 1
end
local function traceElement(pet, target, element)
    pet._pal_last_element = { target = target, element = element, time = GetTime() }
    if not TheWorld.state.israining then return end
    for other in peers(pet) do
        local hit = other._pal_last_element
        if other:IsValid() and other ~= pet and hit and hit.target == target and GetTime() - hit.time <= 8
            and ((element == "ice" and hit.element == "lightning") or (element == "lightning" and hit.element == "ice")) then
            M.Cooperate(other, "storm", target) M.Cooperate(pet, "storm", target)
        end
    end
end
function M.OnElementHit(pet, target, element)
    if not target or not target:IsValid() then return false end
    if element == "fire" then
        if target:HasTag("web") and not target:HasTag("structure") then
            if target.components.burnable then target.components.burnable:Ignite(nil, pet) end
        end
        if target.components.freezable and target.components.freezable:IsFrozen() then target.components.freezable:Unfreeze() end
        return true
    end
    if target:HasTag("epic") or target:HasTag("player") or target:HasTag("pal_companion") then return false end
    local moist = TheWorld.state.israining or target.components.moisture and target.components.moisture:GetMoisture() > 0
        or target.GetIsWet and target:GetIsWet()
    if element == "ice" and moist and target.components.freezable then
        target.components.freezable:AddColdness(2) traceElement(pet, target, "ice") return true
    elseif (element == "lightning" or element == "electric" or element == "thunder") and moist then
        if (target._pal_electric_until or 0) > GetTime() then return false end
        target._pal_electric_until = GetTime() + M.ELECTRIC_INTERRUPT_COOLDOWN
        target:PushEvent("attacked", { attacker = pet, damage = 0, stimuli = "electric" })
        traceElement(pet, target, "lightning")
        return true
    end
    return false
end
function M.Trigger(pet, skill_id, target)
    return skills.RequestSkill(pet, skill_id, target, { manual = true })
end
function M.OnSkillHit(pet, id, target)
    if not target or not target.IsValid or not target:IsValid() then return end
    -- SkillEffects has already resolved freezing and interruption on each hit.
    if id == "cold_breath" or id == "ice_shatter" then traceElement(pet, target, "ice")
    elseif id == "thunder_interrupt" or id == "thunder_descent" then traceElement(pet, target, "lightning") end
    if id == "web_ambush" then target._pal_web_partner, target._pal_web_until = pet, GetTime() + 4 end
    if id == "pack_pounce" and target._pal_web_partner and (target._pal_web_until or 0) > GetTime() then
        M.Cooperate(target._pal_web_partner, "combat", target) M.Cooperate(pet, "combat", target)
    end
end
function M.TendGarden(pet, anchor)
    local x, y, z = anchor.Transform:GetWorldPosition()
    local worker = pet.components.pal_worker
    local base = worker.base and worker.base.components.pal_base_terminal
    if base and has(pet, "honey_tend") then
        local farmTarget = require("palcraft/pal_alife_policies").FarmTarget
        for _, crop in ipairs(TheSim:FindEntities(x, y, z, 20, { "tendable_farmplant" }, { "INLIMBO" })) do
            if talents.CanAssist(base, pet, crop) and farmTarget(crop, "tend") then
                crop.components.farmplanttendable:TendTo(pet)
                crop._pal_work_cooldown = GetTime() + 30
            end
        end
    end
    if base and require("palcraft/pal_district").GetBonus(base, "flower_every") > 0 then
        base.honey_cycles = (base.honey_cycles or 0) + 1
        if base.honey_cycles % 3 == 0 then
            local point = Vector3(x + math.random(-8, 8), y, z + math.random(-8, 8))
            if require("palcraft/rules").SafeGround(point.x, point.y, point.z) then
                local flower = SpawnPrefab("flower")
                if flower then flower.Transform:SetPosition(point:Get()) end
            end
        end
    end
end
function M.HarvestBee(pet, hive, capture)
    local harvestable = hive.components.harvestable
    if not harvestable or not harvestable:CanBeHarvested() then return false end
    local x, y, z = hive.Transform:GetWorldPosition()
    local before = {}
    for _, item in ipairs(TheSim:FindEntities(x, y, z, 8, { "_inventoryitem" }, { "INLIMBO" })) do before[item.GUID] = true end
    if harvestable:Harvest(nil) == false then return false end
    for _, item in ipairs(TheSim:FindEntities(x, y, z, 8, { "_inventoryitem" }, { "INLIMBO" })) do
        if not before[item.GUID] and item.prefab == (harvestable.product or "honey") and not item.components.inventoryitem.owner then
            if capture then capture(item) else pet.components.pal_worker:Pickup(item) end
        end
    end
    return true
end
function M.Fish(pet, pond, rod)
    local fishable = pond and pond.components.fishable
    local uses = rod and rod:IsValid() and rod.components.finiteuses
    if not fishable or not uses or uses:GetUses() < 1 or not fishable.HookFish
        or type(fishable.fishleft) ~= "number" or fishable.fishleft < 1 then return false end
    local stock = fishable.fishleft
    local caught = fishable:HookFish(pet)
    local fish = type(caught) == "string" and SpawnPrefab(caught) or type(caught) == "table" and caught
    if not fish or not fish.IsValid or not fish:IsValid() or not fish.components.inventoryitem then
        fishable.fishleft = stock return false
    end
    fishable.fishleft = math.min(fishable.fishleft, stock - 1)
    if fishable.RemoveFish then fishable:RemoveFish(fish) end
    fish.persists = true
    if fish.entity and fish.entity.Show then fish.entity:Show() end
    if fish.DynamicShadow and fish.DynamicShadow.Enable then fish.DynamicShadow:Enable(true) end
    if fish.ReturnToScene then fish:ReturnToScene() end
    fish.Transform:SetPosition(pet.Transform:GetWorldPosition())
    uses:Use(1)
    local prefab = fish.prefab
    if not pet.components.inventory:GiveItem(fish) and fish:IsValid() then require("palcraft/items").Drop(fish, pet) end
    local base = pet.components.pal_worker.base
    logistics.Record(base and base.components.pal_base_terminal, "produced", prefab, 1)
    return true
end
function M.TagAroma(item, base)
    if not item or not item:IsValid() then return end
    if item._pal_camp_aroma then return end
    item._pal_camp_aroma = true item:AddTag("pal_camp_aroma")
    if item.components.perishable then
        item.components.perishable:SetPercent(math.min(1, item.components.perishable:GetPercent()))
        item.components.perishable.localPerishMultiplyer = (item.components.perishable.localPerishMultiplyer or 1) * 0.85
    end
    item:PushEvent("pal_camp_aroma", { mood = 5, perish_multiplier = 0.85, stray_affection = 2 })
end
function M.Cook(pet, pot, dt)
    local stewer, container = pot.components.stewer, pot.components.container
    local worker = pet.components.pal_worker
    local base = worker.base and worker.base:IsValid() and worker.base.components.pal_base_terminal
    if not stewer or not base then worker:CancelJob("blocked") return false end
    if stewer:IsCooking() then
        if stewer.LongUpdate then stewer:LongUpdate(math.max(0, dt * 0.20)) end
        return true
    end
    if stewer.IsDone and stewer:IsDone() then
        local before = {}
        for _, item in pairs(pet.components.inventory.itemslots) do before[item] = logistics.Quantity(item) end
        local harvest = stewer.Harvest and stewer:Harvest(pet)
        if harvest ~= false then
            base:MarkActivity("cooked", pot, pet)
            M.Cooperate(pet, "cooked", pot)
            local chance = require("palcraft/pal_district").GetBonus(base, "aroma_chance")
            for _, item in pairs(pet.components.inventory.itemslots) do
                if logistics.Quantity(item) > (before[item] or 0) then
                    -- A harvested meal replaces its cooking promise. Don't claim a pre-existing private stack.
                    if not before[item] and worker.base == base.inst and not worker.followonly
                        and item.components.inventoryitem and item.components.inventoryitem.owner == pet then
                        item._alife_route = pet.components.pal_genetics.id
                    end
                    if math.random() < chance then M.TagAroma(item, base) end
                    logistics.Record(base, "produced", item.prefab, logistics.Quantity(item) - (before[item] or 0))
                    require("palcraft/camp_progress").Output(base,"cooked",item.prefab)
                end
            end
        end
        worker:CancelJob() return true
    end
    if not container or next(container.slots) ~= nil then worker:CancelJob("blocked") return false end
    local escrow = logistics.Extract(logistics.Sources(base), { smallmeat = 1, berries = 3 })
    if not escrow then worker:CancelJob("blocked") worker:SetStatus("blocked", "厨房缺肉或浆果，保留底线不取用", "warehouse") return false end
    local inserted = {}
    for _, row in ipairs(escrow) do
        while row.item:IsValid() and logistics.Quantity(row.item) > 0 do
            local single = require("palcraft/items").TakeOne(row.item)
            if not single then break end
            if not container:GiveItem(single) then
                if single:IsValid() then row.source.component:GiveItem(single) end
                for _, existing in ipairs(inserted) do
                    if existing.item:IsValid() then
                        existing.item.components.inventoryitem:RemoveFromOwner(true)
                        existing.source.component:GiveItem(existing.item)
                    end
                end
                logistics.Rollback(escrow) worker:CancelJob("blocked") return false
            end
            inserted[#inserted + 1] = { item = single, source = row.source }
            if single == row.item then break end
        end
    end
    if stewer.StartCooking then stewer:StartCooking(pet) end
    if stewer:IsCooking() or stewer.IsDone and stewer:IsDone() then
        logistics.Record(base, "used", "smallmeat", 1) logistics.Record(base, "used", "berries", 3)
        require("palcraft/camp_progress").Process(base,{berries=3,smallmeat=1},"meatballs")
        if has(pet, "frugal_recipe") and math.random() < 0.2 then
            local saved = SpawnPrefab("berries")
            if saved then
                local returned = false
                for _, source in ipairs(logistics.Sources(base)) do
                    local ok = source.base and logistics.Accepts(base, source.inst, saved)
                    if ok and source.component:GiveItem(saved) then returned = true break end
                end
                if not returned and saved:IsValid() then require("palcraft/items").Drop(saved, pot) end
            end
        end
        return true
    end
    for _, row in ipairs(inserted) do
        if row.item:IsValid() then row.item.components.inventoryitem:RemoveFromOwner(true) row.source.component:GiveItem(row.item) end
    end
    worker:CancelJob("blocked") return false
end
local function tidyPickup(pet, worker)
    local base = worker.base and worker.base:IsValid() and worker.base.components.pal_base_terminal
    if not base and not worker.scavenge then return end
    local x, y, z = pet.Transform:GetWorldPosition()
    local best, score
    for _, item in ipairs(TheSim:FindEntities(x, y, z, 16, { "_inventoryitem" }, { "INLIMBO" })) do
        if (not worker.job or item ~= worker.job.target) and worker:CanPickup(item)
            and (worker.scavenge or talents.CanAssist(base, pet, item) and base:StorageFor(item, pet)) then
            local priority = base and talents.Preference(pet, "haul", item, base) or 0
            priority = priority - math.sqrt(pet:GetDistanceSqToInst(item))
            if not score or priority > score then best, score = item, priority end
        end
    end
    if best then worker:Pickup(best) end
end
function M.Tick(pet, near, owner)
    local worker = pet.components.pal_worker
    if not worker or worker.virtual or TheWorld.ismastersim == false or pet.components.health:IsDead()
        or pet.IsAsleep and pet:IsAsleep() or (pet._pal_next_field or 0) > GetTime() then return end
    pet._pal_next_field = GetTime() + 4
    local cargo = worker:Cargo()
    local urgent = talents.Urgent(cargo)
    local speed = urgent and has(pet, "rush_delivery") and 1.25 or 1
    if urgent and worker.base then speed = speed * (1 + require("palcraft/pal_district").GetBonus(worker.base, "urgent_speed")) end
    if pet.components.locomotor and pet.components.locomotor.SetExternalSpeedMultiplier then pet.components.locomotor:SetExternalSpeedMultiplier(pet, "pal_delivery", speed) end
    local preserve = require("palcraft/pal_growth").GetStats(pet).perish
    if preserve < 1 and not pet.components.preserver then pet:AddComponent("preserver") end
    if pet.components.preserver then pet.components.preserver:SetPerishRateMultiplier(preserve) end
    if near and owner and not worker.standby and (worker.followonly or not worker.base)
        and owner:IsValid() and pet:GetDistanceSqToInst(owner) <= 16 ^ 2 then
        talents.Adventure(pet, owner)
    end
    if worker.working and not pet._pal_defense and has(pet, "tidy_pickup") and worker:HasRoom() then
        tidyPickup(pet, worker)
    end
end
return M
