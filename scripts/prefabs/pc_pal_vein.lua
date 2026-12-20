local logistics = require("palcraft/logistics")
local camp = require("palcraft/camp_state")
local REGEN_SECONDS, REGEN_COST, REPAIR_AMOUNT = 3 * 480, 10, 30
local function altarAt(x, y, z)
    for _, altar in ipairs(TheSim:FindEntities(x, y, z, 16, nil, { "INLIMBO" })) do
        if altar.prefab == "ancient_altar" then return true end
    end
    return false
end
local function fullCoreRecipe()
    local recipe = AllRecipes and AllRecipes.pc_pal_vein
    local found = {}
    for _, ingredient in ipairs(recipe and recipe.ingredients or {}) do
        if ingredient.amount >= 1 then found[ingredient.type] = true end
    end
    return found.pc_season_core_spring and found.pc_season_core_summer and found.pc_season_core_autumn and found.pc_season_core_winter
end
local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform() inst.entity:AddAnimState() inst.entity:AddSoundEmitter() inst.entity:AddNetwork()
    MakeObstaclePhysics(inst, 0.6) inst.Transform:SetScale(1.5, 1.5, 1.5)
    inst.AnimState:SetBank("pc_pal_vein") inst.AnimState:SetBuild("pc_pal_vein") inst.AnimState:PlayAnimation("idle", true)
    inst:AddTag("structure") inst:AddTag("pal_regenerative_vein")
    inst._pal_durability = net_byte(inst.GUID, "pc_pal_vein.durability", "pal_vein_dirty")
    camp.Init(inst, "vein", 1.5)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then return inst end
    inst.durability, inst.core_built = 100, false
    inst:AddComponent("inspectable") inst:AddComponent("timer") inst:AddComponent("lootdropper") inst:AddComponent("workable")
    inst.components.workable:SetWorkAction(ACTIONS.MINE) inst.components.workable:SetWorkLeft(0)
    inst.components.workable.savestate = true
    local function sync(item)
        item._pal_durability:set(item.durability)
        camp.Refresh(item)
    end
    inst.components.inspectable.descriptionfn = function(item)
        return "远古再生矿脉 · 耐久" .. item.durability .. "/100，每3天再生消耗10；地脉精华恢复30，绝不自动消耗四季核心或紫宝石"
    end
    inst.Maintain = function(item, essence, player)
        if item.durability >= 100 or not essence or not essence:IsValid() or essence.prefab ~= "pc_ley_essence" then return false end
        if player and (not essence.components.inventoryitem or essence.components.inventoryitem:GetGrandOwner() ~= player
            or player:GetDistanceSqToInst(item) > 6 ^ 2) then return false end
        local single = require("palcraft/items").TakeOne(essence)
        if not single then return false end
        single:Remove() item.durability = math.min(100, item.durability + REPAIR_AMOUNT)
        if item.pending_regrow and not item.components.timer:TimerExists("pal_vein_regrow") then item.components.timer:StartTimer("pal_vein_regrow", 0) end
        sync(item) camp.Pulse(item, "restore") return true
    end
    inst.AutoMaintain = function(item)
        if item.durability > 70 or not item.core_built then return false end
        local baseinst = require("palcraft/access").BaseFor(item, item.owner)
        local base = baseinst and baseinst.components.pal_base_terminal
        if not base then return false end
        local escrow = logistics.Extract(logistics.Sources(base), { pc_ley_essence = 1 })
        if not escrow then return false end
        logistics.ConsumeEscrow(escrow, base)
        item.durability = math.min(100, item.durability + REPAIR_AMOUNT)
        if item.pending_regrow and not item.components.timer:TimerExists("pal_vein_regrow") then item.components.timer:StartTimer("pal_vein_regrow", 0) end
        sync(item) camp.Pulse(item, "restore") return true
    end
    inst.components.workable:SetOnWorkCallback(camp.Hit)
    inst.components.workable:SetOnFinishCallback(function(item)
        if not item.core_built then return end
        for _, prefab in ipairs({ "rocks", "rocks", "flint" }) do item.components.lootdropper:SpawnLootPrefab(prefab) end
        item.components.workable:SetWorkLeft(0) item.pending_regrow = true
        if not item.components.timer:TimerExists("pal_vein_regrow") then item.components.timer:StartTimer("pal_vein_regrow", REGEN_SECONDS) end
        sync(item) camp.Pulse(item, "collapse")
    end)
    inst:ListenForEvent("timerdone", function(item, event)
        if not event or event.name ~= "pal_vein_regrow" or not item.core_built then return end
        if item.durability < REGEN_COST then item:AutoMaintain() end
        if item.durability >= REGEN_COST then
            item.durability, item.pending_regrow = item.durability - REGEN_COST, false
            item.components.workable:SetWorkLeft(6)
            camp.Pulse(item, "restore")
        end
        sync(item)
    end)
    inst:ListenForEvent("onbuilt", function(item, event)
        local x, y, z = item.Transform:GetWorldPosition()
        if not altarAt(x, y, z) or not fullCoreRecipe() then
            local builder = event and event.builder
            if builder and builder.components.talker then builder.components.talker:Say("请在完整远古站旁集齐四季核心再建矿脉") end
            return
        end
        item.owner, item.core_built = event and event.builder and event.builder.userid, true
        item.components.workable:SetWorkLeft(6) sync(item)
    end)
    inst.OnSave = function(item, data)
        data.version, data.durability, data.core_built = 4, item.durability, item.core_built
        data.pending_regrow, data.owner = item.pending_regrow, item.owner
    end
    inst.OnLoad = function(item, saved)
        if saved and saved.version == 4 then
            item.durability = math.max(0, math.min(100, tonumber(saved.durability) or 100))
            item.core_built, item.pending_regrow, item.owner = saved.core_built == true, saved.pending_regrow == true, saved.owner
        end
        item:DoTaskInTime(0, sync)
    end
    inst:DoPeriodicTask(240, function(item) if not (item.IsAsleep and item:IsAsleep()) then item:AutoMaintain() end end)
    camp.Attach(inst)
    sync(inst)
    return inst
end
local function testPlacement(inst)
    if inst.components.placer then inst.components.placer.testfn = function(placer, point)
        local position = point or placer:GetPosition()
        return altarAt(position.x, position.y or 0, position.z)
    end end
end
return Prefab("pc_pal_vein", fn, { Asset("ANIM", "anim/pc_pal_vein.zip") }, { "rocks", "flint", "pc_ley_essence", "pc_camp_fx" }),
    MakePlacer("pc_pal_vein_placer", "pc_pal_vein", "pc_pal_vein", "idle", nil, nil, nil, 1.5, nil, nil, testPlacement)
