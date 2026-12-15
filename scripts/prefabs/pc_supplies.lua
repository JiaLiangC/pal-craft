local definitions = {
    { name = "pc_pal_ration", bank = "pc_pal_ration", icon = "pc_ration", custom = true, edible = true },
    { name = "pc_tribute_crate", bank = "pc_prop_pigking_crate", icon = "pc_prop_pigking_crate", sealed = true },
    { name = "pc_ley_essence", bank = "goldnugget", build = "gold_nugget", icon = "goldnugget", tint = { 0.4, 1, 0.7, 1 } },
    { name = "pc_season_core_spring", bank = "rocks", anim = "f1", icon = "rocks", tint = { 0.45, 1, 0.45, 1 } },
    { name = "pc_season_core_summer", bank = "rocks", anim = "f1", icon = "rocks", tint = { 1, 0.5, 0.2, 1 } },
    { name = "pc_season_core_autumn", bank = "rocks", anim = "f1", icon = "rocks", tint = { 1, 0.8, 0.3, 1 } },
    { name = "pc_season_core_winter", bank = "rocks", anim = "f1", icon = "rocks", tint = { 0.4, 0.8, 1, 1 } },
    { name = "pc_skill_book", bank = "papyrus", icon = "papyrus", book = true },
}
local prefabs = {}
local names = { pc_tribute_crate = "猪王贡箱", pc_ley_essence = "地脉精华", pc_season_core_spring = "春之核心", pc_season_core_summer = "夏之核心",
    pc_season_core_autumn = "秋之核心", pc_season_core_winter = "冬之核心", pc_skill_book = "伙伴技能书" }
for _, entry in ipairs(definitions) do
    local definition = entry
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform() inst.entity:AddAnimState() inst.entity:AddNetwork()
        MakeInventoryPhysics(inst)
        inst.AnimState:SetBank(definition.bank) inst.AnimState:SetBuild(definition.build or definition.bank) inst.AnimState:PlayAnimation(definition.anim or "idle", true)
        if definition.tint then inst.AnimState:SetMultColour(unpack(definition.tint)) end
        inst:AddTag("pal_supply_item")
        if definition.edible then inst:AddTag("pal_feed") inst:AddTag("edible_GOODIES") end
        if definition.sealed then inst:AddTag("pal_tribute_crate") end
        if definition.book then inst:AddTag("pal_skill_book") end
        if definition.name:find("pc_season_core_", 1, true) then inst:AddTag("pal_season_core") end
        if definition.book or definition.sealed then inst._pal_label = net_string(inst.GUID, definition.name .. ".label", "pal_supply_dirty") end
        if names[definition.name] then inst.displaynamefn = function(item)
            local label = item._pal_label and item._pal_label:value()
            return definition.book and label and label ~= "" and "技能书 · " .. label or definition.sealed and label and label ~= "" and label or names[definition.name]
        end end
        MakeInventoryFloatable(inst, "small", 0.1, 0.8)
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then return inst end
        inst:AddComponent("inspectable") inst:AddComponent("inventoryitem")
        if definition.custom then inst.components.inventoryitem.atlasname = require("palcraft/forgeui").atlas end
        if definition.sealed then inst.components.inventoryitem.atlasname = "images/inventoryimages/pc_items.xml" end
        inst.components.inventoryitem:ChangeImageName(definition.icon)
        if not definition.sealed and not definition.book then inst:AddComponent("stackable") inst.components.stackable.maxsize = 40 end
        if definition.edible then
            inst:AddComponent("edible") inst.components.edible.foodtype = FOODTYPE.GOODIES
            inst.components.edible.hungervalue, inst.components.edible.healthvalue, inst.components.edible.sanityvalue = 12.5, 0, 0
            inst:AddComponent("perishable") inst.components.perishable:SetPerishTime(10 * TUNING.TOTAL_DAY_TIME)
            inst.components.perishable:StartPerishing() inst.components.perishable.onperishreplacement = "spoiled_food"
        end
        if definition.sealed then
            inst.SetTribute = function(item, data)
                if type(data) ~= "table" or type(data.id) ~= "string" or type(data.owner) ~= "string"
                    or not require("palcraft/pal_world_loop").TributeCategories[data.category] then return false end
                item._pal_tribute = { id = data.id, owner = data.owner, base = data.base, category = data.category, submitted = data.submitted == true }
                item._pal_label:set(require("palcraft/pal_world_loop").TributeCategories[data.category].name)
                return true
            end
            inst.components.inspectable.descriptionfn = function(item)
                local data = item._pal_tribute
                return data and "封装基础余货，每周最多3箱、同类1箱；只换特殊球或第一阶基础书" or "尚未封装，不能兑换"
            end
        elseif definition.book then
            inst.SetSkillBook = function(item, skill_id, tier, source)
                if type(skill_id) ~= "string" or #skill_id > 80 or type(tier) ~= "number" or tier < 1 or tier > 4
                    or tier ~= math.floor(tier) or type(source) ~= "string" then return false end
                local catalog = require("palcraft/pal_skills")
                local definition = catalog.Skills[skill_id]
                local book = catalog.Books["pc_skillbook_" .. skill_id]
                if not definition or not book or tier ~= book.tier then return false end
                if source == "tribute" then
                    local allowed = false
                    for _, id in ipairs(require("palcraft/pal_world_loop").TributeBooks) do if id == skill_id then allowed = true end end
                    if tier ~= 1 or not allowed then return false end
                end
                item._pal_skill_book = { skill_id = skill_id, tier = tier, source = source }
                item._pal_label:set(require("palcraft/field_skills").SkillNames[skill_id] or "伙伴技能")
                return true
            end
            inst.components.inspectable.descriptionfn = function(item)
                local book = item._pal_skill_book
                return book and "技能书：" .. (require("palcraft/field_skills").SkillNames[book.skill_id] or "伙伴技能") .. " · 第" .. book.tier .. "阶，手持点伙伴学习" or "空白技能书"
            end
        end
        inst.OnSave = function(item, data)
            data.version, data.tribute = 4, require("palcraft/logistics").Copy(item._pal_tribute)
            data.book, data.aroma = require("palcraft/logistics").Copy(item._pal_skill_book), item._pal_camp_aroma == true
        end
        inst.OnLoad = function(item, saved)
            if not saved or saved.version ~= 4 then return end
            if definition.sealed and saved.tribute then item:SetTribute(saved.tribute) end
            if definition.book and saved.book then item:SetSkillBook(saved.book.skill_id, saved.book.tier, saved.book.source) end
            if saved.aroma then item._pal_camp_aroma = true item:AddTag("pal_camp_aroma") end
        end
        return inst
    end
    prefabs[#prefabs + 1] = Prefab(definition.name, fn, { Asset("ANIM", "anim/" .. (definition.build or definition.bank) .. ".zip") }, { "spoiled_food" })
end
return unpack(prefabs)
