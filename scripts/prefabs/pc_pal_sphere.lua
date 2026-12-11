local species = require("palcraft/species")
local assets = { Asset("ANIM", "anim/nightmarefuel.zip") }
local dependencies = {}
for _, id in ipairs(species.Ordered) do dependencies[#dependencies + 1] = species.Get(id).prefab end

local function make(name, tier)
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        MakeInventoryPhysics(inst)
        inst.AnimState:SetBank("nightmarefuel")
        inst.AnimState:SetBuild("nightmarefuel")
        inst.AnimState:PlayAnimation("idle_loop", true)
        if tier == 2 then inst.AnimState:SetMultColour(1, 0.8, 0.3, 1) end
        inst:AddTag("projectile")
        inst:AddTag("pal_sphere")
        inst.pal_ball_tier, inst.pal_ball_multiplier = tier, tier == 2 and 2.5 or 1
        inst._pal_filled = net_bool(inst.GUID, name .. ".filled", "pal_sphere_dirty")
        inst._pal_inflight = net_bool(inst.GUID, name .. ".inflight", "pal_sphere_dirty")
        inst._pal_species = net_string(inst.GUID, name .. ".species", "pal_sphere_dirty")
        MakeInventoryFloatable(inst, "small", 0.1, 0.8)
        inst.displaynamefn = function(item)
            local kind = species.Get(item._pal_species:value())
            return STRINGS.NAMES[string.upper(name)] .. (kind ~= nil and "（" .. kind.name .. "）" or "")
        end
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then return inst end
        inst:AddComponent("inspectable")
        inst.components.inspectable.descriptionfn = function(item)
            local data = item.components.pal_capture.record
            if type(data) ~= "table" then return "拿起后右键野生生物捕捉，或右键自己的伙伴收纳。" end
            local clean = require("palcraft/record").Validate(data)
            if clean == nil then return "数据版本不兼容，已保留记录。" end
            local names, pool = {}, require("palcraft/traits").Pool
            local balance = require("palcraft/balance")
            local upkeep = balance.Species(clean.species)
            for _, id in ipairs(clean.traits) do names[#names + 1] = pool[id].name end
            return species.Get(clean.species).name .. "；生命 " .. math.floor(clean.health * 100)
                .. "% ；饱食 " .. math.floor(clean.hunger) .. "；理智 " .. math.floor(clean.sanity)
                .. "。\n词条：" .. table.concat(names, " / ") .. "。\n后勤占用 " .. upkeep.points
                .. "；每次释放饲料×" .. upkeep.points .. "；首次安置：" .. balance.CostText(upkeep.license)
                .. "。\n维护：" .. balance.CostText(upkeep.maintenance) .. "。右键释放。"
        end
        inst:AddComponent("inventoryitem")
        inst.components.inventoryitem.atlasname = "images/inventoryimages.xml"
        inst.components.inventoryitem:ChangeImageName(tier == 2 and "thulecite" or "nightmarefuel")
        inst:AddComponent("pal_capture")
        inst:AddComponent("complexprojectile")
        inst.components.complexprojectile:SetHorizontalSpeed(12)
        inst.components.complexprojectile:SetGravity(-25)
        inst.components.complexprojectile.usehigharc = false
        inst.components.complexprojectile:SetLaunchOffset(Vector3(0, 1, 0))
        inst.components.complexprojectile:SetOnHit(function(item) item.components.pal_capture:Land(false) end)
        return inst
    end
    return Prefab(name, fn, assets, dependencies)
end
return make("pc_pal_sphere", 1), make("pc_ancient_sphere", 2)
