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
-- World and UI must agree even for old saves with a missing or obsolete form.
function M.Resolve(def, state)
    state = state or {}
    local id = def.id
    local build = "pc_buddy_" .. id
    local first = def.forms and def.forms[1]
    local advanced = not state.everstone and (state.stage == "evolved" or state.stage == "ascended")
    if not advanced or not first then
        local base = primary[id] and id .. "_base" or id == "frostfirehound" and "frostfire_hound" or id
        return build, "pet_" .. base, state.shiny and M.Shiny[id] or white
    end
    if state.shiny then return build .. "_shiny", "pet_" .. id .. "_shiny", white end
    local form = first.id
    for _, candidate in ipairs(def.forms) do
        if candidate.id == state.form then form = candidate.id break end
    end
    local alias = primary[id] and primary[id][form]
    local key = alias and "pet_" .. id .. "_" .. alias or "pet_evo_" .. id .. "_" .. form
    return build .. "_" .. form, key, white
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
    if not inst._pc_appearance or inst._pc_appearance.build ~= build then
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
    if old ~= body then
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
    inst._pc_appearance = { build = build, stage = state.stage, form = state.form, scale = scale,
        shiny_tier = 1, skin = body, palette = state.shiny and palette or nil, faction = state.rift_affinity or state.faction }
    return build
end
return M
