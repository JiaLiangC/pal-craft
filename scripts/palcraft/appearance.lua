local M = {}
local core = { pigman = true, beefalo = true, hound = true, firehound = true, icehound = true, bee = true }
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
local accents = { fire = { .84, .60, .48, 1 }, ice = { .59, .75, .84, 1 }, thunder = { .84, .76, .50, 1 },
    lunar = { .63, .77, .84, 1 }, shadow = { .73, .55, .79, 1 },
    guard = { .69, .72, .80, 1 }, chop = { .61, .77, .64, 1 }, haul = { .80, .70, .55, 1 },
    mine = { .71, .69, .62, 1 }, kindle = { .82, .63, .48, 1 }, smelt = { .80, .60, .51, 1 },
    apiary = { .82, .74, .50, 1 }, tend = { .60, .76, .68, 1 }, gather = { .74, .78, .58, 1 } }
local function bodyTint(def, state)
    local accent
    if not state.everstone and (state.stage == "evolved" or state.stage == "ascended") then
        for _, form in ipairs(def.forms) do
            if form.id == state.form then accent = accents[form.faction] or accents[form.element] or accents[form.role] break end
        end
    end
    local palette = state.shiny and M.Shiny[def.id]
    if palette and accent then return { palette[1] * .75 + accent[1] * .25, palette[2] * .75 + accent[2] * .25, palette[3] * .75 + accent[3] * .25, 1 } end
    return palette or accent or white
end
local glow = { shadow = { .12, .05, .16, 0 }, lunar = { .05, .12, .17, 0 } }
function M.Apply(inst, state)
    local def, anim = inst.pal_species, inst.AnimState
    local scale = state.scale or (state.everstone and (state.visual_stage == "cub" and .72 or 1)) or M.Scales[state.stage] or 1
    inst.Transform:SetScale(scale, scale, scale)
    local advanced = not state.everstone and (state.stage == "evolved" or state.stage == "ascended")
    local suffix = core[def.id] and advanced and (state.shiny and "_shiny" or "_evolved") or ""
    local build = "pc_buddy_" .. def.id .. suffix
    if not inst._pc_appearance or inst._pc_appearance.build ~= build then
        anim:SetBank(build)
        anim:SetBuild(build)
    end
    local palette = M.Shiny[def.id]
    anim:SetSymbolMultColour("body", unpack(bodyTint(def, state)))
    local tint = glow[state.rift_affinity or state.faction]
    if state.heated and def.id == "saladmander" then
        tint = { .24, .065, .025, 0 }
    end
    anim:SetAddColour(unpack(tint or { 0, 0, 0, 0 }))
    anim:SetLightOverride(tint and .18 or 0)
    inst._pc_appearance = { build = build, stage = state.stage, form = state.form, scale = scale,
        shiny_tier = core[def.id] and 1 or 2, palette = state.shiny and palette or nil, faction = state.rift_affinity or state.faction }
end
return M
