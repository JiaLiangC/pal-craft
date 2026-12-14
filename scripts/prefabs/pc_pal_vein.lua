local assets = { Asset("ANIM", "anim/pc_pal_vein.zip") }
local scale = 1.5
local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    MakeObstaclePhysics(inst, 0.6)
    inst.Transform:SetScale(scale, scale, scale)
    inst.AnimState:SetBank("pc_pal_vein")
    inst.AnimState:SetBuild("pc_pal_vein")
    inst.AnimState:PlayAnimation("idle", true)
    inst:AddTag("structure")
    inst:AddTag("pal_station")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then return inst end
    inst:AddComponent("inspectable")
    inst:AddComponent("timer")
    inst:AddComponent("lootdropper")
    inst:AddComponent("workable")
    inst.components.workable:SetWorkAction(ACTIONS.MINE)
    inst.components.workable.savestate = true
    inst.components.workable:SetWorkLeft(6)
    inst.components.workable:SetOnFinishCallback(function(item)
        item.components.lootdropper:SpawnLootPrefab("rocks")
        item.components.lootdropper:SpawnLootPrefab("rocks")
        item.components.lootdropper:SpawnLootPrefab("flint")
        item.components.timer:StartTimer("pal_vein_regrow", 3 * TUNING.TOTAL_DAY_TIME)
        item.AnimState:PlayAnimation("spent")
    end)
    inst:ListenForEvent("timerdone", function(item, data)
        if data.name == "pal_vein_regrow" then
            item.components.workable:SetWorkLeft(6)
            item.AnimState:PlayAnimation("idle", true)
        end
    end)
    inst.OnLoad = function(item)
        if item.components.timer:TimerExists("pal_vein_regrow") then item.AnimState:PlayAnimation("spent") end
    end
    return inst
end
return Prefab("pc_pal_vein", fn, assets, { "rocks", "flint" }),
    MakePlacer("pc_pal_vein_placer", "pc_pal_vein", "pc_pal_vein", "idle", nil, nil, nil, scale)
