local catalog = require("palcraft/motion_catalog")
local appearance = require("palcraft/appearance")
local M = {}

local sockets = { pc_large_pack = "slot_pack", pc_lunar_saddle = "slot_pack", pc_queen_crown = "slot_head" }
local layers = { "slot_gear", "slot_pack", "slot_head" }
local FULL, HALF = "slot_cargo", "slot_cargo_half"

function M.Init(inst)
    local id, anim = inst.pal_species.id, inst.AnimState
    local motion = catalog[id]
    local facings = id == "beefalo" and 6 or appearance.IsHound(id) and 4 or motion and motion.facings
    if facings == 4 then inst.Transform:SetFourFaced()
    elseif facings == 6 then inst.Transform:SetSixFaced()
    else inst.Transform:SetTwoFaced() end
    for _, layer in ipairs(layers) do anim:Hide(layer) end
    if id == "beefalo" then
        anim:Hide(FULL)
        anim:Hide(HALF)
        anim:Hide("SADDLE")
    end
end

-- One existing gear net string selects one attachment from the equipment build.
function M.RefreshGear(inst, rebind)
    local id, old, anim = inst._pal_gear:value(), inst._pc_effect_gear, inst.AnimState
    if not rebind and id == (old and old._gear or "") then return end
    local art = id ~= "" and require("palcraft/strings").GearArt[id]
    local slot = art and (sockets[id] or "slot_gear")
    if old and old.slot ~= slot then
        anim:ClearOverrideSymbol(old.slot)
        if not rebind then anim:Hide(old.slot) end
    end
    if rebind then
        for _, layer in ipairs(layers) do
            if layer ~= slot then anim:Hide(layer) end
        end
    end
    if not art then inst._pc_effect_gear = nil return end
    local build = "pc_gear_" .. art
    anim:OverrideSymbol(slot, build, "slot_gear")
    if rebind or not old or old.slot ~= slot then anim:Show(slot) end
    inst._pc_effect_gear = { _gear = id, slot = slot, build = build }
end

-- Layer visibility is replicated by AnimState. Never derive it from an
-- empty client inventory or from a transport job's requested quantity.
function M.RefreshCargo(pet, rebind)
    if not pet or not pet.pal_species or pet.pal_species.id ~= "beefalo" then return end
    local worker = pet.components.pal_worker
    if not worker then return end
    local count, old = worker:CargoCount(), pet._pc_cargo_layer
    local layer = count >= 12 and FULL or count > 0 and HALF or nil
    if not rebind and layer == old then return end
    if rebind then
        if layer ~= FULL then pet.AnimState:Hide(FULL) end
        if layer ~= HALF then pet.AnimState:Hide(HALF) end
    elseif old then pet.AnimState:Hide(old) end
    if layer then pet.AnimState:Show(layer) end
    pet._pc_cargo_layer = layer
    -- Native Beefalo has an animated saddle socket, no hand-drawn cargo slots.
    -- AnimState replicates this override and visibility without client polling.
    local native = layer and not pet._pc_beefalo_signature
        and (layer == FULL and "native_cargo_full" or "native_cargo_half") or nil
    if native then
        pet.AnimState:OverrideSymbol("swap_saddle", "pc_prop_cargo_logs", native)
        pet.AnimState:Show("SADDLE")
    else
        pet.AnimState:Hide("SADDLE")
        pet.AnimState:ClearOverrideSymbol("swap_saddle")
    end
    pet._pc_native_cargo = native
end

function M.ApplyAppearance(inst, state)
    local previous = inst._pc_appearance
    local build = appearance.Apply(inst, state)
    if not previous or previous.build ~= build then
        if inst.RefreshPalGear then inst:RefreshPalGear(true) end
        if TheWorld.ismastersim then M.RefreshCargo(inst, true) end
    end
    return build
end

local function stackChanged(item)
    local inventoryitem = item.components.inventoryitem
    if inventoryitem then M.RefreshCargo(inventoryitem.owner) end
end

local function gained(pet, data)
    local stacks = pet._pc_cargo_stacks
    if not stacks then return end
    local item = data and data.item
    if item and item.components.stackable and not stacks[item] then
        stacks[item] = true
        pet:ListenForEvent("stacksizechange", stackChanged, item)
    end
    M.RefreshCargo(pet)
end

local function lost(pet, data)
    local stacks = pet._pc_cargo_stacks
    if not stacks then return end
    local item = data and (data.prev_item or data.item)
    if item and stacks[item] then
        stacks[item] = nil
        pet:RemoveEventCallback("stacksizechange", stackChanged, item)
    end
    M.RefreshCargo(pet)
end

function M.BindCargo(pet)
    if not pet.pal_species or pet.pal_species.id ~= "beefalo" or pet._pc_cargo_stacks then return end
    pet._pc_cargo_stacks = {}
    pet:ListenForEvent("itemget", gained)
    pet:ListenForEvent("itemlose", lost)
end

function M.UnbindCargo(pet)
    if not pet._pc_cargo_stacks then return end
    pet:RemoveEventCallback("itemget", gained)
    pet:RemoveEventCallback("itemlose", lost)
    for item in pairs(pet._pc_cargo_stacks) do
        pet:RemoveEventCallback("stacksizechange", stackChanged, item)
    end
    pet._pc_cargo_stacks = nil
    if pet._pc_cargo_layer then pet.AnimState:Hide(pet._pc_cargo_layer) pet._pc_cargo_layer = nil end
    pet.AnimState:Hide("SADDLE")
    pet.AnimState:ClearOverrideSymbol("swap_saddle")
    pet._pc_native_cargo = nil
end

return M
