local M = {}
local core = { pigman = true, beefalo = true, hound = true, firehound = true, icehound = true, bee = true }
M.Scales = { cub = .72, stage1 = 1, morphed = 1.05, evolved = 1.12, ascended = 1.15 }
-- Per-species muted palettes. Native builds keep their articulated symbols;
-- portrait builds are used only by the small evolution marker.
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
local bodies = {
    pigman = { "pig_torso", "pig_body", "body" }, beefalo = { "beefalo_body", "body" },
    hound = { "hound_body", "body" }, firehound = { "hound_body", "body" }, icehound = { "hound_body", "body" },
    frostfirehound = { "hound_body", "body" }, bunnyman = { "manrabbit_torso", "body" },
    leif = { "trunk", "body" }, butterfly = { "butterfly_body", "wing" }, moonmoth = { "butterfly_body", "wing" },
    shadow_monkey = { "kiki_torso", "body" },
}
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
local function marker(inst, state)
    local evolved = state.stage == "evolved" or state.stage == "ascended"
    local def, old = inst.pal_species, inst._pc_evolution_mark
    if not evolved or state.everstone then if old then old:Remove() inst._pc_evolution_mark = nil end return end
    local suffix = core[def.id] and (state.shiny and "_shiny" or "_evolved") or ""
    local build = "pc_buddy_" .. def.id .. suffix
    local mark = old
    if not mark then
        mark = CreateEntity() mark.entity:AddTransform() mark.entity:AddAnimState()
        mark:AddTag("FX") mark:AddTag("NOCLICK") mark.persists = false
        inst:AddChild(mark) inst._pc_evolution_mark = mark
    end
    mark.AnimState:SetBank(build) mark.AnimState:SetBuild(build) mark.AnimState:PlayAnimation("idle", true)
    local form_index = 1
    for i, form in ipairs(def.forms) do if form.id == state.form then form_index = i break end end
    local height = def.mark_height or 2
    local size = state.stage == "ascended" and .18 or .14
    mark.Transform:SetScale(size, size, size)
    mark.Transform:SetPosition((form_index - 1) * .09, height * .6, 0)
    mark.Transform:SetRotation((form_index - 1) * 12)
    mark.AnimState:SetFinalOffset(5)
    local tint = glow[state.rift_affinity or state.faction]
    mark.AnimState:SetMultColour(unpack(state.shiny and M.Shiny[def.id] or white))
    mark.AnimState:SetAddColour(unpack(tint or { 0, 0, 0, 0 }))
    mark._pal_form, mark._pal_build = state.form, build
end
function M.Apply(inst, state)
    local def, anim = inst.pal_species, inst.AnimState
    local scale = state.scale or (state.everstone and (state.visual_stage == "cub" and .72 or 1)) or M.Scales[state.stage] or 1
    inst.Transform:SetScale(scale, scale, scale)
    anim:SetBuild(state.heated and def.hot_build or def.build)
    anim:SetMultColour(unpack(def.tint or white))
    local palette = M.Shiny[def.id]
    local tint_body = bodyTint(def, state)
    local applied = false
    for _, symbol in ipairs(bodies[def.id] or { "body", "torso" }) do
        if anim:BuildHasSymbol(symbol) then
            anim:SetSymbolMultColour(symbol, unpack(tint_body))
            applied = true
        end
    end
    if not applied then anim:SetMultColour(unpack(tint_body)) end
    local tint = glow[state.rift_affinity or state.faction]
    anim:SetAddColour(unpack(tint or { 0, 0, 0, 0 }))
    anim:SetLightOverride(tint and .18 or 0)
    if TheNet and not TheNet:IsDedicated() then marker(inst, state) end
    inst._pc_appearance = { stage = state.stage, form = state.form, scale = scale,
        shiny_tier = core[def.id] and 1 or 2, palette = state.shiny and palette or nil, faction = state.rift_affinity or state.faction }
end
return M
