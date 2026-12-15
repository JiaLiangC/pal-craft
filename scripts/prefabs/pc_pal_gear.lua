local gear = require("palcraft/pal_gear")
local function makeGear(id)
    local spec = gear.Gear[id]
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        MakeInventoryPhysics(inst)
        inst.AnimState:SetBank("pc_work_gear")
        inst.AnimState:SetBuild("pc_work_gear")
        inst.AnimState:PlayAnimation("idle", true)
        inst:AddTag("pal_gear")
        inst.pal_gear_id, inst.pal_gear_mount, inst.pal_gear_spec = id, spec.mount, spec
        MakeInventoryFloatable(inst, "small", 0.1, 0.8)
        inst.displaynamefn = function() return spec.name end
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then return inst end
        inst:AddComponent("inspectable")
        inst.components.inspectable.descriptionfn = function() return spec.effect end
        inst:AddComponent("inventoryitem")
        inst.components.inventoryitem.atlasname = "images/pc_forge.xml"
        inst.components.inventoryitem:ChangeImageName(id)
        inst.UseOnPal = function(item, doer, target)
            return require("components/pal_capture").UseItemOn(doer, target, item)
        end
        return inst
    end
    return Prefab(id, fn, { Asset("ANIM", "anim/pc_work_gear.zip") })
end
local prefabs = {}
for _, id in ipairs(gear.Ordered) do prefabs[#prefabs + 1] = makeGear(id) end
return unpack(prefabs)
