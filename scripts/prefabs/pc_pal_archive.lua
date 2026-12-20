local scale = 1.45
local camp = require("palcraft/camp_state")
local function build()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddSoundEmitter()
    inst.entity:AddNetwork()
    MakeObstaclePhysics(inst, .65)
    inst.Transform:SetScale(scale, scale, scale)
    inst.AnimState:SetBank("pc_archive")
    inst.AnimState:SetBuild("pc_archive")
    inst.AnimState:PlayAnimation("closed", true)
    inst:AddTag("structure")
    inst:AddTag("pc_pal_archive")
    camp.Init(inst, "archive", scale)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then return inst end

    inst:AddComponent("pal_archive")
    inst:AddComponent("inspectable")
    inst.components.inspectable.descriptionfn = function(item, viewer)
        local box = item.components.pal_archive
        if not box:CanUse(viewer) then return "一座上锁的私人伙伴收藏箱。" end
        return string.format("伙伴收藏箱 · %d / %d\n取空后可拆除。", #box.entries, box.capacity)
    end
    inst:AddComponent("workable")
    inst.components.workable:SetWorkAction(ACTIONS.HAMMER)
    inst.components.workable:SetWorkLeft(3)
    inst.components.workable:SetOnWorkCallback(camp.Hit)
    inst.components.workable:SetOnFinishCallback(function(item, doer)
        local box = item.components.pal_archive
        if not box:IsEmpty() or not box:CanUse(doer) then
            item.components.workable:SetWorkLeft(3)
            if doer and doer.components.talker then doer.components.talker:Say("只能拆除自己已取空的收藏箱。") end
            return
        end
        SpawnPrefab("boards").Transform:SetPosition(item.Transform:GetWorldPosition())
        camp.Collapse(item)
        item:Remove()
    end)
    camp.Attach(inst)
    return inst
end

return Prefab("pc_pal_archive", build, { Asset("ANIM", "anim/pc_archive.zip") },
    { "boards", "pc_pal_sphere", "pc_bait_sphere", "pc_night_sphere", "pc_heavy_sphere", "pc_void_sphere", "pc_lunar_sphere", "pc_camp_fx" }),
    MakePlacer("pc_pal_archive_placer", "pc_archive", "pc_archive", "closed", nil, nil, nil, scale)
