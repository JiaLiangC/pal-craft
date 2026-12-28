local appearance = require("palcraft/appearance")
local rigs = require("palcraft/native_rig")
local M = {}

local sockets = { pc_large_pack = "slot_pack", pc_lunar_saddle = "slot_pack", pc_queen_crown = "slot_head" }
local layers = { "slot_gear", "slot_pack", "slot_head" }
local FULL, HALF = "slot_cargo", "slot_cargo_half"

function M.Init(inst)
    local id, anim = inst.pal_species.id, inst.AnimState
    if rigs.Data[id] then return end
    for _, layer in ipairs(layers) do anim:Hide(layer) end
    if id == "beefalo" then anim:Hide("SADDLE") end
end

-- One existing gear net string selects one attachment from the equipment build.
function M.RefreshGear(inst, rebind)
    local id, old, anim = inst._pal_gear:value(), inst._pc_effect_gear, inst.AnimState
    -- These game rigs have no authored slot_gear/pack/head. Keep the actual
    -- equipment in its net field and rebind only in a bank that has sockets.
    local species = inst.pal_species.id
    if rigs.Data[species] and not inst._pc_painted or appearance.IsHound(species)
        or species == "beefalo" then
        if old then
            anim:ClearOverrideSymbol(old.slot)
            inst._pc_effect_gear = nil
        end
        return
    end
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
local ox_loads = {
    pc_leaf = { half = "pc_parcel_half", full = "pc_parcel_full" },
    pc_gilt = { empty = "pc_empty", half = "pc_half", full = "pc_full" },
    pc_iron = { empty = "pc_plate", half = "pc_plate_half", full = "pc_plate_full" },
}

function M.CargoSymbol(count, look)
    -- The native saddle is a single slot. Each load includes the branch's
    -- permanent gear; the snapshot supplies a quantity, not the item type.
    local row = ox_loads[look] or ox_loads.pc_leaf
    if type(count) ~= "number" or count <= 0 then return row.empty end
    return count >= 12 and row.full or row.half
end

function M.BindSaddle(anim, symbol)
    if symbol then
        anim:OverrideSymbol("swap_saddle", appearance.Beefalo.outfit, symbol)
        anim:Show("SADDLE")
    else
        anim:Hide("SADDLE")
        anim:ClearOverrideSymbol("swap_saddle")
    end
end

function M.RefreshCargo(pet, rebind)
    if not pet or not pet.pal_species or pet.pal_species.id ~= "beefalo" then return end
    local worker = pet.components.pal_worker
    if not worker then return end
    local count = worker:CargoCount()
    local layer = count >= 12 and FULL or count > 0 and HALF or nil
    -- The layer marker denotes real cargo, not an empty occupational saddle.
    local native = M.CargoSymbol(count, pet._pc_native_skin)
    if not rebind and layer == pet._pc_cargo_layer and native == pet._pc_native_cargo then return end
    pet._pc_cargo_layer = layer
    M.BindSaddle(pet.AnimState, native)
    pet._pc_native_cargo = native
end

function M.ApplyAppearance(inst, state)
    local previous = inst._pc_appearance
    local build = appearance.Apply(inst, state)
    if not rigs.Data[inst.pal_species.id] and (not previous or previous.build ~= build) then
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
    pet._pc_cargo_layer = nil
    M.BindSaddle(pet.AnimState, nil)
    pet._pc_native_cargo = nil
end

return M
