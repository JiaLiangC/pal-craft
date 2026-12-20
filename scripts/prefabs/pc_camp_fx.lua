local camp = require("palcraft/camp_state")
local assets = {}
for _, name in ipairs({ "fire", "heal", "lunar", "shadow", "ice", "scatter_anim", "ground", "ritual",
    "chips", "petal", "spark", "shadow_wisp", "splash" }) do
    assets[#assets + 1] = Asset("ANIM", "anim/pc_fx_" .. name .. ".zip")
end
local function fn()
    local inst = CreateEntity()
    inst.entity:AddTransform() inst.entity:AddSoundEmitter() inst.entity:AddNetwork()
    inst:AddTag("FX") inst:AddTag("NOCLICK")
    inst.persists = false
    -- The same pristine contract is used by facilities and vanilla station proxies.
    camp.Init(inst, "storage")
    inst.entity:SetPristine()
    if not TheWorld.ismastersim then return inst end
    return inst
end
return Prefab("pc_camp_fx", fn, assets)
