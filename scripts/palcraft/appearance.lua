local M = {}
local native = require("palcraft/native_rig")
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
        "pc_hound_alpha_skin", "pc_firehound_chef_skin", "pc_icehound_warden_skin",
        "pc_hound_flame_wolf_skin", "pc_hound_shadow_hound_skin", "pc_hound_lunar_wolf_skin",
        "pc_firehound_ash_hound_skin", "pc_icehound_frost_fang_skin", "pc_frostfirehound_dual_temperature_keeper_skin" } }
function M.IsHound(value)
    local id = type(value) == "string" and value or value and value.pal_species and value.pal_species.id
    return M.Hound.builds[id] ~= nil
end

function M.Tail(inst, present)
    if not inst.AnimState or inst.pal_species.id ~= "grassgekko" then return end
    if present then inst.AnimState:Show("tail") else inst.AnimState:Hide("tail") end
end

-- A rift's synthetic ID is not necessarily an illustrated form. Retain the
-- prior branch in that case, including old records carrying it under career.
function M.VisualForm(def, state)
    if not def or not state or state.everstone or
        (state.stage ~= "evolved" and state.stage ~= "ascended") then return end
    local forms = def.forms or {}
    local prior = state.ascended_from or state.career and state.career.ascended_from
    local inherited
    for _, form in ipairs(forms) do
        if form.id == state.form then return form.id end
        if state.stage == "ascended" and form.id == prior then inherited = form.id end
    end
    return inherited or forms[1] and forms[1].id
end

function M.HoundStyle(id, state)
    state = state or {}
    local form = M.VisualForm(require("palcraft/species").Get(id), state)
    local skin = primary[id] and primary[id][form] or form
    return state.shiny and M.Shiny[id] or white,
        "pc_" .. id .. (skin and "_" .. skin or "") .. "_skin"
end

function M.Override(anim, previous, skin, rebind)
    if previous == skin and not rebind then return end
    if previous then anim:ClearOverrideBuild(previous) end
    if skin then anim:AddOverrideBuild(skin) end
end

function M.HoundBank(inst)
    local anim, id = inst.AnimState, inst.pal_species.id
    local build = M.Hound.builds[id]
    local changed = inst._pc_hound_build ~= build or anim.GetBuild and anim:GetBuild() ~= build
    local tint, override = M.HoundStyle(id, inst._pc_appearance)
    if changed then anim:SetBuild(build) end
    M.Override(anim, inst._pc_native_skin, override, changed)
    if changed then anim:SetBankAndPlayAnimation(M.Hound.bank, "idle", true) end
    inst._pc_hound_build = build
    inst.Transform:SetFourFaced()
    anim:SetScale(M.Hound.scale, M.Hound.scale)
    inst._pc_native_skin = override
    anim:SetMultColour(unpack(tint))
end

function M.BeefaloStyle(state)
    state = state or {}
    local form = M.VisualForm(require("palcraft/species").Get("beefalo"), state)
    local skin = form == "iron_horn_guard" and "pc_beefalo_iron_skin"
        or form and "pc_beefalo_caravan_skin" or "pc_beefalo_skin"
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
    local remote = inst._pc_charge_net and TheWorld and not TheWorld.ismastersim
    if remote then
        signature = inst._pc_charge_net:value() and M.BeefaloSignatureBuild(state) or nil
    end
    if signature and signature ~= M.BeefaloSignatureBuild(state) then signature = nil end
    local bank, build = signature or M.Beefalo.bank, signature or M.Beefalo.build
    local changed = inst._pc_beefalo_bank ~= bank or inst._pc_beefalo_build ~= build
        or not remote and anim.GetBuild and anim:GetBuild() ~= build
    local body, skin, horns = M.BeefaloStyle(state)
    local override = not signature and skin or nil
    if changed and not remote then anim:SetBuild(build) end
    M.Override(anim, inst._pc_native_skin, override, changed)
    if changed and not remote then
        anim:SetBankAndPlayAnimation(bank, signature and "sig_charge" or "idle_loop", signature == nil)
        if inst._pc_charge_net then inst._pc_charge_net:set(signature ~= nil) end
    end
    inst._pc_beefalo_bank, inst._pc_beefalo_build, inst._pc_beefalo_signature = bank, build, signature
    M.BeefaloFacing(inst, signature ~= nil)
    inst._pc_native_skin = override
    if signature then
        anim:SetMultColour(unpack(M.BeefaloSignatureTint(state)))
    else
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
    if TheWorld.ismastersim then
        local function interrupt()
            if not inst._pc_beefalo_signature then return end
            M.BeefaloBank(inst)
            inst.AnimState:PlayAnimation("idle_loop", true)
        end
        for _, event in ipairs({ "entitysleep", "enterlimbo", "death", "freeze", "gotosleep", "onremove" }) do
            inst:ListenForEvent(event, interrupt)
        end
    end
end
-- World and UI must agree even for old saves with a missing or obsolete form.
function M.Resolve(def, state)
    state = state or {}
    local id = def.id
    local form = M.VisualForm(def, state)
    local old = id == "beefalo" and M.Beefalo.build or M.Hound.builds[id]
    local rig = native.Data[id]
    local painted = "pc_buddy_"..id
    local suffix = primary[id] and id.."_base" or id == "frostfirehound" and "frostfire_hound" or id
    local key = "pet_"..suffix
    local tint = state.shiny and (id=="beefalo" and beefalo_shiny or M.Shiny[id]) or white
    local build = old or rig and rig.skin
    if form then
        local alias = primary[id] and primary[id][form]
        key = alias and "pet_"..id.."_"..alias or "pet_evo_"..id.."_"..form
        painted = painted.."_"..form
        build = rig and rig.forms and rig.forms[form] or build
    elseif state.shiny and not old then
        painted, key, tint = painted.."_shiny", "pet_"..id.."_shiny", white
        build = rig and rig.shiny or painted
    end
    return build or painted, key, tint, painted
end
local glow = { shadow = { .12, .05, .16, 0 }, lunar = { .05, .12, .17, 0 } }
function M.Apply(inst, state)
    local def, anim = inst.pal_species, inst.AnimState
    local scale = state.scale or (state.everstone and (state.visual_stage == "cub" and .72 or 1)) or M.Scales[state.stage] or 1
    local build, _, body, painted = M.Resolve(def, state)
    local previous = inst._pc_appearance
    local gear = state.gear or inst._pal_gear and inst._pal_gear:value() or ""
    local mem = inst.sg and inst.sg.statemem
    if previous and mem and mem.cancel_motion and (previous.build ~= build
        or previous.painted ~= painted or previous.gear ~= gear or previous.skin ~= body) then
        mem.cancel_motion(inst)
    end
    inst.Transform:SetScale(scale, scale, scale)
    local tint = glow[state.rift_affinity or state.faction]
    if state.heated and def.id == "saladmander" then
        tint = { .24, .065, .025, 0 }
    end
    local components = inst.components or {}
    if components.colouradder then
        if tint then components.colouradder:PushColour("pc_affinity", unpack(tint))
        else components.colouradder:PopColour("pc_affinity") end
    elseif not components.colouraddersync then
        anim:SetAddColour(unpack(tint or { 0, 0, 0, 0 }))
    end
    anim:SetLightOverride(tint and .18 or 0)
    inst._pc_appearance = { build = build, painted = painted, gear = gear, stage = state.stage, form = state.form,
        ascended_from = state.ascended_from or state.career and state.career.ascended_from,
        scale = scale, everstone = state.everstone,
        shiny = state.shiny, skin = body, faction = state.rift_affinity or state.faction }
    if def.id == "beefalo" then
        M.BeefaloBank(inst, inst._pc_beefalo_signature)
    elseif M.IsHound(def.id) then M.HoundBank(inst)
    elseif native.Data[def.id] then native.Refresh(inst)
    else native.Painted(inst, painted, body) end
    return build
end
return M
