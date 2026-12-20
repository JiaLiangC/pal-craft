local prefabs = {}
local function make(flower)
    local bank = flower.prefab
    local function fn()
        local inst = CreateEntity()
        inst.entity:AddTransform()
        inst.entity:AddAnimState()
        inst.entity:AddNetwork()
        inst.Transform:SetTwoFaced()
        inst.AnimState:SetBank(bank)
        inst.AnimState:SetBuild(bank)
        inst.AnimState:PlayAnimation("idle", true)
        inst:AddTag("pc_flower")
        if flower.tier <= 2 then inst:AddTag("flower") end
        if flower.tier >= 3 then
            inst.entity:AddLight()
            inst.Light:SetFalloff(.8) inst.Light:SetIntensity(.35) inst.Light:SetRadius(flower.tier == 4 and .7 or .45)
            inst.Light:SetColour(.7, .8, 1) inst.Light:Enable(false)
            inst.AnimState:SetBloomEffectHandle("shaders/anim.ksh")
            inst.AnimState:SetLightOverride(0)
            inst._pc_flower_glow = net_bool(inst.GUID, bank .. ".glow", "pc_flower_glow_dirty")
            local function appearance(plant)
                local active = not TheNet:IsDedicated() and not plant:IsAsleep() and plant._pc_flower_glow:value()
                plant.Light:Enable(active)
                plant.AnimState:SetLightOverride(active and (flower.tier == 4 and .22 or .10) or 0)
                plant.AnimState:SetAddColour(active and .07 or 0, active and .06 or 0, active and .08 or 0, 0)
            end
            inst:ListenForEvent("pc_flower_glow_dirty", appearance)
            inst.OnEntitySleep = function(plant)
                plant.Light:Enable(false) plant.AnimState:SetLightOverride(0) plant.AnimState:SetAddColour(0, 0, 0, 0)
            end
            inst.OnEntityWake = appearance
            inst:ListenForEvent("onremove", function(plant) plant.Light:Enable(false) end)
            inst:DoTaskInTime(0, appearance)
        end
        inst.entity:SetPristine()
        if not TheWorld.ismastersim then return inst end

        inst:AddComponent("inspectable")
        inst.components.inspectable.descriptionfn = function(plant, viewer)
            local owner = plant.components.pal_garden_plant
            local hint = owner and (viewer and owner.owner == viewer.userid and "自己种的，采摘返还一片花瓣。"
                or "别人的花圃，只能欣赏。") or "一朵盛开的花。"
            return flower.name .. "。" .. hint
        end
        inst:AddComponent("pickable")
        local pick = inst.components.pickable
        pick:SetUp("petals")
        pick.remove_when_picked = true
        pick.quickpick = true
        pick.picksound = "dontstarve/wilson/pickup_plants"
        MakeSmallBurnable(inst)
        MakeSmallPropagator(inst)
        if flower.tier >= 3 then
            local function refresh()
                local state = TheWorld.state
                local night = flower.tier == 4 or flower.season == "night"
                inst._pc_flower_glow:set(not inst:HasTag("burnt") and not state.isday and (night or state.season == flower.season))
            end
            inst:WatchWorldState("isday", refresh)
            if flower.season and flower.season ~= "night" then inst:WatchWorldState("season", refresh) end
            inst:ListenForEvent("onburnt", function(plant) plant._pc_flower_glow:set(false) end)
            refresh()
        end
        return inst
    end
    return Prefab(bank, fn, { Asset("ANIM", "anim/" .. bank .. ".zip") }, { "petals" })
end
for _, f in ipairs(require("palcraft/flowers").Pool) do prefabs[#prefabs + 1] = make(f) end
return unpack(prefabs)
