local camp = require("palcraft/camp_state")
local assets = { Asset("ANIM", "anim/pc_camp_ambient.zip") }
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
