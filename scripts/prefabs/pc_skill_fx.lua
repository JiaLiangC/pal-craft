-- A replicated, non-persistent presentation entity. The caller selects a
-- whitelisted bank/build/clip; no components or gameplay callbacks are added.
local assets = {}
for _, name in ipairs({ "slash", "slash_shadow", "slash_lunar", "burst", "burst_fire",
    "burst_ice", "burst_bolt", "burst_shadow", "burst_lunar", "burst_heal", "scatter_anim",
    "chips", "shards", "petal", "ember", "frost", "splash" }) do
    assets[#assets + 1] = Asset("ANIM", "anim/pc_fx_" .. name .. ".zip")
end

local builds = {
    pc_fx_slash = "pc_fx_slash", pc_fx_slash_shadow = "pc_fx_slash", pc_fx_slash_lunar = "pc_fx_slash",
    pc_fx_burst = "pc_fx_burst", pc_fx_burst_fire = "pc_fx_burst", pc_fx_burst_ice = "pc_fx_burst",
    pc_fx_burst_bolt = "pc_fx_burst", pc_fx_burst_shadow = "pc_fx_burst", pc_fx_burst_lunar = "pc_fx_burst",
    pc_fx_burst_heal = "pc_fx_burst", pc_fx_chips = "pc_fx_scatter", pc_fx_shards = "pc_fx_scatter",
    pc_fx_petal = "pc_fx_scatter", pc_fx_ember = "pc_fx_scatter", pc_fx_frost = "pc_fx_scatter",
    pc_fx_splash = "pc_fx_scatter",
}
local scatter = { burst1 = true, burst2 = true, fall = true, orbit_pre = true, orbit_loop = true, orbit_pst = true }

local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform()
    inst.entity:AddAnimState()
    inst.entity:AddNetwork()
    inst:AddTag("FX")
    inst:AddTag("NOCLICK")
    inst.persists = false
    inst.AnimState:SetBank("pc_fx_burst")
    inst.AnimState:SetBuild("pc_fx_burst")
    inst.AnimState:PlayAnimation("burst", false)
    inst.AnimState:SetFinalOffset(2)
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then return inst end

    function inst:SetFX(bank, build, clip)
        if builds[build] ~= bank or (bank == "pc_fx_scatter" and not scatter[clip])
            or (bank ~= "pc_fx_scatter" and clip ~= "burst") then return false end
        self.AnimState:SetBank(bank)
        self.AnimState:SetBuild(build)
        -- orbit_loop is a bounded one-shot here; gameplay never owns a FX loop.
        self.AnimState:PlayAnimation(clip, false)
        return true
    end
    inst:ListenForEvent("animover", inst.Remove)
    inst:DoTaskInTime(2, inst.Remove)
    return inst
end

return Prefab("pc_skill_fx", fn, assets)
