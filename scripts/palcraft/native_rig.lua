-- One animated entity, two mutually exclusive presentations. A native rig
-- uses the game's ANIM and our build-only skin; special moves use the original
-- two-facing whole-body bank and never carry a native override into it.
local bank = require("palcraft/motion_bank")
local outfit = require("palcraft/companion_outfit")
local catalog = bank.Rigs
local M = { Data = catalog }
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

-- Insert playback stays in the same bank. Its short-lived facing mode cannot
-- be inferred from a painted-bank change, especially on a remote client.
function M.InsertFacing(inst, insert)
    if inst._pc_insert == insert then return end
    inst._pc_insert = insert
    local rig = catalog[inst.pal_species.id]
    M.Facing(inst.Transform, insert and insert.facings or rig.facings)
    if inst._pc_insert_net and (not TheWorld or TheWorld.ismastersim) then
        inst._pc_insert_net:set(insert ~= nil)
    end
end

-- Species outside the current native catalogue keep their shipped complete
-- bank/build pair. On a new skin keep the current action and its phase.
function M.Painted(inst, build, tint, spawn)
    local anim = inst.AnimState
    local old = inst._pc_rig_build
    if old ~= build then
        if spawn or not TheWorld or TheWorld.ismastersim then
            local name = inst._pc_rig_action or "idle"
            local frame = old and anim.GetCurrentAnimationFrame and anim.SetFrame
                and anim:IsCurrentAnimation(name) and anim:GetCurrentAnimationFrame()
            local loop = name == "idle" or name == "walk" or name == "run" or name == "sleep_loop"
            if inst._pc_expression then require("palcraft/motion_expressions").Reset(inst) end
            anim:SetBuild(build)
            anim:SetBankAndPlayAnimation(build, name, loop)
            if frame and frame > 0 then anim:SetFrame(frame) end
        end
        M.Facing(inst.Transform, 2)
        inst._pc_rig_bank, inst._pc_rig_build, inst._pc_painted = build, build, true
        inst._pc_native_skin = nil
    end
    if old ~= build or inst._pc_rig_tint ~= tint then
        inst._pc_rig_tint = tint
        if anim.SetSymbolMultColour then
            anim:SetMultColour(1, 1, 1, 1)
            anim:SetSymbolMultColour("body", unpack(tint or white))
        else
            anim:SetMultColour(unpack(tint or white))
        end
    end
end

function M.Switch(inst, painted, clip, spawn)
    local id, anim = inst.pal_species.id, inst.AnimState
    local rig, style = catalog[id], inst._pc_appearance or {}
    local build = painted and (style.painted or "pc_buddy_"..id) or style.build or rig.skin
    local bankName = painted and build or rig.bank
    local tint = style.skin or white
    local physical = painted and build or outfit.Base(id,build)
    local bankChanged = inst._pc_rig_bank ~= bankName
    local logicalChanged = inst._pc_rig_build ~= build
    local physicalChanged = inst._pc_rig_physical ~= physical
    local changed = bankChanged
    local rebuilt = bankChanged or logicalChanged or physicalChanged
    local master = not TheWorld or TheWorld.ismastersim
    local pigman = id == "pigman"
    local scale = rig.scale
    if rebuilt then
        if master and inst._pc_expression and inst._pc_painted then
            -- Release eyelid overrides on their own build before changing it.
            require("palcraft/motion_expressions").Reset(inst)
        end
        -- Bank, build and playback replicate from the server. Never restart
        -- a remote actor in the middle of a signature on a gear-dirty event.
        if changed and painted then
            M.Layers(anim,rig,true)
            outfit.Clear(anim,inst._pc_outfit)
            inst._pc_outfit = nil
        end
        if spawn or master then
            if physicalChanged then anim:SetBuild(physical) end
            if changed then
                local idle = painted and "idle" or bank.RigClip(id,"idle",build).name
                anim:SetBankAndPlayAnimation(bankName, clip or idle, not clip or clip == idle)
            elseif logicalChanged and pigman and not painted and not clip
                and (inst._pc_rig_build == "pc_pigman_moon_pig_skin" or build == "pc_pigman_moon_pig_skin") then
                local action = inst._pc_rig_action or "idle"
                local nextClip = bank.RigClip(id,action,build)
                if nextClip then
                    anim:SetBankAndPlayAnimation(rig.bank,nextClip.name,
                        action == "idle" or action == "walk" or action == "run" or action == "sleep_loop")
                end
            end
        end
        if not painted then M.Layers(anim,rig,false) end
        inst._pc_rig_bank, inst._pc_rig_build = bankName, build
        inst._pc_rig_physical = physical
        inst._pc_painted = painted
        inst._pc_native_skin = not painted and build or nil
        M.Facing(inst.Transform, (painted or inst._pc_insert) and 2 or rig.facings)
        local visibleScale = painted and rig.height * rig.scale / M.PaintHeight[id] or scale
        anim:SetScale(visibleScale, visibleScale)
        if changed and master and inst._pc_painted_net then inst._pc_painted_net:set(painted) end
        if inst.RefreshPalGear then inst:RefreshPalGear(true) end
    end
    if not painted and outfit.Base(id) then
        local phase = pigman and TheWorld and TheWorld.state and TheWorld.state.phase
        if rebuilt or inst._pc_outfit_shiny ~= style.shiny or pigman and inst._pc_pig_phase ~= phase then
            inst._pc_outfit = outfit.Apply(anim,id,build,style.shiny,inst._pc_outfit,rebuilt,tint)
            inst._pc_outfit_shiny = style.shiny
            if pigman then inst._pc_pig_phase = phase end
        end
    elseif rebuilt or tint ~= inst._pc_rig_tint then
        inst._pc_rig_tint = tint
        anim:SetMultColour(unpack(painted and white or tint))
        if anim.SetSymbolMultColour then anim:SetSymbolMultColour("body", unpack(painted and tint or white)) end
    end
    if pigman and not painted then
        -- These channels are local on remote clients; leave playback untouched.
        inst._pc_pig_hidden = outfit.PigHeadpiece(anim,clip,inst._pc_pig_hidden)
        local overlap = outfit.PigOverlap(anim,clip)
        if rebuilt or inst._pc_pig_overlap ~= overlap then
            inst._pc_pig_overlap = overlap
            outfit.PigDepth(anim,overlap)
        end
        if not inst._pc_pig_depth_task and inst.DoPeriodicTask and TheNet and not TheNet:IsDedicated() then
            inst._pc_pig_depth_task = inst:DoPeriodicTask(0,function()
                if inst._pc_painted then return end
                inst._pc_pig_hidden = outfit.PigHeadpiece(anim,nil,inst._pc_pig_hidden)
                local current = outfit.PigOverlap(anim)
                if current ~= inst._pc_pig_overlap then
                    inst._pc_pig_overlap = current
                    outfit.PigDepth(anim,current)
                end
            end)
        end
    end
end

function M.Refresh(inst)
    local painted = inst._pc_painted
    if TheWorld and not TheWorld.ismastersim and inst._pc_painted_net then
        painted = inst._pc_painted_net:value()
    end
    M.Switch(inst, painted == true)
    if TheWorld and not TheWorld.ismastersim and inst._pc_insert_net then
        local rig = catalog[inst.pal_species.id]
        inst._pc_insert = inst._pc_insert_net:value() and bank.Insert(inst.pal_species.id,inst._pc_rig_build,"chop") or nil
        M.Facing(inst.Transform, (painted or inst._pc_insert) and 2 or rig.facings)
    end
end

local function currentState(inst)
    return inst.sg and inst.sg.currentstate and inst.sg.currentstate.name
end

function M.Restore(inst, action)
    local rig = catalog[inst.pal_species.id]
    if not rig then return end
    if inst._pc_insert then
        M.InsertFacing(inst, nil)
        local clip = bank.RigClip(inst.pal_species.id,action or "idle",inst._pc_rig_build)
        inst._pc_rig_action = action or "idle"
        inst.AnimState:PlayAnimation(clip.name,not action or action == "idle")
    end
    if not inst._pc_painted then return end
    local state = currentState(inst)
    -- Never revive a corpse into idle. A species without native sleep poses
    -- also keeps its correct painted rest while asleep or entering limbo.
    if state == "death" or inst._pc_rig_action == "death" then return end
    local clips = catalog[inst.pal_species.id].clips
    if not action and (state=="sleep" or state=="sleeping" or state=="pal_resting")
        and not clips.sleep_loop then return end
    local clip = action and bank.RigClip(inst.pal_species.id,action,inst._pc_appearance and inst._pc_appearance.build)
    inst._pc_rig_action = clip and action or "idle"
    M.Switch(inst, false, clip and clip.name)
end

function M.Bind(inst)
    if not catalog[inst.pal_species.id] then return end
    for _, event in ipairs({"entitysleep","enterlimbo","onremove"}) do
        inst:ListenForEvent(event, function() M.Restore(inst) end)
    end
    -- Depending on event order the state graph may already have selected its
    -- destination. Only replace a still-active temporary pose, never replay it.
    for event, action in pairs({death="death",freeze="frozen",gotosleep="sleep_pre"}) do
        local nextAction = action
        inst:ListenForEvent(event, function()
            if (inst._pc_painted or inst._pc_insert) and inst._pc_rig_action ~= nextAction
                and catalog[inst.pal_species.id].clips[nextAction] then
                M.Restore(inst,nextAction)
            end
        end)
    end
end

return M
