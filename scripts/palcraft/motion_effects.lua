-- Presentation only: no resource changes, secondary entities or damage.
-- The replicated AnimState chooses ink; a baked layer controls its lifetime.
local trees = require("palcraft/tree_response")
local M = {}
local layer = { windup = "slot_charge", impact = "slot_impact" }
local work = { chop = "chips", mine = "shards", tend = "mist", dig = "leaf", pick = "leaf",
    haul = "aura", fish = "splash" }
local elements = { fire = "ember", ice = "frost", lightning = "bolt", thunder = "bolt",
    electric = "bolt", rock = "shards", dark = "shadow" }

function M.Symbol(cue)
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
    return work[cue.clip] or (cue.clip == "attack" and "slash" or nil)
end

local function reset(inst)
    local old = inst._pc_motion_fx
    if old then
        inst.AnimState:ClearOverrideSymbol(old)
        inst._pc_motion_fx = nil
    end
end

function M.OnCue(inst, cue)
    local symbol = M.Symbol(cue)
    if not symbol then return end
    local key = layer[cue.id]
    reset(inst)
    inst.AnimState:OverrideSymbol(key, "pc_motion_fx", symbol)
    inst._pc_motion_fx = key
    if cue.clip == "chop" then trees.Impact(inst, cue) end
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
