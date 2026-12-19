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
                local active = night and state.isnight or state.season == flower.season
                inst.AnimState:SetLightOverride(active and (flower.tier == 4 and .22 or .10) or 0)
                if active then inst.AnimState:SetAddColour(.07, .06, .08, 0)
                else inst.AnimState:SetAddColour(0, 0, 0, 0) end
            end
            inst:WatchWorldState((flower.tier == 4 or flower.season == "night") and "isnight" or "season", refresh)
            refresh()
        end
        return inst
    end
    return Prefab(bank, fn, { Asset("ANIM", "anim/" .. bank .. ".zip") }, { "petals" })
end
for _, f in ipairs(require("palcraft/flowers").Pool) do prefabs[#prefabs + 1] = make(f) end
return unpack(prefabs)
