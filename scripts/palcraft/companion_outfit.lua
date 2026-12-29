-- Native Build and logical skin are distinct: routing still keys L2 clips by skin.
local parts = require("palcraft/companion_parts")
local M = {}
local bases = { pigman = "pig_build", bee = "bee_build" }
local white = {1,1,1,1}
local fur = {"hound_body","hound_upperjaw","hound_lowerjaw","hound_ear","hound_leg","hound_tail","hound_cheek"}
local skin = {"pig_head","pig_ear","pig_arm","pig_leg","pig_torso","pig_cheeks","pig_skirt","tail"}
local porcelain = {.72,1,.95,1}
local wings = {pc_bee_apiary_steward_skin={1,.89,.61,1}, pc_bee_holy_honey_healer_skin={.96,.98,1,1}}
local aliases = {pc_pigman_shiny_skin="pc_pigman_skin",pc_bee_shiny_skin="pc_bee_skin"}

function M.Base(id, logical)
    if id == "pigman" and logical == "pc_pigman_moon_pig_skin" then return "werepig_build" end
    return bases[id] or logical
end

local function emptyHands(anim)
    anim:ClearOverrideSymbol("swap_object")
    anim:Hide("ARM_carry")
    anim:Hide("ARM_carry_up")
    anim:Hide("ARM_ carry_up")
    anim:Show("ARM_normal")
end

-- The native death animation throws a loose hat away. A tied knot or mane cannot fly off.
function M.PigHeadpiece(anim, clip, previous)
    local hidden = clip=="hit" or clip=="death" or clip=="corpse" or clip=="corpse_hit"
    if not clip and anim.IsCurrentAnimation then
        hidden = anim:IsCurrentAnimation("hit") or anim:IsCurrentAnimation("death")
            or anim:IsCurrentAnimation("corpse") or anim:IsCurrentAnimation("corpse_hit")
    end
    if hidden ~= previous then
        if hidden then anim:Hide("HAT") else anim:Show("HAT") end
    end
    return hidden
end

local shared_pig_clips = {"sleep_pre","sleep_loop","sleep_pst","hit","death","frozen",
    "frozen_loop_pst","howl","idle_angry","eat","pig_pickup"}

function M.PigOverlap(anim, clip, facing)
    if facing == nil and anim.GetCurrentFacing then facing = anim:GetCurrentFacing() end
    if facing == nil then return end
    -- Side atk has one visible arm. Other views and were_atk have multiple
    -- arm instances, so swapping that symbol there would move the far arm too.
    if facing == FACING_RIGHT or facing == FACING_LEFT then
        if clip == "atk" or not clip and anim:IsCurrentAnimation("atk") then return "pig_arm" end
        return
    end
    if facing ~= FACING_UP then return end
    -- These clips use a shared front symbol even when the actor faces away.
    for _, shared in ipairs(shared_pig_clips) do
        if clip == shared or not clip and anim:IsCurrentAnimation(shared) then return end
    end
    return "pig_torso"
end

function M.PigDepth(anim, overlap)
    if not anim.ClearSymbolExchanges then return end
    anim:ClearSymbolExchanges()
    if overlap then anim:SetSymbolExchange("swap_hat",overlap) end
end

function M.Clear(anim, old)
    if not old then return end
    for target in pairs(old.parts) do anim:ClearOverrideSymbol(target) end
    for target in pairs(old.phase_parts or {}) do anim:ClearOverrideSymbol(target) end
    if old.pack == "pc_swine_contract" then
        for _,symbol in ipairs(skin) do
            if anim.SetSymbolSaturation then anim:SetSymbolSaturation(symbol,1) end
            if anim.SetSymbolBrightness then anim:SetSymbolBrightness(symbol,1) end
            if anim.SetSymbolAddColour then anim:SetSymbolAddColour(symbol,0,0,0,0) end
        end
        for _,symbol in ipairs({"swap_hat","pig_belt","swap_object"}) do
            if anim.SetSymbolSaturation then anim:SetSymbolSaturation(symbol,1) end
            if anim.SetSymbolBrightness then anim:SetSymbolBrightness(symbol,1) end
            if anim.SetSymbolAddColour then anim:SetSymbolAddColour(symbol,0,0,0,0) end
            if anim.SetSymbolMultColour then anim:SetSymbolMultColour(symbol,1,1,1,1) end
        end
        anim:ClearOverrideSymbol("pig_belt")
        for _, symbol in ipairs(old.hide_symbols or {}) do anim:ShowSymbol(symbol) end
        anim:Hide("HAT")
        anim:Hide("belt")
        emptyHands(anim)
        M.PigDepth(anim, false)
    end
    if anim.SetSymbolMultColour then
        if old.pack == "pc_hound_leaders" then anim:SetSymbolMultColour("hound_maw",1,1,1,1) end
        if old.pack == "pc_honey_contract" then
            anim:SetSymbolMultColour("body",1,1,1,1)
            anim:SetSymbolMultColour("inner wing",1,1,1,1)
        else
            for _,symbol in ipairs(old.pack == "pc_swine_contract" and skin or fur) do
                anim:SetSymbolMultColour(symbol,1,1,1,1)
            end
        end
    end
end

function M.Apply(anim, id, logical, shiny, old, force, tint, is_ui)
    local key = aliases[logical] or logical
    local row = assert(parts[key], "Missing companion outfit: "..tostring(key))
    if force or old ~= row then
        M.Clear(anim,old)
        for target,source in pairs(row.parts) do anim:OverrideSymbol(target,row.pack,source) end
    end
    local phase = TheWorld and TheWorld.state and TheWorld.state.phase
    local dusk = phase == "dusk" or phase == "night"
    for target,source in pairs(row.phase_parts or {}) do
        if shiny and dusk then anim:OverrideSymbol(target,row.shiny_build,source)
        else anim:ClearOverrideSymbol(target) end
    end
    if id == "pigman" then
        M.PigHeadpiece(anim)
        anim:Hide("belt")
        emptyHands(anim)
    end
    anim:SetMultColour(1,1,1,1)
    if anim.SetSymbolMultColour then
        if id == "pigman" then
            local colour = shiny and row.shiny_tint or row.tint or white
            local add = shiny and row.shiny_add or row.add or {0,0,0,0}
            local saturation, brightness = row.saturation or 1, row.brightness or 1
            local world = not is_ui and row.world or nil
            if world then
                colour = shiny and (dusk and world.dusk_shiny_tint or world.shiny_tint)
                    or (dusk and world.dusk_tint or world.tint)
                add = shiny and (dusk and world.dusk_shiny_add or world.shiny_add)
                    or (dusk and world.dusk_add or world.add) or {0,0,0,0}
                saturation = dusk and world.dusk_saturation or world.saturation or saturation
                brightness = dusk and world.dusk_brightness or world.brightness or brightness
            elseif not is_ui and dusk and row.dusk_tint then
                colour = shiny and row.dusk_shiny_tint or row.dusk_tint
                add = shiny and row.dusk_shiny_add or row.dusk_add
            end
            for _,symbol in ipairs(skin) do
                anim:SetSymbolMultColour(symbol,unpack(colour or white))
                if anim.SetSymbolSaturation then anim:SetSymbolSaturation(symbol,saturation) end
                if anim.SetSymbolBrightness then anim:SetSymbolBrightness(symbol,brightness) end
                if anim.SetSymbolAddColour then anim:SetSymbolAddColour(symbol,unpack(add)) end
            end
            for _,symbol in ipairs({"swap_hat","pig_belt","swap_object"}) do
                anim:SetSymbolMultColour(symbol,1,1,1,1)
                if anim.SetSymbolAddColour then anim:SetSymbolAddColour(symbol,0,0,0,0) end
                if anim.SetSymbolSaturation then anim:SetSymbolSaturation(symbol,1) end
                if anim.SetSymbolBrightness then anim:SetSymbolBrightness(symbol,1) end
            end
        elseif id == "bee" then
            anim:SetSymbolMultColour("inner wing",unpack(wings[key] or white))
            anim:SetSymbolMultColour("body",unpack(shiny and porcelain or white))
        else
            local leader = row.pack == "pc_hound_leaders"
            if leader then anim:SetSymbolMultColour("hound_maw",.42,.52,.53,1) end
            for _,symbol in ipairs(fur) do
                -- Avoid tinting gear embedded in a mixed symbol.
                local mixed = row.parts[symbol] and symbol ~= "hound_lowerjaw"
                if leader then mixed = symbol == "hound_upperjaw" end
                local colour = shiny and not mixed and tint or white
                anim:SetSymbolMultColour(symbol,unpack(colour))
            end
        end
    end
    return row
end

return M
