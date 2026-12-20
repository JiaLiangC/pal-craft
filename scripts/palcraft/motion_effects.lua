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
    return work[cue.clip] or elements[cue.clip] or (cue.clip == "guard" and "guard")
        or ((cue.clip == "nature" or cue.clip == "grass") and "leaf")
        or ((cue.clip == "shadow" or cue.clip == "lunar" or cue.clip == "heal") and cue.clip)
        or (cue.clip == "attack" and "slash" or nil)
end

local particles = { chop = "chips", mine = "shards", tend = "petal", dig = "petal", pick = "petal",
    fish = "splash", fire = "ember", ice = "frost", lightning = "shards", thunder = "shards",
    electric = "shards", bolt = "shards", shadow = "ember", dark = "ember", lunar = "frost",
    nature = "petal", grass = "petal", heal = "petal", rock = "shards", splash = "splash" }
local skin = { ember = "fire", frost = "ice", bolt = "bolt", shadow = "shadow", lunar = "lunar",
    heal = "heal", mist = "heal", leaf = "heal", grass = "heal", nature = "heal" }
local elemental = { fire = "fire", ice = "ice", lightning = "bolt", thunder = "bolt", electric = "bolt",
    dark = "shadow", shadow = "shadow", lunar = "lunar", heal = "heal", nature = "heal", grass = "heal" }

-- Public tuple interface shared by runtime tests and asset-contract validation.
function M.Resolve(cue)
    if not M.Symbol(cue) then return {} end
    local skill = cue.skill and require("palcraft/pal_skills").Skills[cue.skill]
    local symbol = M.Symbol(cue)
    local kind = skill and (skill.faction or (skill.heal and "heal") or skill.element) or cue.clip
    local element = elemental[kind] or skin[symbol]
    local particle = particles[kind] or particles[symbol] or (skill and particles[skill.element]) or "chips"
    local result = {}
    local function ground(clip, loop)
        return { bank = "pc_fx_ground", build = "pc_fx_ground" .. (element and "_" .. element or ""),
            clip = clip, opts = { ground = true, loop = loop, bloom = element ~= nil,
                duration = skill and skill.duration } }
    end
    local function scatter(clip, loop)
        return { bank = "pc_fx_scatter", build = "pc_fx_" .. particle, clip = clip,
            opts = { loop = loop, scale = .64, bloom = element ~= nil, directional = clip == "burst2",
                duration = skill and skill.duration } }
    end
    if cue.id == "windup" then
        result[1], result[2] = ground("rune_pre", true), scatter("orbit_pre", true)
        return result
    end
    local slash = (symbol == "slash") or (skill and skill.power and not skill.radius and not skill.beam
        and (kind == "shadow" or kind == "lunar")) or cue.clip == "attack"
    local bank = slash and "pc_fx_slash" or element and "pc_fx_" .. element or "pc_fx_burst"
    local reskin = slash and (kind == "shadow" or kind == "lunar") and kind
    local guard = cue.clip == "guard" or (skill and skill.trigger == "aura")
    result[1] = ground(guard and "rune_pre" or "shock", guard == true)
    result[2] = { bank = bank, build = bank .. (reskin and "_" .. reskin or ""), clip = "burst",
        opts = { directional = slash == true, bloom = element ~= nil } }
    local clip = guard and "orbit_pre" or (cue.clip == "chop" or cue.clip == "mine" or slash) and "burst2"
        or cue.clip == "fish" and "fall" or (element == "heal" or element == "fire") and "fountain"
        or (element == "shadow" or element == "lunar") and "vortex" or "burst1"
    result[3] = scatter(clip, guard == true)
    return result
end

function M.Size(inst)
    local def = inst.pal_species or {}
    local class = def.size or def.body_class
    local height = def.mark_height or 2.6
    if inst.HasTag and inst:HasTag("epic") then class = "boss" end
    class = class or (height < 2 and "small" or height >= 3.5 and "large" or "medium")
    local scale = ({ small = .7, medium = 1, large = 1.35, boss = 1.75 })[class] or 1
    local growth = inst._pc_appearance and inst._pc_appearance.scale or 1
    return scale*math.max(.65, math.min(1.2, growth)), ({ small = .04, medium = .12, large = .24, boss = .4 })[class] or .12
end

function M.Finish(inst, include_guards)
    local active = inst._pc_motion_auras
    local keep = {}
    for _, fx in ipairs(active or {}) do
        if (not fx.IsValid or fx:IsValid()) and fx.FinishFX then
            if include_guards == true or fx._pc_aura_kind ~= "guard" then fx:FinishFX()
            else keep[#keep+1] = fx end
        end
    end
    inst._pc_motion_auras = #keep > 0 and keep or nil
end

local function feedback(inst, target, cue)
    if cue.id ~= "impact" then return end
    if inst.SoundEmitter and inst.SoundEmitter.PlaySound then
        local symbol = M.Symbol(cue)
        local sound = symbol == "ember" and "dontstarve/common/fireAddFuel" or "dontstarve/wilson/hit"
        inst.SoundEmitter:PlaySound(sound)
    end
    if work[cue.clip] or not target or not target.AnimState or not target.AnimState.SetAddColour
        or not target.DoTaskInTime then return end
    local old = target._pc_hit_flash
    local base = old and old.base or (target.AnimState.GetAddColour and { target.AnimState:GetAddColour() }) or { 0, 0, 0, 0 }
    if old then old.restore() end
    local record = { base = base }
    local function restore()
        if target._pc_hit_flash ~= record then return end
        target._pc_hit_flash = nil
        if record.task then record.task:Cancel() end
        target.AnimState:SetAddColour(unpack(base))
        for _, event in ipairs({ "onremove", "death", "entitysleep" }) do
            target:RemoveEventCallback(event, restore)
        end
    end
    record.restore = restore
    target._pc_hit_flash = record
    target.AnimState:SetAddColour(math.min(1, (base[1] or 0)+.13),
        math.min(1, (base[2] or 0)+.11), math.min(1, (base[3] or 0)+.07), base[4] or 0)
    for _, event in ipairs({ "onremove", "death", "entitysleep" }) do target:ListenForEvent(event, restore) end
    record.task = target:DoTaskInTime(.09, restore)
end

local function worldFX(inst, cue)
    if not TheWorld or not TheWorld.ismastersim or not SpawnPrefab or not inst.Transform
        or (inst.IsValid and not inst:IsValid()) or (inst.IsAsleep and inst:IsAsleep()) then return end
    local selections = M.Resolve(cue)
    local guard = cue.id == "impact" and selections[1] and selections[1].opts.loop == true
    M.Finish(inst, guard == true)
    local target = cue.target
    if target and (not target.Transform or (target.IsValid and not target:IsValid())) then target = nil end
    local ax, _, az = inst.Transform:GetWorldPosition()
    local tx, tz = ax+1, az
    if target then tx, _, tz = target.Transform:GetWorldPosition() end
    local dx, dz = tx-ax, tz-az
    local rotation = math.atan2(-dz, dx)*180/math.pi
    local scale, offset = M.Size(inst)
    local anchor = cue.id == "impact" and not guard and target or inst
    if not anchor or not anchor.Transform or (anchor.IsValid and not anchor:IsValid()) then anchor = inst end
    local x, y, z = anchor.Transform:GetWorldPosition()
    if anchor == inst then
        local length = math.sqrt(dx*dx+dz*dz)
        if cue.id == "impact" and not guard and length > 0 then
            x, z = x+dx/length*.65*scale, z+dz/length*.65*scale
        end
    end
    for _, selection in ipairs(selections) do
        local fx = SpawnPrefab("pc_skill_fx")
        if fx then
            if fx.SetFX and fx.Transform then
                local opts = {}
                for key, value in pairs(selection.opts or {}) do opts[key] = value end
                opts.scale, opts.y_offset, opts.owner = scale*(opts.scale or 1), opts.ground and 0 or offset, inst
                opts.rotation = opts.directional and rotation or 0
                opts.flip = opts.directional and dx < 0
                fx.Transform:SetPosition(x, y, z)
                if fx:SetFX(selection.bank, selection.build, selection.clip, opts) then
                    if opts.loop then
                        fx._pc_aura_kind = cue.id == "windup" and "windup" or "guard"
                        inst._pc_motion_auras = inst._pc_motion_auras or {}
                        inst._pc_motion_auras[#inst._pc_motion_auras+1] = fx
                        fx:ListenForEvent("onremove", function()
                            local active = inst._pc_motion_auras
                            if not active then return end
                            for i = #active, 1, -1 do
                                if active[i] == fx then table.remove(active, i) end
                            end
                            if #active == 0 then inst._pc_motion_auras = nil end
                        end)
                    end
                else fx:Remove() end
            else
                fx:Remove()
            end
        end
    end
    feedback(inst, target, cue)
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
    inst:ListenForEvent("newstate", M.Finish)
    if inst.pal_species and inst.pal_species.id == "pigman" then
        inst:ListenForEvent("newstate", trees.Cancel)
        inst:ListenForEvent("entitysleep", trees.Cancel)
        inst:ListenForEvent("onremove", trees.Cancel)
    end
end

return M
