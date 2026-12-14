local brain = require("brains/pc_grassgekkobrain")
local tuning = require("palcraft/tuning")
local rules = require("palcraft/rules")
local traits = require("palcraft/traits")
local gear = require("palcraft/bond_data")
local M = {}

local function refreshgear(inst)
    for _, slot in ipairs({ "tool", "charm" }) do
        local id = inst["_pal_" .. slot]:value()
        local key = "_pc_effect_" .. slot
        local old = inst[key]
        if old ~= nil and old._gear ~= id then old:Remove() inst[key] = nil end
        if inst[key] == nil and gear.Gear[id] ~= nil then
            local effect = CreateEntity()
            effect.entity:AddTransform()
            effect.entity:AddAnimState()
            effect:AddTag("FX")
            effect:AddTag("NOCLICK")
            effect.persists = false
            inst:AddChild(effect)
            local height = inst.pal_species.mark_height or 2.1
            local size = math.min(1, height * .32)
            effect.Transform:SetScale(size, size, size)
            effect.Transform:SetPosition((slot == "tool" and -.17 or .17) * height, height * .39, 0)
            effect.AnimState:SetBank(id)
            effect.AnimState:SetBuild(id)
            effect.AnimState:SetFinalOffset(4)
            effect.AnimState:PlayAnimation("idle", true)
            effect._gear, inst[key] = id, effect
        end
    end
end

function M.Make(data)
    local assets = {}
    for _, name in ipairs(data.assets) do assets[#assets + 1] = Asset("ANIM", "anim/" .. name .. ".zip") end
    if data.ability ~= nil and data.ability.cargo then assets[#assets + 1] = Asset("ANIM", "anim/ui_chest_3x3.zip") end
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddSoundEmitter()
        inst.entity:AddDynamicShadow()
        inst.entity:AddNetwork()
        if (data.skills.kindle or 0) > 0 then
            inst.entity:AddLight()
            inst.Light:SetRadius(2)
            inst.Light:SetFalloff(0.6)
            inst.Light:SetIntensity(0.6)
            inst.Light:SetColour(1, 0.55, 0.25)
            inst.Light:Enable(false)
            inst:AddTag("HASHEATER")
        end
        inst.DynamicShadow:SetSize(2, 0.75)
        if data.facings == 6 then inst.Transform:SetSixFaced() else inst.Transform:SetFourFaced() end
        if data.scale ~= nil then inst.Transform:SetScale(data.scale, data.scale, data.scale) end
        MakeCharacterPhysics(inst, 1, 0.5)
        inst.AnimState:SetBank(data.bank)
        inst.AnimState:SetBuild(data.build)
        inst.AnimState:PlayAnimation(data.idle, true)
        if data.tint ~= nil then inst.AnimState:SetMultColour(unpack(data.tint)) end
        inst:AddTag("animal")
        inst:AddTag("pal_companion")
        inst:AddTag("companion")
        inst:AddTag("follower")
        if data.ability ~= nil and data.ability.cargo then inst:AddTag("_container") end
        if data.ability ~= nil and data.ability.thermal ~= nil then inst:AddTag("HASHEATER") end
        inst.pal_species = data
        inst._pal_owner = net_string(inst.GUID, data.prefab .. ".owner", "pal_dirty")
        inst._pal_followonly = net_bool(inst.GUID, data.prefab .. ".followonly", "pal_dirty")
        inst._pal_hunger = net_byte(inst.GUID, data.prefab .. ".hunger", "pal_dirty")
        inst._pal_sanity = net_byte(inst.GUID, data.prefab .. ".sanity", "pal_dirty")
        inst._pal_state = net_tinybyte(inst.GUID, data.prefab .. ".state", "pal_dirty")
        inst._pal_identity = net_string(inst.GUID, data.prefab .. ".identity", "pal_dirty")
        inst._pal_nickname = net_string(inst.GUID, data.prefab .. ".nickname", "pal_dirty")
        inst._pal_status = net_string(inst.GUID, data.prefab .. ".status", "pal_dirty")
        inst._pc_activity = net_string(inst.GUID, data.prefab .. ".activity", "pal_dirty")
        inst._pc_advice = net_string(inst.GUID, data.prefab .. ".advice", "pal_dirty")
        inst._pc_order = net_string(inst.GUID, data.prefab .. ".order", "pal_dirty")
        inst._pal_satisfaction = net_byte(inst.GUID, data.prefab .. ".satisfaction", "pal_dirty")
        inst._pal_labor = net_tinybyte(inst.GUID, data.prefab .. ".labor", "pal_dirty")
        inst._pal_tool = net_string(inst.GUID, data.prefab .. ".tool", "pc_gear_dirty")
        inst._pal_charm = net_string(inst.GUID, data.prefab .. ".charm", "pc_gear_dirty")
        inst._pal_level = net_byte(inst.GUID, data.prefab .. ".level", "pc_gear_dirty")
        inst.displaynamefn = function(item)
            local name = item._pal_nickname:value()
            local prefix = item._pal_state:value() == 2 and "暗影化·" or (item._pal_labor:value() == 3 and "叛逃·" or "")
            return prefix .. (name ~= "" and name .. "（" .. data.name .. "）" or data.name .. "伙伴")
                .. " Lv." .. math.max(1, item._pal_level:value())
        end
        inst.entity:SetPristine()
        if TheNet ~= nil and not TheNet:IsDedicated() then
            require("widgets/pccompanionmark").Attach(inst)
            inst.RefreshPalGear = refreshgear
            inst:ListenForEvent("pc_gear_dirty", refreshgear)
            inst:DoTaskInTime(0, refreshgear)
        end
        if not TheWorld.ismastersim then return inst end

        inst:AddComponent("inspectable")
        inst.components.inspectable.descriptionfn = function(item)
            local sanity = item.components.pal_sanity
            local state = sanity:IsShadow() and "暗影暴走" or (sanity.stage == "broken" and "理智崩溃" or "正常")
            local labels = {}
            for _, id in ipairs(item.components.pal_genetics.traits) do
                local trait = traits.Pool[id]
                labels[#labels + 1] = "【" .. ({ gold = "金", white = "白", red = "红" })[trait.color] .. "】" .. trait.name
            end
            local career = item.components.pal_career
            local personality = require("palcraft/career_data").Personalities[career.profile.personality].name
            return string.format("%s · %s\n饱食 %d/100 · 理智 %d/100 · %s\n%s\n满意度 %d（%s） · 档案始于第 %d 天\n%s",
                career:Name(), personality, sanity.hunger, sanity.sanity, state, career:StatusText(), career.satisfaction,
                career.mood, career.profile.day + 1, table.concat(labels, " / "))
        end
        inst:AddComponent("health")
        inst.components.health:SetMaxHealth(data.id == "grassgekko" and TUNING.GRASSGEKKO_LIFE or data.health)
        inst:AddComponent("combat")
        inst.components.combat:SetDefaultDamage(data.damage)
        inst.components.combat:SetAttackPeriod(tuning.COMPANION_ATTACK_PERIOD)
        inst.components.combat:SetRange(1.5)
        inst.components.combat:SetKeepTargetFunction(rules.CanFight)
        inst.components.combat:SetRetargetFunction(2, function(item)
            if not item.components.pal_sanity:IsShadow() then return nil end
            local x, y, z = item.Transform:GetWorldPosition()
            local players = TheSim:FindEntities(x, y, z, 18, { "player" }, { "playerghost", "INLIMBO" })
            for _, player in ipairs(players) do if rules.CanFight(item, player) then return player end end
        end)
        inst:AddComponent("lootdropper")
        inst:AddComponent("inventory")
        if data.ability ~= nil and data.ability.cargo then
            inst:AddComponent("container")
            local container = inst.components.container
            container:WidgetSetup(data.prefab)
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
        inst:AddComponent("pal_upkeep")
        inst:AddComponent("pal_bond")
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
        inst:SetBrain(brain)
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
    local dependencies = { "shadow_despawn", "kelp", "fishmeat_small" }
    for _, id in ipairs(gear.Ordered) do dependencies[#dependencies + 1] = id end
    return Prefab(data.prefab, fn, assets, dependencies)
end
return M
