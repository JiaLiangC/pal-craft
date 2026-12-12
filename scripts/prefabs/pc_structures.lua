local assets = {
    Asset("ANIM", "anim/treasure_chest.zip"),
    Asset("ANIM", "anim/ui_chest_3x3.zip"),
}
local definitions = {
    pc_dark_terminal = { component = "pal_base_terminal", tint = { 0.3, 0.25, 0.4, 1 } },
    pc_pal_feeder = { component = "pal_feeder", supply = true, container = true, tint = { 0.6, 0.9, 0.5, 1 } },
    pc_pal_bed = { component = "pal_rest", workplace = "home", tint = { 0.85, 0.7, 0.4, 1 }, scale = 0.8 },
    pc_shadow_spa = { component = "pal_rest", spa = true, tint = { 0.4, 0.8, 1, 1 }, scale = 1.3 },
    pc_flesh_nursery = { component = "pal_nursery", container = true, tint = { 1, 0.5, 0.5, 1 } },
    pc_pal_furnace = { component = "pal_furnace", workplace = "smelt", container = true, tint = { 1, 0.65, 0.2, 1 } },
    pc_pal_storage = { container = true, tint = { 0.8, 0.8, 0.65, 1 } },
    pc_pal_workpost = { workplace = "plant", configurable = true, tint = { 0.35, 0.75, 0.65, 1 }, scale = 0.7 },
    pc_pal_supply_crate = { supply = true, container = true, tint = { 0.7, 0.6, 0.3, 1 } },
    pc_pal_workshop = { component = "pal_autosupply", feeder = true, supply = true, container = true,
        tint = { 0.5, 0.75, 0.55, 1 } },
}

local function make(name, definition)
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddSoundEmitter()
        inst.entity:AddNetwork()
        MakeObstaclePhysics(inst, 0.5)
        inst.AnimState:SetBank("chest")
        inst.AnimState:SetBuild("treasure_chest")
        inst.AnimState:PlayAnimation("closed")
        inst.AnimState:SetMultColour(unpack(definition.tint))
        if definition.scale ~= nil then inst.Transform:SetScale(definition.scale, definition.scale, definition.scale) end
        inst:AddTag("structure")
        inst:AddTag("pal_station")
        if definition.container then inst:AddTag("_container") inst:AddTag("chest") end
        if definition.container and name ~= "pc_pal_storage" then inst:AddTag("pal_reserved") end
        inst._pal_mode = net_tinybyte(inst.GUID, name .. ".mode", "pal_station_dirty")
        inst._pal_ready = net_bool(inst.GUID, name .. ".ready", "pal_station_dirty")
        inst._pal_progress = net_byte(inst.GUID, name .. ".progress", "pal_station_dirty")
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
                if workplace.role == "home" then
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
            inst.components.container:WidgetSetup(name)
            inst.components.container.onopenfn = function(item) item.AnimState:PlayAnimation("open") end
            inst.components.container.onclosefn = function(item) item.AnimState:PlayAnimation("closed") end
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
    prefabs[#prefabs + 1] = MakePlacer(name .. "_placer", "chest", "treasure_chest", "closed")
end
return unpack(prefabs)
