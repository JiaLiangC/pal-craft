local brain = require("brains/pc_grassgekkobrain")
local tuning = require("palcraft/tuning")
local rules = require("palcraft/rules")
local traits = require("palcraft/pal_traits")
local slots = require("palcraft/motion_slots")
local gear = require("palcraft/pal_gear")
local combat_replication = require("palcraft/combat_replication")
local appearance = require("palcraft/appearance")
local rigs = require("palcraft/native_rig")
local M = {}

function M.Make(data)
    local build = "pc_buddy_" .. data.id
    local assets = {}
    for _, name in ipairs(require("palcraft/motion_assets").ForSpecies(data)) do
        assets[#assets+1] = Asset("ANIM", "anim/"..name..".zip")
    end
    if data.ability and data.ability.cargo then assets[#assets+1] = Asset("ANIM", "anim/ui_chest_3x3.zip") end
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddSoundEmitter()
        inst.entity:AddDynamicShadow()
        inst.entity:AddNetwork()
        if (data.skills.kindle or 0) > 0 or data.permanent_light then
            inst.entity:AddLight()
            inst.Light:SetRadius(2)
            inst.Light:SetFalloff(0.6)
            inst.Light:SetIntensity(0.6)
            inst.Light:SetColour(1, 0.55, 0.25)
            inst.Light:Enable(false)
            inst:AddTag("HASHEATER")
        end
        local width = math.min(3.25, (data.mark_height or 2.1) * .64)
        inst.DynamicShadow:SetSize(width, width * .38)
        MakeCharacterPhysics(inst, 1, 0.5)
        inst.pal_species = data
        if data.id == "beefalo" then appearance.BeefaloBank(inst)
        elseif appearance.IsHound(data.id) then appearance.HoundBank(inst)
        elseif rigs.Data[data.id] then rigs.Switch(inst, false, nil, true)
        else rigs.Painted(inst, build, nil, true) end
        slots.Init(inst)
        inst:AddTag("animal")
        inst:AddTag("pal_companion")
        inst:AddTag("companion")
        inst:AddTag("follower")
        inst:AddTag("_container")
        if data.ability ~= nil and data.ability.thermal ~= nil then inst:AddTag("HASHEATER") end
        inst._pal_owner = net_string(inst.GUID, data.prefab .. ".owner", "pal_dirty")
        inst._pal_followonly = net_bool(inst.GUID, data.prefab .. ".followonly", "pal_dirty")
        inst._pal_hunger = net_byte(inst.GUID, data.prefab .. ".hunger", "pal_dirty")
        inst._pal_mood = net_byte(inst.GUID, data.prefab .. ".mood", "pal_dirty")
        inst._pal_state = net_tinybyte(inst.GUID, data.prefab .. ".state", "pal_dirty")
        inst._pal_identity = net_string(inst.GUID, data.prefab .. ".identity", "pal_dirty")
        inst._pal_nickname = net_string(inst.GUID, data.prefab .. ".nickname", "pal_dirty")
        inst._pal_status = net_string(inst.GUID, data.prefab .. ".status", "pal_dirty")
        inst._pc_activity = net_string(inst.GUID, data.prefab .. ".activity", "pal_dirty")
        inst._pc_advice = net_string(inst.GUID, data.prefab .. ".advice", "pal_dirty")
        inst._pc_order = net_string(inst.GUID, data.prefab .. ".order", "pal_dirty")
        inst._pal_satisfaction = net_byte(inst.GUID, data.prefab .. ".satisfaction", "pal_dirty")
        inst._pal_labor = net_tinybyte(inst.GUID, data.prefab .. ".labor", "pal_dirty")
        inst._pal_gear = net_string(inst.GUID, data.prefab .. ".gear", "pc_gear_dirty")
        if rigs.Data[data.id] then
            inst._pc_painted_net = net_bool(inst.GUID, data.prefab .. ".painted", "pc_gear_dirty")
            if rigs.Data[data.id].inserts then
                inst._pc_insert_net = net_bool(inst.GUID, data.prefab .. ".insert", "pc_gear_dirty")
            end
        end
        inst._pal_nature = net_string(inst.GUID, data.prefab .. ".nature", "pal_dirty")
        inst._pal_stage = net_string(inst.GUID, data.prefab .. ".stage", "pc_gear_dirty")
        inst._pal_form = net_string(inst.GUID, data.prefab .. ".form", "pc_gear_dirty")
        inst._pal_faction = net_string(inst.GUID, data.prefab .. ".faction", "pc_gear_dirty")
        inst._pal_rift_affinity = net_string(inst.GUID, data.prefab .. ".rift_affinity", "pc_gear_dirty")
        inst._pal_hot = net_bool(inst.GUID, data.prefab .. ".hot", "pc_gear_dirty")
        if data.id == "hound" then
            inst._pc_tusk = net_bool(inst.GUID, data.prefab .. ".tusk", "pc_gear_dirty")
        end
        inst._pal_shiny = net_bool(inst.GUID, data.prefab .. ".shiny", "pc_gear_dirty")
        inst._pal_everstone = net_bool(inst.GUID, data.prefab .. ".everstone", "pc_gear_dirty")
        inst._pal_visual_scale = net_byte(inst.GUID, data.prefab .. ".visual_scale", "pc_gear_dirty")
        inst._pal_bond = net_byte(inst.GUID, data.prefab .. ".bond", "pal_dirty")
        inst._pc_health = net_byte(inst.GUID, data.prefab .. ".health", "pal_dirty")
        inst._pc_bubble = net_string(inst.GUID, data.prefab .. ".bubble", "pal_dirty")
        inst._pal_level = net_byte(inst.GUID, data.prefab .. ".level", "pc_gear_dirty")
        combat_replication.Declare(inst, data.prefab)
        inst:AddComponent("colouraddersync")
        if not TheWorld.ismastersim then
            inst.components.colouraddersync:SetColourChangedFn(function(item, r, g, b, a)
                item.AnimState:SetAddColour(r, g, b, a)
            end)
        end
        inst.displaynamefn = function(item)
            local name = item._pal_nickname:value()
            local prefix = item._pal_shiny:value() and "★ " or ""
            return prefix .. (name ~= "" and name .. "（" .. data.name .. "）" or data.name .. "伙伴")
                .. " Lv." .. math.max(1, item._pal_level:value())
        end
        inst.entity:SetPristine()
        inst.ApplyPalAppearance = slots.ApplyAppearance
        if data.id == "pigman" and inst.WatchWorldState then
            inst:WatchWorldState("phase", function() rigs.Refresh(inst) end)
        end
        if TheNet ~= nil and not TheNet:IsDedicated() then
            require("widgets/pccompanionmark").Attach(inst)
            inst.RefreshPalGear = slots.RefreshGear
            local function refreshappearance(item)
                local encoded = item._pal_visual_scale:value()
                local scale = encoded > 0 and encoded / 100 or 1
                local affinity, faction = item._pal_rift_affinity:value(), item._pal_faction:value()
                item:ApplyPalAppearance({ scale = scale, shiny = item._pal_shiny:value(), stage = item._pal_stage:value(),
                    tusk = item._pc_tusk and item._pc_tusk:value(),
                    form = item._pal_form:value(), everstone = item._pal_everstone:value(), heated = item._pal_hot:value(),
                    rift_affinity = affinity ~= "" and affinity or nil, faction = faction ~= "" and faction or nil })
                item:RefreshPalGear()
            end
            inst:ListenForEvent("pc_gear_dirty", refreshappearance)
            inst:DoTaskInTime(0, refreshappearance)
        end
        if not TheWorld.ismastersim then return inst end
        rigs.Bind(inst)
        inst:AddComponent("colouradder")
        require("palcraft/motion_effects").Bind(inst)
        require("palcraft/motion_expressions").Bind(inst)

        inst:AddComponent("inspectable")
        inst.components.inspectable.descriptionfn = function(item)
            local needs, genes = item.components.pal_sanity, item.components.pal_genetics
            local labels = {}
            for _, id in ipairs(genes.abilities) do
                labels[#labels + 1] = traits.Abilities[id].name
            end
            local career = item.components.pal_career
            return string.format("%s · %s · Lv.%d\n饱食 %d/100 · 心情 %d/100 · 亲密 %d\n%s\n%s",
                career:Name(), traits.Natures[genes.nature].name, genes.growth.level,
                needs.hunger, needs.mood, genes.bond, career:StatusText(), table.concat(labels, " / "))
        end
        inst:AddComponent("health")
        inst.components.health:SetMaxHealth(data.health)
        inst:AddComponent("combat")
        inst.components.combat:SetDefaultDamage(data.damage)
        inst.components.combat:SetAttackPeriod(tuning.COMPANION_ATTACK_PERIOD)
        inst.components.combat:SetRange(1.5)
        inst.components.combat:SetKeepTargetFunction(rules.CanFight)
        inst:AddComponent("lootdropper")
        inst:AddComponent("inventory")
        do
            inst:AddComponent("container")
            local container = inst.components.container
            container:WidgetSetup("pc_pal_pack_" .. data.pack[1])
            local open = container.Open
            container.Open = function(component, doer)
                if rules.AlivePlayer(doer) and require("palcraft/access").CanShare(inst, doer) then return open(component, doer) end
                return false
            end
        end
        inst:AddComponent("locomotor")
        inst.components.locomotor.walkspeed = data.speed or 2
        inst.components.locomotor.runspeed = data.speed or 6
        inst:AddComponent("planarentity")
        inst:AddComponent("planardamage")
        inst.components.planardamage:SetBaseDamage(0)
        inst:AddComponent("follower")
        inst.components.follower.neverexpire = true
        inst.components.follower.noleashing = true
        inst.components.follower.canaccepttarget = false
        inst.components.follower:KeepLeaderOnAttacked()
        inst:AddComponent("pal_worker")
        inst:AddComponent("pal_genetics")
        inst:AddComponent("pal_sanity")
        inst:AddComponent("pal_companion")
        inst:AddComponent("pal_career")
        inst:AddComponent("pal_bond")
        combat_replication.Bind(inst)
        inst:AddComponent("talker")
        inst.components.talker.font = BODYTEXTFONT
        inst.components.talker.fontsize = 18
        inst:DoPeriodicTask(2, require("palcraft/speech").Update)
        if inst.Light ~= nil or (data.ability ~= nil and data.ability.thermal ~= nil) then
            inst:AddComponent("heater")
            local cold = data.ability ~= nil and data.ability.thermal == "cold"
            inst.components.heater:SetThermics(not cold, cold)
            inst.components.heater:SetHeatRadiusCutoff(4)
            inst.components.heater.heat = nil
        end
        MakeSmallBurnableCharacter(inst)
        MakeSmallFreezableCharacter(inst)
        inst:SetStateGraph("SGpc_grassgekko")
        local function withdraw(item)
            local mem = item.sg and item.sg.statemem
            if mem and mem.cancel_motion then mem.cancel_motion(item) end
        end
        inst:ListenForEvent("enterlimbo", withdraw)
        inst:ListenForEvent("entitysleep", withdraw)
        inst:ListenForEvent("onremove", withdraw)
        inst:SetBrain(brain)
        local activity = require("palcraft/activity_log")
        inst:ListenForEvent("attacked", activity.Attacked)
        inst:ListenForEvent("pal_skill_learned", activity.Learned)
        inst:ListenForEvent("pal_evolution_revealed", activity.Transformed)
        inst:DoTaskInTime(0, function()
            inst.components.pal_genetics:RefreshStats()
        end)
        inst:ListenForEvent("freeze", function() inst.components.pal_worker:CancelJob() end)
        inst:ListenForEvent("gotosleep", function() inst.components.pal_worker:CancelJob() end)
        inst:ListenForEvent("death", function(_, event)
            inst.components.pal_career:SetStatus("dead")
            inst.components.pal_career:RecordLoss("death", event)
            inst.components.pal_worker:CancelJob()
            inst.components.pal_companion:Bind(nil)
            inst.components.inventory:DropEverything()
            if inst.components.container ~= nil then inst.components.container:DropEverything() end
            inst:DoTaskInTime(3, inst.Remove)
        end)
        return inst
    end
    local dependencies = { "kelp", "fishmeat_small" }
    for _, id in ipairs(gear.Ordered) do dependencies[#dependencies + 1] = id end
    return Prefab(data.prefab, fn, assets, dependencies)
end
return M
