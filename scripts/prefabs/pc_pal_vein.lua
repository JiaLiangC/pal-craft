local assets = { Asset("ANIM", "anim/treasure_chest.zip") }
local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    MakeObstaclePhysics(inst, 0.6)
    inst.AnimState:SetBank("chest")
    inst.AnimState:SetBuild("treasure_chest")
    inst.AnimState:PlayAnimation("closed")
    inst.AnimState:SetMultColour(0.45, 0.55, 0.6, 1)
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
    end)
    inst:ListenForEvent("timerdone", function(item, data)
        if data.name == "pal_vein_regrow" then item.components.workable:SetWorkLeft(6) end
    end)
    return inst
end
return Prefab("pc_pal_vein", fn, assets, { "rocks", "flint" }),
    MakePlacer("pc_pal_vein_placer", "chest", "treasure_chest", "closed")
