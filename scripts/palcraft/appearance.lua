local M = {}
local skins = require("palcraft/motion_skin")
local primary = {
    pigman = { forest_foreman = "foreman" }, beefalo = { caravan_leader = "caravan" },
    hound = { pack_leader = "alpha" }, firehound = { hearth_chef = "chef" },
    icehound = { frost_inspector = "warden" }, bee = { holy_honey_healer = "medic" },
}
M.Scales = { cub = .72, stage1 = 1, morphed = 1.05, evolved = 1.12, ascended = 1.15 }
M.Shiny = {
    pigman = { .51, .78, .71 }, beefalo = { .59, .70, .84 }, hound = { .78, .65, .83 },
    firehound = { .84, .70, .48 }, icehound = { .71, .65, .84 }, bee = { .83, .58, .51 },
    rabbit = { .80, .67, .55 }, grassgekko = { .70, .78, .48 }, otter = { .59, .78, .82 },
    penguin = { .72, .59, .81 }, rocky = { .58, .76, .72 }, rook = { .79, .68, .52 },
    spider_warrior = { .72, .55, .77 }, tallbird = { .78, .64, .50 }, leif = { .79, .60, .48 },
    lavae = { .78, .65, .48 }, frostfirehound = { .67, .75, .83 }, bunnyman = { .61, .76, .68 },
    mole = { .73, .63, .79 }, crow = { .65, .70, .81 }, butterfly = { .82, .60, .64 },
    lightninggoat = { .61, .77, .82 }, catcoon = { .77, .58, .50 }, moonmoth = { .80, .73, .53 },
    saladmander = { .70, .61, .82 }, shadow_monkey = { .57, .73, .79 }, cave_bat = { .79, .60, .69 },
}
for _, palette in pairs(M.Shiny) do palette[4] = 1 end
local white = { 1, 1, 1, 1 }
M.Beefalo = { bank = "beefalo", build = "beefalo_build", scale = .60,
    -- Composited opaque heights: native idle 611px, charge entry 455/489px.
    signature_scale = .60 * 611 / 455, caravan_signature_scale = .60 * 611 / 489 }
local beefalo_shiny = { .78, .85, 1, 1 }
M.Beefalo.skins = { "pc_beefalo_skin", "pc_beefalo_caravan_skin", "pc_beefalo_iron_skin" }
M.Hound = { bank = "hound", scale = .86,
    builds = { hound = "hound", firehound = "hound_red", icehound = "hound_ice", frostfirehound = "hound" },
    skins = { "pc_hound_skin", "pc_firehound_skin", "pc_icehound_skin", "pc_frostfirehound_skin",
        "pc_hound_alpha_skin", "pc_firehound_chef_skin", "pc_icehound_warden_skin" } }
M.NativeAssets = { "beefalo_basic", "beefalo_actions", "beefalo_build", "hound_basic", "hound", "hound_red", "hound_ice" }
for _, group in ipairs({ M.Beefalo.skins, M.Hound.skins }) do
    for _, name in ipairs(group) do M.NativeAssets[#M.NativeAssets+1] = name end
end

function M.IsHound(value)
    local id = type(value) == "string" and value or value.pal_species and value.pal_species.id
    return M.Hound.builds[id] ~= nil
end

function M.HoundStyle(id, state)
    state = state or {}
    local advanced = not state.everstone and (state.stage == "evolved" or state.stage == "ascended")
    local accent = { hound = "alpha", firehound = "chef", icehound = "warden" }
    local first = { hound = "pack_leader", firehound = "hearth_chef", icehound = "frost_inspector" }
    local skin = advanced and (not state.form or state.form == "" or state.form == first[id]) and accent[id]
    return state.shiny and M.Shiny[id] or white,
        "pc_" .. id .. (skin and "_" .. skin or "") .. "_skin"
end

function M.HoundBank(inst)
    local anim, id = inst.AnimState, inst.pal_species.id
    local build = M.Hound.builds[id]
    local changed = inst._pc_hound_build ~= build or anim.GetBuild and anim:GetBuild() ~= build
    if changed then
        anim:SetBuild(build)
        anim:SetBankAndPlayAnimation(M.Hound.bank, "idle", true)
    end
    inst._pc_hound_build = build
    inst.Transform:SetFourFaced()
    anim:SetScale(M.Hound.scale, M.Hound.scale)
    local tint, override = M.HoundStyle(id, inst._pc_appearance)
    for _, skin in ipairs(M.Hound.skins) do anim:ClearOverrideBuild(skin) end
    anim:AddOverrideBuild(override)
    inst._pc_native_skin = override
    anim:SetMultColour(unpack(tint))
end

function M.BindHound(inst)
    M.HoundBank(inst)
end

function M.BeefaloStyle(state)
    local advanced = not state.everstone and (state.stage == "evolved" or state.stage == "ascended")
    local iron = advanced and state.form == "iron_horn_guard"
    local skin = iron and "pc_beefalo_iron_skin" or advanced and "pc_beefalo_caravan_skin" or "pc_beefalo_skin"
    return state.shiny and beefalo_shiny or white, skin, white
end

function M.BeefaloSignatureBuild(state)
    local _, skin = M.BeefaloStyle(state or {})
    if skin == "pc_beefalo_iron_skin" then return nil end
    return skin == "pc_beefalo_caravan_skin" and "pc_buddy_beefalo_caravan_leader" or "pc_buddy_beefalo"
end

function M.BeefaloSignature(inst)
    return M.BeefaloSignatureBuild(inst._pc_appearance)
end

function M.BeefaloSignatureTint(state)
    return state.shiny and beefalo_shiny or white
end

function M.BeefaloFacing(inst, signature)
    if signature then inst.Transform:SetTwoFaced() else inst.Transform:SetSixFaced() end
    -- Sprite-only scaling keeps collision, reach and replicated growth stable.
    local build = inst._pc_beefalo_signature or inst.AnimState.GetBuild and inst.AnimState:GetBuild()
    local scale = signature and (build == "pc_buddy_beefalo_caravan_leader"
        and M.Beefalo.caravan_signature_scale or M.Beefalo.signature_scale) or M.Beefalo.scale
    inst.AnimState:SetScale(scale, scale)
end

function M.BeefaloBank(inst, signature)
    local anim, state = inst.AnimState, inst._pc_appearance or {}
    local bank, build = signature or M.Beefalo.bank, signature or M.Beefalo.build
    local changed = inst._pc_beefalo_bank ~= bank or inst._pc_beefalo_build ~= build
        or anim.GetBuild and anim:GetBuild() ~= build
    if changed then
        anim:SetBuild(build)
        anim:SetBankAndPlayAnimation(bank, signature and "sig_charge" or "idle_loop", signature == nil)
    end
    inst._pc_beefalo_bank, inst._pc_beefalo_build, inst._pc_beefalo_signature = bank, build, signature
    M.BeefaloFacing(inst, signature ~= nil)
    local body, skin, horns = M.BeefaloStyle(state)
    for _, name in ipairs(M.Beefalo.skins) do anim:ClearOverrideBuild(name) end
    if signature then
        inst._pc_native_skin = nil
        anim:SetMultColour(unpack(M.BeefaloSignatureTint(state)))
    else
        anim:AddOverrideBuild(skin)
        inst._pc_native_skin = skin
        anim:SetMultColour(unpack(body))
        anim:SetSymbolMultColour("beefalo_antler", unpack(horns))
        if changed then anim:Hide("HEAT") end
    end
    if changed then
        if inst.RefreshPalGear then inst:RefreshPalGear(true) end
        if inst.components and inst.components.pal_worker then
            require("palcraft/motion_slots").RefreshCargo(inst, true)
        end
    end
end

function M.BindBeefalo(inst)
    if not TheWorld.ismastersim then
        -- Facing mode is local to Transform; clients observe the replicated clip.
        -- Do not write a client bank over the server's in-flight signature.
        local previous
        inst:DoPeriodicTask(FRAMES, function()
            local signature = inst.AnimState:IsCurrentAnimation("sig_charge")
            if signature ~= previous then M.BeefaloFacing(inst, signature) previous = signature end
        end)
    else
        local function interrupt()
            if not inst._pc_beefalo_signature then return end
            M.BeefaloBank(inst)
            inst.AnimState:PlayAnimation("idle_loop", true)
        end
        for _, event in ipairs({ "entitysleep", "death", "freeze", "gotosleep", "onremove" }) do
            inst:ListenForEvent(event, interrupt)
        end
    end
end
-- World and UI must agree even for old saves with a missing or obsolete form.
function M.Resolve(def, state)
    state = state or {}
    local id = def.id
    local native = id == "beefalo" and M.Beefalo.build or M.Hound.builds[id]
    local build = native or "pc_buddy_" .. id
    local first = def.forms and def.forms[1]
    local advanced = not state.everstone and (state.stage == "evolved" or state.stage == "ascended")
    if not advanced or not first then
        local base = primary[id] and id .. "_base" or id == "frostfirehound" and "frostfire_hound" or id
        return build, "pet_" .. base, state.shiny and M.Shiny[id] or white
    end
    if state.shiny then return native or build .. "_shiny", "pet_" .. id .. "_shiny", white end
    local form = first.id
    for _, candidate in ipairs(def.forms) do
        if candidate.id == state.form then form = candidate.id break end
    end
    local alias = primary[id] and primary[id][form]
    local key = alias and "pet_" .. id .. "_" .. alias or "pet_evo_" .. id .. "_" .. form
    return native or build .. "_" .. form, key, white
end
local glow = { shadow = { .12, .05, .16, 0 }, lunar = { .05, .12, .17, 0 } }
function M.ButterflyScale(state)
    -- Mean ink widths in the vanilla flight_cycle and the three packed idle clips.
    local advanced = not state.everstone and (state.stage == "evolved" or state.stage == "ascended")
    local width = advanced and (state.shiny and 75.6 or 74.7) or 79
    return 120 * (advanced and 3.5 or 3) / width
end
function M.Apply(inst, state)
    local def, anim = inst.pal_species, inst.AnimState
    local scale = state.scale or (state.everstone and (state.visual_stage == "cub" and .72 or 1)) or M.Scales[state.stage] or 1
    inst.Transform:SetScale(scale, scale, scale)
    local build, _, body = M.Resolve(def, state)
    local native = def.id == "beefalo" or M.IsHound(def.id)
    if not native and (not inst._pc_appearance or inst._pc_appearance.build ~= build) then
        anim:SetBank(build)
        anim:SetBuild(build)
    end
    if def.id == "butterfly" and anim.SetScale then
        -- Cancel growth on the sprite only. Physics, reach and the byte-sized
        -- replicated transform keep their existing scales.
        local sprite = M.ButterflyScale(state) / scale
        anim:SetScale(sprite, sprite)
    end
    local palette = M.Shiny[def.id]
    -- Each limb is a separate BILD symbol. Rebind only on palette transitions;
    -- a white bank already starts neutral and attachments keep their own colours.
    local old = inst._pc_appearance and inst._pc_appearance.skin
    if not native and old ~= body then
        if not old and body == white then
            anim:SetSymbolMultColour("body", unpack(white))
        else
            for _, symbol in ipairs(skins[def.id] or { "body" }) do
                anim:SetSymbolMultColour(symbol, unpack(body))
            end
        end
    end
    local tint = glow[state.rift_affinity or state.faction]
    if state.heated and def.id == "saladmander" then
        tint = { .24, .065, .025, 0 }
    end
    anim:SetAddColour(unpack(tint or { 0, 0, 0, 0 }))
    anim:SetLightOverride(tint and .18 or 0)
    inst._pc_appearance = { build = build, stage = state.stage, form = state.form, scale = scale, everstone = state.everstone,
        shiny = state.shiny,
        shiny_tier = 1, skin = body, palette = state.shiny and palette or nil, faction = state.rift_affinity or state.faction }
    if def.id == "beefalo" then
        if not TheWorld or TheWorld.ismastersim then
            M.BeefaloBank(inst, inst._pc_beefalo_signature)
        elseif not anim:IsCurrentAnimation("sig_charge") then
            M.BeefaloBank(inst)
        end
    elseif M.IsHound(def.id) then M.HoundBank(inst) end
    return build
end
return M
