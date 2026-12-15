local logistics = require("palcraft/logistics")
local registry = require("palcraft/registry")
local recipes = {
    { id = "stone", cost = { rocks = 3, charcoal = 1 }, output = "cutstone", seconds = 12 },
    { id = "moon", cost = { moonglass = 3, charcoal = 1 }, output = "moonrocknugget", seconds = 24 },
    { id = "ancient", cost = { thulecite_pieces = 6, charcoal = 1 }, output = "thulecite", seconds = 36 },
    { id = "ley", cost = { nightmarefuel = 2, livinglog = 1, charcoal = 4 }, output = "pc_ley_essence", seconds = 36 },
}
local function installFurnace(inst)
    local furnace = inst.components.pal_furnace
    local function sources()
        local owner = require("palcraft/access").Owner(inst)
        local baseinst = require("palcraft/access").BaseFor(inst, owner)
        local base = baseinst and baseinst.components.pal_base_terminal
        local result = base and logistics.Sources(base) or {}
        table.insert(result, 1, { inst = inst, component = inst.components.container })
        return result, base
    end
    furnace.Recipe = function(component)
        local stock = sources()
        for _, recipe in ipairs(recipes) do
            if not component.selected_recipe or component.selected_recipe == recipe.id then
                local enough = true
                for prefab, wanted in pairs(recipe.cost) do
                    local count = 0
                    for _, source in ipairs(stock) do
                        count = count + (source.base and logistics.Available(source.base, source.inst, prefab)
                            or require("palcraft/items").Count(source.component, prefab))
                    end
                    if count < wanted then enough = false end
                end
                if enough then return recipe end
            end
        end
    end
    furnace.Work = function(component, dt, worker)
        local recipe = component:Recipe()
        if not recipe then return false end
        if component.recipe ~= recipe.id then component.progress, component.recipe = 0, recipe.id end
        component.progress = component.progress + dt
        inst._pal_progress:set(math.min(99, math.floor(component.progress / recipe.seconds * 100)))
        if component.progress < recipe.seconds then return true end
        local output = SpawnPrefab(recipe.output)
        if not output then return false end
        local container = inst.components.container
        if container:CanAcceptCount(output) < 1 then output:Remove() return false end
        local stock, base = sources()
        local escrow = logistics.Extract(stock, recipe.cost)
        if not escrow then output:Remove() return false end
        if not container:GiveItem(output) then if output:IsValid() then output:Remove() end logistics.Rollback(escrow) return false end
        logistics.ConsumeEscrow(escrow, base)
        logistics.Record(base, "produced", recipe.output, 1)
        if base then
            base:MarkActivity("smelted", inst, worker)
            if worker then require("palcraft/field_skills").Cooperate(worker, "smelted", inst) end
            local chance = require("palcraft/pal_district").GetBonus(base, "fuel_refund_chance")
            if worker and require("palcraft/field_skills").Has(worker, "frugal_cooking") then chance = math.max(chance, 0.20) end
            if math.random() < chance then
                local fuel = SpawnPrefab("charcoal")
                if fuel and not container:GiveItem(fuel) then require("palcraft/items").Drop(fuel, inst) end
            end
        end
        component.progress = 0 inst._pal_progress:set(0)
        inst:PushEvent("pal_smelted", { worker = worker, recipe = recipe.id })
        return true
    end
    furnace.OnSave = function(component) return { version = 4, recipe = component.recipe, progress = component.progress, selected_recipe = component.selected_recipe } end
    furnace.OnLoad = function(component, saved)
        if saved and saved.version == 4 then component.recipe, component.progress, component.selected_recipe = saved.recipe, math.max(0, tonumber(saved.progress) or 0), saved.selected_recipe end
    end
    local container = inst.components.container
    container.itemtestfn = function(_, item)
        for _, recipe in ipairs(recipes) do if recipe.cost[item.prefab] or recipe.output == item.prefab then return true end end
        return false
    end
end
local definitions = {
    pc_dark_terminal = { component = "pal_base_terminal", scale = 1.85 },
    pc_pal_feeder = { component = "pal_feeder", workplace = "area", supply = true, container = true, scale = 1.45 },
    pc_pal_bed = { component = "pal_rest", workplace = "home", scale = 1.6 },
    pc_pal_bed_improved = { component = "pal_rest", workplace = "home", improved = true, bank = "pc_pal_bed", scale = 1.75 },
    pc_shadow_spa = { component = "pal_rest", workplace = "home", spa = true, scale = 1.95 },
    pc_flesh_nursery = { component = "pal_nursery", container = true, scale = 1.65 },
    pc_pal_furnace = { component = "pal_furnace", workplace = "smelt", container = true, scale = 1.65 },
    pc_pal_workpost = { workplace = "area", configurable = true, scale = 1.3 },
    pc_pal_supply_crate = { supply = true, container = true, scale = 1.35 },
}
-- The private collection chest remains registered by its dedicated prefab file.
local function pose(inst)
    if not inst.AnimState then return end
    local c = inst.components
    local state = inst._pal_open and "open" or c.pal_nursery and c.pal_nursery.offspring and "working"
        or c.pal_furnace and c.pal_furnace.progress > 0 and "working" or "idle"
    if state ~= inst._pal_pose then inst.AnimState:PlayAnimation(state, true) inst._pal_pose = state end
end
local function make(name, definition)
    local bank = definition.bank or name
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform() inst.entity:AddAnimState() inst.entity:AddSoundEmitter() inst.entity:AddNetwork()
        MakeObstaclePhysics(inst, 0.5)
        inst.AnimState:SetBank(bank) inst.AnimState:SetBuild(bank) inst.AnimState:PlayAnimation("idle", true)
        inst.Transform:SetScale(definition.scale, definition.scale, definition.scale)
        inst:AddTag("structure") inst:AddTag("pal_station")
        if definition.container then inst:AddTag("_container") inst:AddTag("chest") inst:AddTag("pal_reserved") end
        inst._pal_ready = net_bool(inst.GUID, name .. ".ready", "pal_station_dirty")
        inst._pal_progress = net_byte(inst.GUID, name .. ".progress", "pal_station_dirty")
        if definition.component == "pal_base_terminal" then
            inst._pal_level = net_tinybyte(inst.GUID, name .. ".level", "pal_station_dirty")
            inst.displaynamefn = function(item) return "监工台 Lv." .. math.max(1, item._pal_level:value()) end
        elseif definition.component == "pal_feeder" then
            inst._pal_food_state = net_tinybyte(inst.GUID, name .. ".food", "pal_station_dirty")
            inst.displaynamefn = function(item) return "食槽 · " .. ({ [0] = "空粮", "余粮偏低", "粮食充足" })[item._pal_food_state:value()] end
        elseif definition.component == "pal_nursery" then
            inst._pal_misses = net_byte(inst.GUID, name .. ".misses", "pal_station_dirty")
            inst._pal_inheritance = net_string(inst.GUID, name .. ".inheritance", "pal_station_dirty")
            inst._pal_nursery_hint = net_string(inst.GUID, name .. ".hint", "pal_station_dirty")
            inst._pal_parent_owner = net_string(inst.GUID, name .. ".owner", "pal_station_dirty")
            inst._pal_trait_mask = net_tinybyte(inst.GUID, name .. ".traits", "pal_station_dirty")
        end
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then return inst end
        inst:AddComponent("inspectable")
        inst.components.inspectable.descriptionfn = function(item)
            local c = item.components
            if c.pal_base_terminal then return "监工台 Lv." .. c.pal_base_terminal.level .. " · 驻守" .. c.pal_base_terminal:WorkerLimit() .. " · 随行" .. c.pal_base_terminal:FollowerLimit() .. "，吃饱睡好就干活" end
            if c.pal_rest then return "睡满一夜恢复" .. c.pal_rest:Quality() .. "心情与至少50%生命，睡眠暂停饥饿掉血" end
            if c.pal_feeder then c.pal_feeder:RefreshState() return "适口食物自动吃，当前余粮" .. c.pal_feeder.food_count end
            if c.pal_nursery then return "蜂蜜3份选1特性；蜂王浆1份双亲各选1特性，双人联姻需双方确认归属" end
            if c.pal_furnace then return "伙伴熔炉：冶炼矿料或地脉精华，自动取料遵守仓库保留底线" end
            return "通过监工台按谁、干什么、去哪片、送到哪安排工作"
        end
        if definition.container then
            inst:AddComponent("container") inst:AddComponent("pal_storage_owner")
            inst.components.pal_storage_owner.auto = name == "pc_pal_supply_crate"
            inst.components.container:WidgetSetup(name)
            inst.components.container.onopenfn = function(item) item._pal_open = true pose(item) end
            inst.components.container.onclosefn = function(item) item._pal_open = nil pose(item) end
            logistics.Register(inst, name)
        end
        if definition.component then inst:AddComponent(definition.component) end
        if definition.workplace then
            inst:AddComponent("pal_workplace") inst.components.pal_workplace.role = definition.workplace
            inst.components.pal_workplace.configurable = definition.configurable == true
            if definition.improved then inst.components.pal_workplace.quality = 2 end
            if definition.spa then inst.components.pal_workplace.capacity = 3 end
        end
        if definition.spa then inst.components.pal_rest.spa = true end
        if definition.improved then inst.components.pal_rest.improved = true end
        if definition.supply then inst:AddComponent("pal_supply") end
        if definition.component == "pal_furnace" then installFurnace(inst) end
        if definition.component == "pal_nursery" then
            inst.OnPreLoad = function(item) item._pal_insertoutput = true end
            inst.OnLoad = function(item) item._pal_insertoutput = nil end
        end
        inst:AddComponent("lootdropper") inst:AddComponent("workable")
        inst.components.workable:SetWorkAction(ACTIONS.HAMMER) inst.components.workable:SetWorkLeft(4)
        inst.components.workable.savestate = true
        inst.components.workable:SetOnFinishCallback(function(item)
            if item.components.pal_nursery and item.components.pal_nursery.offspring then item.components.workable:SetWorkLeft(4) return end
            if item.components.container then item.components.container:DropEverything() end
            item.components.lootdropper:SpawnLootPrefab("boards") item:Remove()
        end)
        inst:ListenForEvent("itemget", pose) inst:ListenForEvent("itemlose", pose) inst:ListenForEvent("pal_smelted", pose)
        inst:ListenForEvent("onremove", function(item) registry.RemoveStation(item) logistics.Unregister(item) end)
        MakeSmallBurnable(inst) MakeSmallPropagator(inst)
        inst.components.burnable:SetOnBurntFn(function(item)
            if item.components.pal_nursery then item.components.pal_nursery:OnRemoveFromEntity() end
            if item.components.container then item.components.container:DropEverything() end
            DefaultBurntFn(item)
        end)
        return inst
    end
    return Prefab(name, fn, { Asset("ANIM", "anim/" .. bank .. ".zip") }, { "boards", "ash", "pc_pal_sphere", "pc_ley_essence", "pc_pal_archive" })
end
local prefabs, names = {}, {}
for name in pairs(definitions) do names[#names + 1] = name end
table.sort(names)
for _, name in ipairs(names) do
    local def, bank = definitions[name], definitions[name].bank or name
    prefabs[#prefabs + 1] = make(name, def)
    prefabs[#prefabs + 1] = MakePlacer(name .. "_placer", bank, bank, "idle", nil, nil, nil, def.scale)
end
return unpack(prefabs)
