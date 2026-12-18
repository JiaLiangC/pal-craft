local logistics = require("palcraft/logistics")
local M = { ELECTRIC_INTERRUPT_COOLDOWN = 4 }
M.Skills = {
    "work_chant", "timber_combo", "replant", "rock_smash", "ore_scent", "bulk_haul", "rush_delivery", "fresh_saddle",
    "tidy_pickup", "hearth_cook", "frugal_recipe", "frost_firefight", "honey_tend", "sample_sort",
    "pack_pounce", "shadow_fang", "flame_combo", "firestorm", "cold_breath", "ice_shatter", "thunder_interrupt", "thunder_descent",
    "horn_intercept", "rock_shell", "thorn_aura", "combo_slam", "web_ambush", "honey_aid", "life_bloom", "agile_escape",
    "shadow_curtain", "despair_hammer", "void_raid", "abyss_devour", "enlightened_beam", "crystal_burst", "lunar_stomp", "lunar_shelter",
}
M.SkillNames = {}
local names = { "干劲号子", "连斧破木", "顺手补种", "重锤碎石", "矿脉嗅觉", "大宗驮运", "急单飞奔", "保鲜鞍囊", "顺手归拢", "灶火掌勺", "精打细算", "冰霜灭火", "蜜香照料", "样品整理",
    "群猎扑击", "影牙破甲", "炽焰连袭", "烈焰风暴", "寒流吐息", "碎冰重击", "雷鸣打断", "苍雷降临", "铁角截击", "岩盾缩壳", "反震荆棘", "连击重压", "织网伏击", "蜂蜜急救", "生命绽放", "灵动脱身",
    "暗影幕布", "绝望重锤", "虚空突袭", "深渊吞噬", "启迪光束", "晶霜爆裂", "月震重踏", "月华庇护" }
for i, id in ipairs(M.Skills) do M.SkillNames[id] = names[i] end
local function has(pet, id)
    local data = pet.components.pal_companion and pet.components.pal_companion:GetRecord()
    for _, skill in ipairs(data and data.skills or {}) do if skill == id then return true end end
    return false
end
M.Has = has
local function peers(pet) return require("palcraft/registry").Peers(pet) end
local seeds = { evergreen = "pinecone", evergreen_sparse = "pinecone", deciduoustree = "acorn", twiggytree = "twiggy_nut", palmconetree = "palmcone_seed" }
function M.SeedFor(tree) return tree and seeds[tree.prefab] end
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
function M.Treat(pet, patient, spa)
    local worker, health = pet.components.pal_worker, patient and patient.components.health
    if not worker or worker.standby or pet._pal_sleeping or not worker.base or not health or health:IsDead() or health:GetPercent() >= 1
        or pet.components.combat.target or patient.components.combat.target or pet:GetDistanceSqToInst(patient) > 16 ^ 2
        or not spa or not spa.components.pal_rest or not spa.components.pal_rest.spa or patient:GetDistanceSqToInst(spa) > 16 ^ 2
        or not require("palcraft/access").CanShare(pet, patient) or (pet._pal_next_treat or 0) > GetTime() then return false end
    local base = worker.base.components.pal_base_terminal
    if not logistics.Spend(base, nil, { honey = 1 }) then return false end
    pet._pal_next_treat = GetTime() + 10
    local duo = require("palcraft/pal_world_loop")
    worker:NoteActivity("heal", spa)
    local paired = false
    if patient.components.pal_worker then patient.components.pal_worker:NoteActivity("heal", spa) paired = duo.TriggerDuoHandshake(pet, patient) end
    local bonus = base.district_cache and base.district_cache.bonuses.rest_recovery or 0
    local effect = require("palcraft/pal_growth").GetStats(pet).healing
    health:DoDelta(health.maxhealth * 0.15 * effect * (1 + bonus) * (paired and 1.15 or 1), true, "pal_care")
    base:MarkActivity("healed", spa, pet)
    return true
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
    local skills = logistics.Optional("pal_skills")
    if not skills or not skills.TriggerSkill then return false, "SKILLS_UNAVAILABLE" end
    local ok, result = skills.TriggerSkill(pet, skill_id, target)
    if ok then M.OnSkillExecuted(pet, skill_id, target) end
    return ok, result
end
function M.OnSkillExecuted(pet, id, target)
    if not target or not target.IsValid or not target:IsValid() then return end
    if id == "flame_combo" or id == "firestorm" then M.OnElementHit(pet, target, "fire")
    elseif id == "cold_breath" or id == "ice_shatter" then M.OnElementHit(pet, target, "ice")
    elseif id == "thunder_interrupt" or id == "thunder_descent" then M.OnElementHit(pet, target, "lightning") end
    if id == "web_ambush" then target._pal_web_partner, target._pal_web_until = pet, GetTime() + 4 end
    if id == "pack_pounce" and target._pal_web_partner and (target._pal_web_until or 0) > GetTime() then
        M.Cooperate(target._pal_web_partner, "combat", target) M.Cooperate(pet, "combat", target)
    end
end
function M.TendGarden(pet, anchor)
    local x, y, z = anchor.Transform:GetWorldPosition()
    local farmTarget = require("palcraft/pal_alife_policies").FarmTarget
    for _, crop in ipairs(TheSim:FindEntities(x, y, z, 20, { "tendable_farmplant" }, { "INLIMBO" })) do
        if farmTarget(crop, "tend") then crop.components.farmplanttendable:TendTo(pet) end
    end
    local worker = pet.components.pal_worker
    local base = worker.base and worker.base.components.pal_base_terminal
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
    harvestable:Harvest(nil)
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
function M.Tick(pet, near, owner)
    local worker = pet.components.pal_worker
    if not worker or pet.IsAsleep and pet:IsAsleep() or (pet._pal_next_field or 0) > GetTime() then return end
    pet._pal_next_field = GetTime() + 4
    local id = pet.pal_species and pet.pal_species.id
    local cargo = worker:Cargo()
    local urgent = cargo and (cargo.prefab == "pc_pal_ration" or cargo.prefab == "healingsalve" or cargo.prefab == "bandage" or cargo.prefab == "moonglass_charged")
    local speed = urgent and has(pet, "rush_delivery") and 1.25 or 1
    if urgent and worker.base then speed = speed * (1 + require("palcraft/pal_district").GetBonus(worker.base, "urgent_speed")) end
    if pet.components.locomotor and pet.components.locomotor.SetExternalSpeedMultiplier then pet.components.locomotor:SetExternalSpeedMultiplier(pet, "pal_delivery", speed) end
    local preserve = require("palcraft/pal_growth").GetStats(pet).perish
    if preserve < 1 and not pet.components.preserver then pet:AddComponent("preserver") end
    if pet.components.preserver then pet.components.preserver:SetPerishRateMultiplier(preserve) end
    if worker.followonly and near and owner and (id == "mole" or id == "bat" or id == "cave_bat") then
        local x, y, z = pet.Transform:GetWorldPosition()
        for _, ore in ipairs(TheSim:FindEntities(x, y, z, 24, { "MINE_workable" }, { "INLIMBO" })) do
            if owner.components.talker and (owner._pal_ore_notice or 0) <= GetTime() then
                owner._pal_ore_notice = GetTime() + 30 owner.components.talker:Say("伙伴闻到了附近的矿脉") break
            end
        end
    end
    if has(pet, "tidy_pickup") and worker.working and worker:HasRoom() then
        local x, y, z = pet.Transform:GetWorldPosition()
        for _, item in ipairs(TheSim:FindEntities(x, y, z, 16, { "_inventoryitem" }, { "INLIMBO" })) do if worker:Pickup(item) then break end end
    end
end
return M
