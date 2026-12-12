local data = require("palcraft/bond_data")
local UI = require("palcraft/forgeui")
local function gear(id)
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        MakeInventoryPhysics(inst)
        inst.AnimState:SetBank(id)
        inst.AnimState:SetBuild(id)
        inst.AnimState:PlayAnimation("idle", true)
        inst:AddTag("pal_gear")
        MakeInventoryFloatable(inst, "small", 0.1, 0.8)
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then return inst end
        inst:AddComponent("inspectable")
        inst:AddComponent("inventoryitem")
        inst.components.inventoryitem.atlasname = UI.atlas
        inst.components.inventoryitem:ChangeImageName(id)
        return inst
    end
    return Prefab(id, fn, { Asset("ANIM", "anim/" .. id .. ".zip") })
end
local list = {}
for _, id in ipairs(data.Ordered) do list[#list + 1] = gear(id) end
return unpack(list)
