local species = require("palcraft/species")
local dependencies = {}
for _, id in ipairs(species.Ordered) do dependencies[#dependencies + 1] = species.Get(id).prefab end

local function make(name, tier)
    local assets = { Asset("ANIM", "anim/" .. name .. ".zip") }
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        MakeInventoryPhysics(inst)
        inst.AnimState:SetBank(name)
        inst.AnimState:SetBuild(name)
        inst.AnimState:PlayAnimation("idle", true)
        inst:AddTag("projectile")
        inst:AddTag("pal_sphere")
        inst.pal_ball_tier, inst.pal_ball_multiplier = tier, tier == 2 and 2.5 or 1
        inst._pal_filled = net_bool(inst.GUID, name .. ".filled", "pal_sphere_dirty")
        inst._pal_bound = net_string(inst.GUID, name .. ".bound", "pal_sphere_dirty")
        inst._pal_inflight = net_bool(inst.GUID, name .. ".inflight", "pal_sphere_dirty")
        inst._pal_species = net_string(inst.GUID, name .. ".species", "pal_sphere_dirty")
        inst._pal_label = net_string(inst.GUID, name .. ".label", "pal_sphere_dirty")
        MakeInventoryFloatable(inst, "small", 0.1, 0.8)
        inst.displaynamefn = function(item)
            local kind = species.Get(item._pal_species:value())
            local title = STRINGS.NAMES[string.upper(name)]
            if not item._pal_filled:value() and item._pal_bound:value() == "" then return title .. " · 空" end
            return kind ~= nil and (item._pal_label:value() .. " · " .. kind.name) or title .. " · 封存"
        end
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then return inst end
        inst:AddComponent("inspectable")
        inst.components.inspectable.descriptionfn = function(item)
            local capture = item.components.pal_capture
            if capture.binding then
                return item._pal_label:value() .. "。靠近后右键球召回。找不到伙伴时，到监工台查看位置或复活记录。"
            end
            local data = capture.record
            if type(data) ~= "table" then return "拿起后右键野生生物捕捉，或右键自己的伙伴收纳。" end
            local clean = require("palcraft/record").Validate(data)
            if clean == nil then return "数据版本不兼容，已保留记录。" end
            local names, pool = {}, require("palcraft/traits").Pool
            local balance = require("palcraft/balance")
            local upkeep = balance.Species(clean.species)
            for _, id in ipairs(clean.traits) do names[#names + 1] = pool[id].name end
            return species.Get(clean.species).name .. "；生命 " .. math.floor(clean.health * 100)
                .. "% · 饱食 " .. math.floor(clean.hunger) .. " · 理智 " .. math.floor(clean.sanity)
                .. "\n词条：" .. (#names > 0 and table.concat(names, " / ") or "无")
                .. "\n后勤占用 " .. upkeep.points .. " · 正常收放免费"
                .. (upkeep.license ~= nil and clean.upkeep.licensed ~= clean.owner
                    and "\n首次安置：" .. balance.CostText(upkeep.license) or "")
                .. "\n维护：" .. balance.CostText(upkeep.maintenance)
        end
        inst:AddComponent("inventoryitem")
        inst.components.inventoryitem.atlasname = "images/pc_forge.xml"
        inst.UpdatePalShell = function(item, data)
            local clean = require("palcraft/record").Validate(data)
            local label = ""
            if clean ~= nil then
                local prefix = clean.breakdown ~= nil and "崩溃 · " or (clean.health < 0.5 and "受伤 · " or "")
                label = prefix .. (clean.career and clean.career.nickname or "伙伴")
                    .. " Lv." .. require("palcraft/bond_data").Level(clean.bond.xp)
                    .. "  " .. math.ceil(clean.health * 100) .. "%"
            end
            item._pal_label:set(label)
            item.AnimState:PlayAnimation(data ~= nil and "filled" or "idle", true)
            require("palcraft/sphere_icons").Apply(item, tier, item._pal_species:value(), data ~= nil)
        end
        inst._pal_bound:set("")
        inst:UpdatePalShell(nil)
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
