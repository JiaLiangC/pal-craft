-- Presentation only: body cues plus independent native 40 FPS world FX.
local trees = require("palcraft/tree_response")
local M = {}
local layer = { windup = "slot_charge", impact = "slot_impact" }
local work = { chop = "chips", mine = "shards", tend = "mist", dig = "leaf", pick = "leaf",
    haul = "aura", fish = "splash" }
local elements = { fire = "ember", ice = "frost", lightning = "bolt", thunder = "bolt",
    electric = "bolt", rock = "shards", dark = "shadow" }

function M.Symbol(cue)
    if type(cue) ~= "table" then return end
    if not layer[cue.id] then return end
    if cue.skill then
        local skill = require("palcraft/pal_skills").Skills[cue.skill]
        if not skill then return end
        if skill.faction == "shadow" or skill.faction == "lunar" then return skill.faction end
        if skill.heal then return "heal" end
        if cue.id == "windup" then return "aura" end
        if cue.clip == "guard" then return "guard" end
        return elements[skill.element] or (skill.beam and "bolt") or "slash"
    end
    return work[cue.clip] or elements[cue.clip]
        or ((cue.clip == "nature" or cue.clip == "grass") and "leaf")
        or ((cue.clip == "shadow" or cue.clip == "lunar" or cue.clip == "heal") and cue.clip)
        or (cue.clip == "attack" and "slash" or nil)
end

local particles = { chop = "chips", mine = "shards", tend = "petal", dig = "petal", pick = "petal",
    fish = "splash", fire = "ember", ice = "frost", lightning = "shards", bolt = "shards",
    nature = "petal", grass = "petal", heal = "petal", rock = "shards", splash = "splash" }
local skin = { ember = "fire", frost = "ice", bolt = "bolt", shadow = "shadow", lunar = "lunar",
    heal = "heal", mist = "heal", leaf = "heal", grass = "heal", nature = "heal" }

-- Public tuple interface shared by runtime tests and asset-contract validation.
function M.Resolve(cue)
    if not M.Symbol(cue) then return {} end
    local skill = cue.skill and require("palcraft/pal_skills").Skills[cue.skill]
    local symbol = M.Symbol(cue)
    local kind = skill and (skill.faction or (skill.heal and "heal") or skill.element) or cue.clip
    local particle = particles[kind] or particles[symbol] or (skill and particles[skill.element])
    local result = {}
    if cue.id == "windup" then
        result[1] = (symbol == "shadow" or symbol == "lunar")
            and { bank = "pc_fx_burst", build = "pc_fx_burst_" .. symbol, clip = "burst" }
            or { bank = "pc_fx_scatter", build = "pc_fx_" .. (particle or "petal"), clip = "orbit_pre" }
        return result
    end
    local slash = (symbol == "slash") or (skill and skill.power and not skill.radius and not skill.beam
        and (kind == "shadow" or kind == "lunar")) or cue.clip == "attack"
    local bank = slash and "pc_fx_slash" or "pc_fx_burst"
    local reskin = slash and (kind == "shadow" or kind == "lunar") and kind or not slash and skin[symbol]
    result[1] = { bank = bank, build = bank .. (reskin and "_" .. reskin or ""), clip = "burst" }
    if particle then
        result[#result+1] = { bank = "pc_fx_scatter", build = "pc_fx_" .. particle,
            clip = cue.clip == "fish" and "fall" or cue.clip == "mine" and "burst2" or "burst1" }
    end
    return result
end

local function worldFX(inst, cue)
    if not TheWorld or not TheWorld.ismastersim or not SpawnPrefab or not inst.Transform
        or (inst.IsValid and not inst:IsValid()) or (inst.IsAsleep and inst:IsAsleep()) then return end
    local anchor = cue.id == "impact" and cue.target or inst
    if not anchor or not anchor.Transform or (anchor.IsValid and not anchor:IsValid()) then anchor = inst end
    local x, y, z = anchor.Transform:GetWorldPosition()
    if anchor == inst then
        local target = cue.target
        local tx, ty, tz
        if target and target.Transform and (not target.IsValid or target:IsValid()) then
            tx, ty, tz = target.Transform:GetWorldPosition()
        end
        local dx, dz = (tx or x+1)-x, (tz or z)-z
        local length = math.sqrt(dx*dx+dz*dz)
        if length > 0 then x, z = x+dx/length*.65, z+dz/length*.65 end
    end
    for _, selection in ipairs(M.Resolve(cue)) do
        local fx = SpawnPrefab("pc_skill_fx")
        if fx then
            if fx.SetFX and fx.Transform and fx:SetFX(selection.bank, selection.build, selection.clip) then
                fx.Transform:SetPosition(x, y, z)
            else
                fx:Remove()
            end
        end
    end
end

local function reset(inst)
    local old = inst._pc_motion_fx
    if old and inst.AnimState then
        inst.AnimState:ClearOverrideSymbol(old)
        inst._pc_motion_fx = nil
    end
end

function M.OnCue(inst, cue)
    if not inst then return end
    local symbol = M.Symbol(cue)
    if not symbol then return end
    local key = layer[cue.id]
    if inst.AnimState then
        reset(inst)
        inst.AnimState:OverrideSymbol(key, "pc_motion_fx", symbol)
        inst._pc_motion_fx = key
    end
    if cue.clip == "chop" and TheWorld then trees.Impact(inst, cue) end
    worldFX(inst, cue)
end

function M.Bind(inst)
    inst:ListenForEvent("pal_motion_cue", M.OnCue)
    -- A subsequent miss must not inherit a previous success on the same clip.
    inst:ListenForEvent("newstate", reset)
    if inst.pal_species and inst.pal_species.id == "pigman" then
        inst:ListenForEvent("newstate", trees.Cancel)
        inst:ListenForEvent("entitysleep", trees.Cancel)
        inst:ListenForEvent("onremove", trees.Cancel)
    end
end

return M
