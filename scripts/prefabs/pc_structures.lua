local function refresh_pose(item)
    local c = item.components
    local active = (c.pal_nursery and c.pal_nursery.offspring)
        or (c.pal_autosupply and c.pal_autosupply.status == "crafting")
        or (c.pal_furnace and c.pal_furnace.progress > 0 and c.pal_furnace:CanSmelt())
    local pose = item._pal_open and "open" or active and "working" or "idle"
    if item._pal_pose ~= pose then
        item.AnimState:PlayAnimation(pose, true)
        item._pal_pose = pose
    end
end

local function update_panel(item)
    local c = item.components
    if c.pal_nursery ~= nil then
        -- Also handles changes to the size of an existing honey stack.
        c.pal_nursery:Refresh()
    elseif c.pal_autosupply ~= nil then
        local state = c.pal_autosupply:GetStatus()
        local label = require("palcraft/strings").SupplyStatus[state.status]
        if state.recipe ~= nil then
            local name = ({ ration = "伙伴饲料", toolkit = "维护包", spiritfeed = "灵性补给" })[state.recipe]
            label = name .. " · " .. (state.status == "crafting" and math.ceil(state.remaining_time) .. " 秒" or label)
        end
        item._pal_panel_status:set(label)
        item._pal_progress:set(math.floor(state.progress))
    elseif c.pal_furnace ~= nil then
        local recipe = c.pal_furnace:Recipe()
        local progress = 0
        if recipe ~= nil and recipe.id == c.pal_furnace.recipe then
            progress = c.pal_furnace.progress / require("palcraft/calendar").ToSeconds(recipe.days)
        end
        item._pal_progress:set(math.min(100, math.floor(100 * progress)))
        item._pal_panel_status:set(recipe ~= nil
            and ({ stone = "石砖", moon = "月岩", ancient = "铥矿" })[recipe.id] or "缺少矿料或木炭")
    end
end

local function open_container(item)
    item._pal_open = true
    refresh_pose(item)
    if item._pal_panel_status ~= nil or item.components.pal_nursery ~= nil then
        update_panel(item)
        item._pal_panel_task = item:DoPeriodicTask(1, update_panel)
    end
end

local function close_container(item)
    item._pal_open = nil
    refresh_pose(item)
    if item._pal_panel_task ~= nil then item._pal_panel_task:Cancel() item._pal_panel_task = nil end
end
local definitions = {
    pc_dark_terminal = { component = "pal_base_terminal", scale = 1.85 },
    pc_pal_feeder = { component = "pal_feeder", supply = true, container = true, scale = 1.45 },
    pc_pal_bed = { component = "pal_rest", workplace = "home", scale = 1.6 },
    pc_shadow_spa = { component = "pal_rest", spa = true, scale = 1.95 },
    pc_flesh_nursery = { component = "pal_nursery", container = true, scale = 1.65 },
    pc_pal_furnace = { component = "pal_furnace", workplace = "smelt", container = true, scale = 1.65 },
    pc_pal_storage = { container = true, scale = 1.35 },
    pc_pal_workpost = { workplace = "area", configurable = true, scale = 1.3 },
    pc_pal_supply_crate = { supply = true, container = true, scale = 1.35 },
    pc_pal_workshop = { component = "pal_autosupply", feeder = true, supply = true, container = true, scale = 1.7 },
}

local function make(name, definition)
    local assets = { Asset("ANIM", "anim/" .. name .. ".zip") }
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddSoundEmitter()
        inst.entity:AddNetwork()
        MakeObstaclePhysics(inst, 0.5)
        inst.AnimState:SetBank(name)
        inst.AnimState:SetBuild(name)
        inst.AnimState:PlayAnimation("idle", true)
        if definition.scale ~= nil then inst.Transform:SetScale(definition.scale, definition.scale, definition.scale) end
        inst:AddTag("structure")
        inst:AddTag("pal_station")
        if definition.container then inst:AddTag("_container") inst:AddTag("chest") end
        if definition.container and name ~= "pc_pal_storage" then inst:AddTag("pal_reserved") end
        inst._pal_mode = net_tinybyte(inst.GUID, name .. ".mode", "pal_station_dirty")
        inst._pal_ready = net_bool(inst.GUID, name .. ".ready", "pal_station_dirty")
        inst._pal_progress = net_byte(inst.GUID, name .. ".progress", "pal_station_dirty")
        if definition.component == "pal_nursery" then
            inst._pal_misses = net_byte(inst.GUID, name .. ".misses", "pal_station_dirty")
            inst._pal_inheritance = net_string(inst.GUID, name .. ".inheritance", "pal_station_dirty")
            inst._pal_nursery_hint = net_string(inst.GUID, name .. ".reason", "pal_station_dirty")
            inst._pal_parent_owner = net_string(inst.GUID, name .. ".parentowner", "pal_station_dirty")
            inst._pal_trait_mask = net_tinybyte(inst.GUID, name .. ".traitmask", "pal_station_dirty")
            inst.displaynamefn = function(item)
                local progress = item._pal_progress:value()
                local title = STRINGS.NAMES.PC_FLESH_NURSERY
                return progress > 0 and progress < 100 and title .. " · 孵化 " .. progress .. "%" or title
            end
        elseif definition.component == "pal_autosupply" or definition.component == "pal_furnace" then
            inst._pal_panel_status = net_string(inst.GUID, name .. ".panel", "pal_station_dirty")
        end
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then return inst end

        inst:AddComponent("inspectable")
        inst.components.inspectable.descriptionfn = function(item)
            if item.components.pal_base_terminal ~= nil then
                local base = item.components.pal_base_terminal
                return "基地等级 " .. base.level .. " · 岗位 " .. base:WorkerLimit()
                    .. " · 工作制度：" .. require("palcraft/tuning").MODES[base.mode].name
                    .. "。右键查看生产、补给与成员授权。"
            elseif item.components.pal_nursery ~= nil then
                local nursery = item.components.pal_nursery
                if nursery.endtime ~= nil then return "孵化剩余 " .. require("palcraft/calendar").FormatSeconds(math.max(0, nursery.endtime - GetTime())) .. "。" end
                return "前两格放本人的同科伙伴球，第三格放三份蜂蜜；蜂王浆用于高级遗传。鸟类第四格需高脚鸟蛋，龙蝇类需龙蝇蛋。"
            elseif item.components.pal_autosupply ~= nil then
                local status = item.components.pal_autosupply:GetStatus()
                return "按目标库存自动制作饲料与已解锁耗材，并喂养附近伙伴。\n状态："
                    .. (require("palcraft/strings").SupplyStatus[status.status] or "等待原料") .. "。在监工台补给页调整目标。"
            elseif item.components.pal_furnace ~= nil then
                return "放入木炭和石料、月亮玻璃或铥矿碎片，由冶炼伙伴加工。进度 " .. item._pal_progress:value() .. "% 。"
            elseif item.components.pal_workplace ~= nil then
                local workplace = item.components.pal_workplace
                if workplace.configurable then
                    return require("palcraft/routes").Name(workplace) .. "，工作半径 " .. workplace.radius_tiles .. " 格。通过监工台给伙伴划定范围。"
                elseif workplace.role == "home" then
                    return "住所舒适等级 " .. workplace.quality .. "；通过监工台指定住户，并用木板与草改善。"
                end
                return "岗位：" .. require("palcraft/career_data").RoleNames[workplace.role]
                    .. "；编制 " .. workplace.capacity .. "；优先级 " .. workplace.priority .. "。通过监工台安排专职与替补。"
            end
            return STRINGS.CHARACTERS.GENERIC.DESCRIBE[string.upper(name)]
        end
        if definition.container then
            inst:AddComponent("container")
            inst:AddComponent("pal_storage_owner")
            -- The engine assigns inst.prefab after the constructor returns.
            inst.components.pal_storage_owner.auto = name == "pc_pal_supply_crate"
            require("palcraft/logistics").Register(inst, name)
            inst.components.container:WidgetSetup(name)
            inst.components.container.onopenfn = open_container
            inst.components.container.onclosefn = close_container
        end
        if definition.component ~= nil then
            inst:AddComponent(definition.component)
            if definition.spa then inst.components.pal_rest.spa = true end
            if definition.component == "pal_nursery" then
                -- Container:OnLoad restores saved items through the same slot checks.
                inst.OnPreLoad = function(item) item._pal_insertoutput = true end
                inst.OnLoad = function(item) item._pal_insertoutput = nil end
            end
        end
        if definition.workplace ~= nil then
            inst:AddComponent("pal_workplace")
            inst.components.pal_workplace.role = definition.workplace
            inst.components.pal_workplace.configurable = definition.configurable == true
        end
        if definition.supply then inst:AddComponent("pal_supply") end
        if definition.feeder then inst:AddComponent("pal_feeder") end
        if inst._pal_panel_status or inst.components.pal_nursery then
            inst:DoPeriodicTask(2, refresh_pose)
        end
        inst:AddComponent("lootdropper")
        inst:AddComponent("workable")
        inst.components.workable:SetWorkAction(ACTIONS.HAMMER)
        inst.components.workable.savestate = true
        inst.components.workable:SetWorkLeft(4)
        inst.components.workable:SetOnFinishCallback(function(item)
            if item.components.container ~= nil then item.components.container:DropEverything() end
            item.components.lootdropper:SpawnLootPrefab("boards")
            item:Remove()
        end)
        MakeSmallBurnable(inst)
        inst.components.burnable:SetOnBurntFn(function(item)
            if item.components.container ~= nil then item.components.container:DropEverything() end
            DefaultBurntFn(item)
        end)
        MakeSmallPropagator(inst)
        return inst
    end
    return Prefab(name, fn, assets, { "ash", "boards", "pc_pal_sphere", "pc_ancient_sphere" })
end

local prefabs = {}
local names = {}
for name in pairs(definitions) do names[#names + 1] = name end
table.sort(names)
for _, name in ipairs(names) do
    local definition = definitions[name]
    prefabs[#prefabs + 1] = make(name, definition)
    prefabs[#prefabs + 1] = MakePlacer(name .. "_placer", name, name, "idle", nil, nil, nil, definition.scale)
end
return unpack(prefabs)
