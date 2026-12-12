local definitions = {
    { name = "pc_pal_ration", icon = "pc_ration", edible = true },
    { name = "pc_pal_toolkit", icon = "pc_toolkit" },
    { name = "pc_pal_spiritfeed", icon = "pc_spiritfeed" },
}
local prefabs = {}
for _, entry in ipairs(definitions) do
    local definition = entry
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        MakeInventoryPhysics(inst)
        inst.AnimState:SetBank(definition.name)
        inst.AnimState:SetBuild(definition.name)
        inst.AnimState:PlayAnimation("idle", true)
        inst:AddTag("pal_supply_item")
        if definition.edible then inst:AddTag("pal_feed") inst:AddTag("edible_GOODIES") end
        MakeInventoryFloatable(inst, "small", 0.1, 0.8)
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then return inst end
        inst:AddComponent("inspectable")
        inst:AddComponent("inventoryitem")
        inst.components.inventoryitem.atlasname = require("palcraft/forgeui").atlas
        inst.components.inventoryitem:ChangeImageName(definition.icon)
        inst:AddComponent("stackable")
        inst.components.stackable.maxsize = 40
        if definition.edible then
            inst:AddComponent("edible")
            inst.components.edible.foodtype = FOODTYPE.GOODIES
            inst.components.edible.hungervalue = 12.5
            inst.components.edible.healthvalue = 0
            inst.components.edible.sanityvalue = 0
            inst:AddComponent("perishable")
            inst.components.perishable:SetPerishTime(10 * TUNING.TOTAL_DAY_TIME)
            inst.components.perishable:StartPerishing()
            inst.components.perishable.onperishreplacement = "spoiled_food"
        end
        return inst
    end
    prefabs[#prefabs + 1] = Prefab(definition.name, fn, { Asset("ANIM", "anim/" .. definition.name .. ".zip") }, { "spoiled_food" })
end
return unpack(prefabs)
