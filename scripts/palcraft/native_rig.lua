-- One animated entity, two mutually exclusive presentations. A native rig
-- uses the game's ANIM and our build-only skin; special moves use the original
-- two-facing whole-body bank and never carry a native override into it.
local catalog = require("palcraft/native_catalog")
local M = { Data = catalog, Assets = {} }
local white = { 1, 1, 1, 1 }

-- Exact idle heights of the painted bodies; shared with the UI preview.
M.PaintHeight = {
    bee = 108.25, beefalo = 680.5, bunnyman = 287.5, butterfly = 89.625,
    catcoon = 144.125, cave_bat = 109.125, crow = 112.5, firehound = 387.867004,
    frostfirehound = 387.867004, grassgekko = 87.625, hound = 387.867004, icehound = 387.867004,
    lavae = 84.75, leif = 488, lightninggoat = 294.125, mole = 46.875, moonmoth = 97.25,
    otter = 159.625, penguin = 203.375, pigman = 280.375, rabbit = 120, rocky = 334.5,
    rook = 364.875, saladmander = 181.625, shadow_monkey = 197.5,
    spider_warrior = 139.375, tallbird = 299.375,
}

local loaded = {}
local function include(name)
    if name and not loaded[name] then
        loaded[name] = true
        M.Assets[#M.Assets+1] = name
    end
end
for _, rig in pairs(catalog) do
    for _, name in ipairs(rig.assets) do include(name) end
    include(rig.skin)
    include(rig.shiny)
    for _, name in pairs(rig.forms or {}) do include(name) end
end
table.sort(M.Assets)

function M.Facing(transform, count)
    if count == 6 then transform:SetSixFaced()
    elseif count == 4 then transform:SetFourFaced()
    else transform:SetTwoFaced() end
end

function M.Layers(anim, rig, painted)
    for _, layer in ipairs(rig.hide or {}) do
        if painted then anim:Show(layer) else anim:Hide(layer) end
    end
end

function M.Clip(id, action)
    local rig = catalog[id]
    if not rig or not action then return end
    -- A native pickup or bare-handed attack is not a woodcutter's stroke.
    if id == "pigman" and (action == "chop" or action == "work") then return end
    if action == "cast" or action == "guard" or action:sub(1,4) == "sig_" then return end
    return rig.clips[action]
end

function M.Switch(inst, painted, clip, spawn)
    local id, anim = inst.pal_species.id, inst.AnimState
    local rig, style = catalog[id], inst._pc_appearance or {}
    local build = painted and (style.painted or "pc_buddy_"..id) or style.build or rig.skin
    local bank = painted and build or rig.bank
    local tint = style.skin or white
    local changed = inst._pc_rig_bank ~= bank
    local rebuilt = changed or inst._pc_rig_build ~= build
    local master = not TheWorld or TheWorld.ismastersim
    if rebuilt then
        if master and inst._pc_expression and inst._pc_painted then
            -- Release eyelid overrides on their own build before changing it.
            require("palcraft/motion_expressions").Reset(inst)
        end
        -- Bank, build and playback replicate from the server. Never restart
        -- a remote actor in the middle of a signature on a gear-dirty event.
        if spawn or master then
            if changed and painted then M.Layers(anim,rig,true) end
            anim:SetBuild(build)
            if changed then
                local idle = painted and "idle" or rig.clips.idle.name
                anim:SetBankAndPlayAnimation(bank, clip or idle, not clip or clip == idle)
            end
            if not painted then M.Layers(anim,rig,false) end
        end
        inst._pc_rig_bank, inst._pc_rig_build = bank, build
        inst._pc_painted = painted
        inst._pc_native_skin = not painted and build or nil
        M.Facing(inst.Transform, painted and 2 or rig.facings)
        local scale = painted and rig.height * rig.scale / M.PaintHeight[id] or rig.scale
        anim:SetScale(scale, scale)
        if changed and master and inst._pc_painted_net then inst._pc_painted_net:set(painted) end
        if inst.RefreshPalGear then inst:RefreshPalGear(true) end
    end
    if rebuilt or tint ~= inst._pc_rig_tint then
        inst._pc_rig_tint = tint
        anim:SetMultColour(unpack(painted and white or tint))
        if anim.SetSymbolMultColour then anim:SetSymbolMultColour("body", unpack(painted and tint or white)) end
    end
end

function M.Refresh(inst)
    local painted = inst._pc_painted
    if TheWorld and not TheWorld.ismastersim and inst._pc_painted_net then
        painted = inst._pc_painted_net:value()
    end
    M.Switch(inst, painted == true)
end

local function currentState(inst)
    return inst.sg and inst.sg.currentstate and inst.sg.currentstate.name
end

function M.Restore(inst, action)
    inst._pc_ritual_pose = nil
    if not inst._pc_painted then return end
    local state = currentState(inst)
    -- Never revive a corpse into idle. A species without native sleep poses
    -- also keeps its correct painted rest while asleep or entering limbo.
    if state == "death" or inst._pc_rig_action == "death" then return end
    local clips = catalog[inst.pal_species.id].clips
    if not action and (state=="sleep" or state=="sleeping" or state=="pal_resting")
        and not clips.sleep_loop then return end
    local clip = action and clips[action]
    inst._pc_rig_action = clip and action or "idle"
    M.Switch(inst, false, clip and clip.name)
end

function M.Bind(inst)
    if not catalog[inst.pal_species.id] then return end
    -- The evolution scene owns the particles and reveal clock. Reuse the
    -- painted stand on either side of the reveal, without interrupting jobs.
    inst:ListenForEvent("pal_evolution_started", function()
        local state = inst.sg and inst.sg.currentstate
        if inst._pc_evolution and state and state.name == "idle" then
            inst._pc_ritual_pose = true
            M.Switch(inst, true, "idle")
        end
    end)
    inst:ListenForEvent("pal_evolution_finished", function()
        if inst._pc_ritual_pose then
            inst._pc_ritual_pose = nil
            M.Restore(inst)
        end
    end)
    for _, event in ipairs({"entitysleep","enterlimbo","onremove"}) do
        inst:ListenForEvent(event, function() M.Restore(inst) end)
    end
    -- Depending on event order the state graph may already have selected its
    -- destination. Only replace a still-active temporary pose, never replay it.
    for event, action in pairs({death="death",freeze="frozen",gotosleep="sleep_pre"}) do
        local nextAction = action
        inst:ListenForEvent(event, function()
            if inst._pc_painted and inst._pc_rig_action ~= nextAction
                and catalog[inst.pal_species.id].clips[nextAction] then
                M.Restore(inst,nextAction)
            end
        end)
    end
end

return M
