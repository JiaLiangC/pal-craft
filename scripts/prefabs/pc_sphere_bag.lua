local UI = require("palcraft/forgeui")
local assets = { Asset("ANIM", "anim/pc_sphere_bag.zip") }

local function close(inst)
    inst.components.container:Close()
end

local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddSoundEmitter()
    inst.entity:AddNetwork()
    MakeInventoryPhysics(inst)
    inst.AnimState:SetBank("pc_sphere_bag")
    inst.AnimState:SetBuild("pc_sphere_bag")
    inst.AnimState:PlayAnimation("idle", true)
    inst:AddTag("_container")
    inst:AddTag("portablestorage")
    MakeInventoryFloatable(inst, "small", 0.1, 0.8)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then return inst end

    inst:AddComponent("inspectable")
    inst:AddComponent("container")
    inst.components.container:WidgetSetup("pc_sphere_bag")
    -- DST keeps portablestorage in the player's pockets, and drops it out of a chest before opening.
    inst.components.container.droponopen = true
    inst:AddComponent("inventoryitem")
    inst.components.inventoryitem.atlasname = UI.atlases.inventory
    inst.components.inventoryitem:ChangeImageName("pc_sphere_bag")
    inst:ListenForEvent("onputininventory", close)
    inst:ListenForEvent("ondropped", close)
    return inst
end

return Prefab("pc_sphere_bag", fn, assets)
