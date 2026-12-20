local logistics = require("palcraft/logistics")
local registry = require("palcraft/registry")
local camp = require("palcraft/camp_state")
local definitions = {
    pc_dark_terminal = { camp = "terminal", component = "pal_base_terminal", scale = 1.85 },
    pc_pal_feeder = { camp = "feeder", component = "pal_feeder", workplace = "area", supply = true, container = true, scale = 1.45 },
    pc_pal_bed = { camp = "bed", component = "pal_rest", workplace = "home", scale = 1.6 },
    pc_pal_bed_improved = { camp = "improved", component = "pal_rest", workplace = "home", improved = true, bank = "pc_pal_bed_upgraded", scale = 1.75 },
    pc_shadow_spa = { camp = "spa", component = "pal_rest", workplace = "home", spa = true, scale = 1.95 },
    pc_flesh_nursery = { camp = "nursery", component = "pal_nursery", container = true, scale = 1.65 },
    pc_pal_furnace = { camp = "furnace", component = "pal_furnace", workplace = "smelt", container = true, scale = 1.65 },
    pc_pal_workpost = { camp = "workpost", workplace = "area", configurable = true, scale = 1.3 },
    pc_pal_supply_crate = { camp = "storage", supply = true, container = true, scale = 1.35 },
}
-- The private collection chest remains registered by its dedicated prefab file.
local function pose(inst)
    camp.Refresh(inst)
end
local function make(name, definition)
    local bank = definition.bank or name
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform() inst.entity:AddAnimState() inst.entity:AddSoundEmitter()
        inst.entity:AddDynamicShadow()
        inst.entity:AddNetwork()
        local footprint = definition.configurable and .95 or definition.spa and 2.1 or 1.65
        inst.DynamicShadow:SetSize(footprint, footprint * .44)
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
        camp.Init(inst, definition.camp, definition.scale)
        inst.entity:SetPristine()
        if definition.component == "pal_base_terminal" then
            local function levelAppearance(item)
                local build = "pc_dark_terminal_lv" .. math.max(1, item._pal_level:value())
                item.AnimState:SetBank(build) item.AnimState:SetBuild(build)
            end
            inst:ListenForEvent("pal_station_dirty", levelAppearance)
            inst:DoTaskInTime(0, levelAppearance)
        end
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
            inst.components.container.onopenfn = function(item) item._pal_open = true pose(item) camp.Pulse(item, "open") end
            inst.components.container.onclosefn = function(item) item._pal_open = nil pose(item) camp.Pulse(item, "close") end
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
        if definition.component == "pal_nursery" then
            inst.OnPreLoad = function(item) item._pal_insertoutput = true end
            inst.OnLoad = function(item) item._pal_insertoutput = nil end
        end
        inst:AddComponent("lootdropper") inst:AddComponent("workable")
        inst.components.workable:SetWorkAction(ACTIONS.HAMMER) inst.components.workable:SetWorkLeft(4)
        inst.components.workable.savestate = true
        inst.components.workable:SetOnWorkCallback(camp.Hit)
        inst.components.workable:SetOnFinishCallback(function(item)
            if item.components.pal_nursery and item.components.pal_nursery.offspring then item.components.workable:SetWorkLeft(4) return end
            if item.components.container then item.components.container:DropEverything() end
            camp.Collapse(item)
            item.components.lootdropper:SpawnLootPrefab("boards") item:Remove()
        end)
        inst:ListenForEvent("itemget", pose) inst:ListenForEvent("itemlose", pose) inst:ListenForEvent("pal_smelted", pose)
        inst:ListenForEvent("onremove", function(item) registry.RemoveStation(item) logistics.Unregister(item) end)
        MakeSmallBurnable(inst) MakeSmallPropagator(inst)
        inst.components.burnable:SetOnBurntFn(function(item)
            camp.Stop(item)
            if item.components.pal_nursery then item.components.pal_nursery:OnRemoveFromEntity() end
            if item.components.container then item.components.container:DropEverything() end
            DefaultBurntFn(item)
        end)
        camp.Attach(inst)
        return inst
    end
    return Prefab(name, fn, { Asset("ANIM", "anim/" .. bank .. ".zip") }, { "boards", "ash", "pc_pal_sphere", "pc_ley_essence", "pc_pal_archive", "pc_camp_fx" })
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
