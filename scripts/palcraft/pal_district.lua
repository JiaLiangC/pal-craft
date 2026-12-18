local logistics = require("palcraft/logistics")
local registry = require("palcraft/registry")
local M = {}
local TILE = 4

M.Districts = {
    { id = "golden_forestry", name = "黄金林场", radius = 4, event = "handoff",
        bonuses = { loading_speed = 0.25, handoff_mood = 4 }, hint = "木牌旁4格内放授权中转箱，让伐木伙伴与运输牛真实交接" },
    { id = "aroma_kitchen", name = "香气厨房", radius = 4, event = "cooked",
        bonuses = { aroma_chance = 0.60, aroma_mood = 5, aroma_perish = 0.15, stray_affection = 2 },
        hint = "锅旁4格内摆冰箱和授权食材箱，由厨师出锅一次" },
    { id = "bee_garden", name = "蜜蜂花园", radius = 5, event = "apiary",
        bonuses = { flower_every = 3, tend_on_harvest = 1 }, hint = "蜂箱旁5格内种4朵花、2块农田，让养蜂伙伴采蜜" },
    { id = "rehab_courtyard", name = "康复庭院", radius = 4, event = "healed",
        bonuses = { rest_recovery = 0.25, clear_storm_fright = 1 }, hint = "温泉旁4格内放改善窝，让治疗伙伴接待伤员" },
    { id = "logistics_hub", name = "物流中心", radius = 5, event = "delivered",
        bonuses = { urgent_speed = 0.20, merged_delivery = 1 }, hint = "监工台或主仓旁5格内授权3种类别箱子，并完成配送" },
    { id = "hearth_forge", name = "炉火工坊", radius = 4, event = "smelted",
        bonuses = { smelt_time_reduction = 0.15, fuel_refund_chance = 0.20 }, hint = "熔炉旁4格内放燃料箱和矿石箱，并完成一炉" },
}

local function is(inst, prefab, component)
    return inst and inst:IsValid() and (inst.prefab == prefab or component and inst.components[component] ~= nil)
end
local function close(a, b, radius) return a:GetDistanceSqToInst(b) <= (radius * TILE) ^ 2 end
local function objects(base)
    local result, seen = {}, {}
    local function add(inst)
        if inst and inst:IsValid() and not seen[inst] then result[#result + 1], seen[inst] = inst, true end
    end
    add(base.inst)
    if TheSim then
        local x, y, z = base.inst.Transform:GetWorldPosition()
        for _, inst in ipairs(TheSim:FindEntities(x, y, z, base.radius or 40, nil, { "INLIMBO", "FX" })) do add(inst) end
    end
    for _, inst in ipairs(base.candidates or {}) do add(inst) end
    for station in registry.Stations() do
        local workplace = station:IsValid() and station.components.pal_workplace
        if workplace and workplace.base == base.id then
            add(station)
            for _, box in ipairs(logistics.FieldStorage(base, station)) do add(box) end
        end
    end
    return result
end

local function condition(def, anchor, all, base)
    local peers, categories, flowers, farms, farmtiles = {}, {}, 0, 0, {}
    local fridge, food, bed, fuel, ore, box
    for _, inst in ipairs(all) do
        if inst ~= anchor and close(anchor, inst, def.radius) then
            local policy = inst.components.pal_storage_owner
            local authorized = policy and require("palcraft/access").CanUse(base, policy.owner)
            if inst:HasTag("flower") then flowers = flowers + 1 end
            if inst:HasTag("soil") or inst:HasTag("farm_plant") then
                local x, _, z = inst.Transform:GetWorldPosition()
                local tile = math.floor(x / 4) .. ":" .. math.floor(z / 4)
                if not farmtiles[tile] then farms, farmtiles[tile] = farms + 1, true end
            end
            if inst:HasTag("fridge") then fridge = inst end
            if authorized then
                if policy.filter ~= "all" and policy.filter ~= "closed" then categories[policy.filter] = inst end
                if policy.filter == "food" and policy.auto then food = inst end
                if policy.filter == "fuel" or policy.filter == "wood" then fuel = inst end
                if policy.filter == "ore" then ore = inst end
                if logistics.IsWarehouse(inst) and (def.id ~= "golden_forestry"
                    or anchor.components.pal_workplace and anchor.components.pal_workplace.source == logistics.ID(inst)) then box = inst end
            end
            if is(inst, "pc_pal_bed_improved") or inst.components.pal_rest and inst.components.pal_rest:Quality() >= 65 and not inst.components.pal_rest.spa then bed = inst end
        end
    end
    local ready = false
    if def.id == "golden_forestry" then
        local workplace = anchor.components.pal_workplace
        ready = workplace and workplace.source and box and logistics.ID(box) == workplace.source
        if ready then peers = { box } end
    elseif def.id == "aroma_kitchen" then ready, peers = fridge and food, { fridge, food }
    elseif def.id == "bee_garden" then ready = flowers >= 4 and farms >= 2
    elseif def.id == "rehab_courtyard" then ready, peers = bed ~= nil, { bed }
    elseif def.id == "logistics_hub" then
        for _, inst in pairs(categories) do peers[#peers + 1] = inst end
        ready = #peers >= 3
    elseif def.id == "hearth_forge" then ready, peers = fuel and ore and fuel ~= ore, { fuel, ore } end
    return ready == true or type(ready) == "table", peers
end
local function anchorFor(id, inst, base)
    if id == "golden_forestry" then return inst.components.pal_workplace and inst.components.pal_workplace.configurable end
    if id == "aroma_kitchen" then return inst.components.stewer ~= nil end
    if id == "bee_garden" then return inst:HasTag("beebox") end
    if id == "rehab_courtyard" then return inst.components.pal_rest and inst.components.pal_rest.spa end
    if id == "logistics_hub" then return inst == base.inst or logistics.IsWarehouse(inst) end
    if id == "hearth_forge" then return inst.components.pal_furnace ~= nil end
end
local function link(a, b, kind, label, radius)
    return { from = a.GUID, to = b.GUID, kind = kind, label = label, radius = radius,
        color = kind == "synergy" and "green" or kind == "conflict" and "red" or "gold",
        dashed = kind ~= "synergy" }
end

function M.EvaluateBase(base_inst)
    local base = base_inst and (base_inst.components and base_inst.components.pal_base_terminal or base_inst)
    local result = { active = {}, hints = {}, links = {}, bonuses = {}, districts = {} }
    if not base or not base.inst or not base.inst:IsValid() then return result end
    local all = objects(base)
    base.district_seen = base.district_seen or {}
    for _, def in ipairs(M.Districts) do
        local enabled, found, built = false, nil, false
        for _, anchor in ipairs(all) do
            if anchorFor(def.id, anchor, base) then
                local ready, peers = condition(def, anchor, all, base)
                built = built or ready
                local evidence = (base.activities or {})[def.event]
                local actual = evidence and evidence.anchor == (anchor.GUID or 0)
                if ready and actual then enabled, found = true, anchor end
                for _, peer in ipairs(peers) do
                    result.links[#result.links + 1] = link(anchor, peer, ready and actual and "synergy" or "hint", ready and actual and def.name or "待发现相性", def.radius)
                end
                if enabled then break end
            end
        end
        result.districts[#result.districts + 1] = { id = def.id, name = def.name, active = enabled, layout_ready = built,
            discovered = base.district_seen[def.id] == true, hint = def.hint, bonuses = logistics.Copy(def.bonuses) }
        if enabled then
            result.active[#result.active + 1] = def.id
            for key, amount in pairs(def.bonuses) do result.bonuses[key] = amount end
            if not base.district_seen[def.id] then
                base.district_seen[def.id] = true
                found:PushEvent("pal_district_discovered", { id = def.id, name = def.name })
                for pal in pairs(base.workers or {}) do
                    if pal:IsValid() and not pal.components.health:IsDead() then require("palcraft/pal_growth").AddXp(pal, 30, "milestone") end
                end
                if found.components.talker then found.components.talker:Say(def.name .. "！") end
            end
        else result.hints[#result.hints + 1] = { id = def.id, label = base.district_seen[def.id] and def.name or "待发现相性", text = def.hint } end
    end
    for i, a in ipairs(all) do
        if a.components.pal_rest and not a.components.pal_rest.spa then
            for j = i + 1, #all do
                local b = all[j]
                if b.components.pal_furnace and close(a, b, 2.5) then result.links[#result.links + 1] = link(a, b, "conflict", "高温扰眠，移开2.5格", 2.5) end
                if b.components.pal_rest and close(a, b, 2) then
                    local ar, br = a.components.pal_rest.resident_species, b.components.pal_rest.resident_species
                    if ar == "pigman" and br == "spider_warrior" or br == "pigman" and ar == "spider_warrior" then
                        local warning = link(a, b, "conflict", "宿敌窝太近，可互换空窝", 2)
                        warning.action = "swap_empty_beds"
                        result.links[#result.links + 1] = warning
                    end
                end
            end
        end
    end
    base.district_cache = result
    return result
end

function M.PreviewPlacement(prefab, pos, base_inst)
    local result, base = {}, base_inst and (base_inst.components and base_inst.components.pal_base_terminal or base_inst)
    if not base or not pos or type(pos.x) ~= "number" or type(pos.z) ~= "number" then return result end
    local hot = prefab == "pc_pal_furnace" or prefab == "firepit"
    local sleep = prefab == "pc_pal_bed" or prefab == "pc_pal_bed_improved"
    local source = {
        sign = prefab == "pc_pal_workpost", kitchen = prefab == "cookpot" or prefab == "portablecookpot",
        fridge = prefab == "icebox", hive = prefab == "beebox", flower = prefab == "flower", farm = prefab == "farm_soil",
        spa = prefab == "pc_shadow_spa", bed = prefab == "pc_pal_bed_improved", terminal = prefab == "pc_dark_terminal",
        warehouse = prefab == "treasurechest" or prefab == "dragonflychest" or prefab == "pc_pal_supply_crate", forge = prefab == "pc_pal_furnace",
    }
    local function belongs(id, inst)
        local policy = inst.components.pal_storage_owner
        local box = policy and require("palcraft/access").CanUse(base, policy.owner) and logistics.IsWarehouse(inst)
        if id == "golden_forestry" then return source.sign and box or source.warehouse and inst.components.pal_workplace and inst.components.pal_workplace.configurable end
        if id == "aroma_kitchen" then return source.kitchen and (inst:HasTag("fridge") or box and policy.filter == "food") or (source.fridge or source.warehouse) and inst.components.stewer end
        if id == "bee_garden" then return source.hive and (inst:HasTag("flower") or inst:HasTag("soil") or inst:HasTag("farm_plant")) or (source.flower or source.farm) and inst:HasTag("beebox") end
        if id == "rehab_courtyard" then return source.spa and inst.components.pal_rest and not inst.components.pal_rest.spa and inst.components.pal_rest:Quality() >= 65 or source.bed and inst.components.pal_rest and inst.components.pal_rest.spa end
        if id == "logistics_hub" then return (source.terminal or source.warehouse) and box end
        if id == "hearth_forge" then return source.forge and box and (policy.filter == "ore" or policy.filter == "fuel" or policy.filter == "wood") or source.warehouse and inst.components.pal_furnace end
    end
    for _, inst in ipairs(objects(base)) do
        local x, _, z = inst.Transform:GetWorldPosition()
        local d = (pos.x - x) ^ 2 + (pos.z - z) ^ 2
        if d <= (5 * TILE) ^ 2 then
            local conflict = d <= (2.5 * TILE) ^ 2 and (hot and inst.components.pal_rest or sleep and inst.components.pal_furnace)
            if conflict then result[#result + 1] = { from = pos, to = inst.GUID, kind = "conflict", label = "高温扰眠", radius = 2.5, color = "red", dashed = true }
            else
                for _, def in ipairs(M.Districts) do
                    if d <= (def.radius * TILE) ^ 2 and belongs(def.id, inst) then
                        local known = base.district_seen and base.district_seen[def.id] == true
                        result[#result + 1] = { from = { x = pos.x, z = pos.z, prefab = prefab }, to = inst.GUID,
                            kind = known and "synergy" or "hint", label = known and def.name or "待发现相性", radius = def.radius,
                            color = known and "green" or "gold", dashed = not known, district = def.id }
                    end
                end
            end
        end
    end
    return result
end

function M.GetBonus(base_inst, bonus_key)
    local base = base_inst and (base_inst.components and base_inst.components.pal_base_terminal or base_inst)
    return base and (base.district_cache or M.EvaluateBase(base)).bonuses[bonus_key] or 0
end
return M
