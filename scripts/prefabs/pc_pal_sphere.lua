local species = require("palcraft/species")
local skills = require("palcraft/pal_skills")
local capture = require("components/pal_capture")
local spheres = require("palcraft/tuning").SPHERES
local dependencies = {}
for _, id in ipairs(species.Ordered) do dependencies[#dependencies + 1] = species.Get(id).prefab end
local function makeSphere(id)
    local spec = spheres[id]
    local kind = require("palcraft/strings").SphereArt[id]
    local build = "pc_sphere_" .. kind
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        MakeInventoryPhysics(inst)
        inst.AnimState:SetBank(build)
        inst.AnimState:SetBuild(build)
        inst.AnimState:PlayAnimation("idle", true)
        inst:AddTag("projectile")
        inst:AddTag("pal_sphere")
        inst.pal_sphere_spec, inst.pal_ball_type = spec, id
        inst._pal_filled = net_bool(inst.GUID, id .. ".filled", "pal_sphere_dirty")
        inst._pal_bound = net_string(inst.GUID, id .. ".bound", "pal_sphere_dirty")
        inst._pal_inflight = net_bool(inst.GUID, id .. ".inflight", "pal_sphere_dirty")
        inst._pal_species = net_string(inst.GUID, id .. ".species", "pal_sphere_dirty")
        inst._pal_label = net_string(inst.GUID, id .. ".label", "pal_sphere_dirty")
        MakeInventoryFloatable(inst, "small", 0.1, 0.8)
        inst.displaynamefn = function(item)
            local label = item._pal_label:value()
            return spec.name .. (label ~= "" and " · " .. label or " · 空")
        end
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then return inst end
        inst:AddComponent("inspectable")
        inst.components.inspectable.descriptionfn = function(item)
            local c = item.components.pal_capture
            if c.binding then return item._pal_label:value() .. "；靠近伙伴后召回。" end
            local d = c.record
            if not d then return "一球一宠。野外投球耗 5 理智；流浪宠可用热饭和平收留。" end
            local abilities, pool = {}, require("palcraft/pal_traits").Abilities
            for _, ability in ipairs(d.abilities) do abilities[#abilities + 1] = pool[ability].name end
            return string.format("%s Lv.%d · 生命 %d%% · 饱食 %d · 心情 %d\n%s · 特性：%s",
                d.nickname, d.level, math.ceil(d.health * 100), math.floor(d.hunger), math.floor(d.mood),
                require("palcraft/pal_traits").Natures[d.nature].name, table.concat(abilities, " / "))
        end
        inst:AddComponent("inventoryitem")
        require("palcraft/sphere_icons").Apply(inst, kind, nil, false)
        inst.UpdatePalShell = function(item, d)
            item._pal_label:set(d and (d.nickname .. " Lv." .. d.level .. (d.shiny and " *" or "")) or "")
            item.AnimState:PlayAnimation(d and "filled" or "idle", true)
            require("palcraft/sphere_icons").Apply(item, kind, nil, d ~= nil)
        end
        inst:AddComponent("pal_capture")
        inst:AddComponent("complexprojectile")
        inst.components.complexprojectile:SetHorizontalSpeed(12)
        inst.components.complexprojectile:SetGravity(-25)
        inst.components.complexprojectile.usehigharc = false
        inst.components.complexprojectile:SetLaunchOffset(Vector3(0, 1, 0))
        inst.components.complexprojectile:SetOnHit(function(item) item.components.pal_capture:Land(false) end)
        inst:UpdatePalShell(nil)
        return inst
    end
    return Prefab(id, fn, { Asset("ANIM", "anim/" .. build .. ".zip") }, dependencies)
end
local function makeBook(id, spec)
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        MakeInventoryPhysics(inst)
        inst.AnimState:SetBank("pc_skillbook")
        inst.AnimState:SetBuild("pc_skillbook")
        inst.AnimState:PlayAnimation("idle")
        inst:AddTag("pal_skillbook")
        inst.pal_book_spec = spec
        MakeInventoryFloatable(inst, "small", 0.1, 0.8)
        inst.displaynamefn = function() return skills.Skills[spec.skill].name .. "技能书" end
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then return inst end
        inst:AddComponent("inspectable")
        inst.components.inspectable.descriptionfn = function() return skills.Skills[spec.skill].description end
        inst:AddComponent("inventoryitem")
        inst.components.inventoryitem.atlasname = "images/inventoryimages/pc_items.xml"
        inst.components.inventoryitem:ChangeImageName("pc_skillbook_" .. require("palcraft/strings").SkillArt[spec.skill])
        inst.UseOnPal = function(item, doer, target) return capture.UseItemOn(doer, target, item) end
        return inst
    end
    return Prefab(id, fn, { Asset("ANIM", "anim/pc_skillbook.zip") })
end
local prefabs = {}
for _, id in ipairs({ "pc_pal_sphere", "pc_bait_sphere", "pc_night_sphere", "pc_heavy_sphere", "pc_void_sphere", "pc_lunar_sphere" }) do prefabs[#prefabs + 1] = makeSphere(id) end
for _, skill_id in ipairs(skills.Ordered) do
    local id = "pc_skillbook_" .. skill_id
    if skills.Books[id] then prefabs[#prefabs + 1] = makeBook(id, skills.Books[id]) end
end
-- Native catalysts use PalCapture.PreviewEvolution/UseItemOn from the action installer.
return unpack(prefabs)
