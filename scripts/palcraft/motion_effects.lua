-- Presentation only: body cues plus independent native 40 FPS world FX.
local trees = require("palcraft/tree_response")
local budget = require("palcraft/fx_budget")
local M = {}
local layer = { windup = "slot_charge", impact = "slot_impact", hit = "slot_impact" }
local work = { chop = "chips", mine = "shards", tend = "mist", dig = "shards", pick = "leaf",
    haul = "shards", fish = "splash" }
local elements = { fire = "ember", ice = "frost", lightning = "bolt", thunder = "bolt",
    electric = "bolt", bolt = "bolt", rock = "shards", dark = "shadow", shadow = "shadow" }
local signatures = { sig_cleave = "slash", sig_pounce = "slash", sig_charge = "shards" }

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
    return work[cue.clip] or elements[cue.clip] or signatures[cue.clip] or (cue.clip == "guard" and "guard")
        or ((cue.clip == "nature" or cue.clip == "grass") and "leaf")
        or ((cue.clip == "shadow" or cue.clip == "lunar" or cue.clip == "heal") and cue.clip)
        or (cue.clip == "attack" and "slash" or nil)
end

local particles = { chop = "chips", mine = "shards", tend = "petal", dig = "shards", pick = "petal", haul = "shards",
    fish = "splash", fire = "ember", ice = "frost", lightning = "spark", thunder = "spark",
    electric = "spark", bolt = "spark", shadow = "shadow_wisp", dark = "shadow_wisp", lunar = "frost",
    nature = "petal", grass = "petal", heal = "petal", rock = "shards", splash = "splash" }
local skin = { ember = "fire", frost = "ice", bolt = "bolt", shadow = "shadow", lunar = "lunar",
    heal = "heal", mist = "heal", leaf = "heal", grass = "heal", nature = "heal" }
local elemental = { fire = "fire", ice = "ice", bolt = "bolt", lightning = "bolt", thunder = "bolt", electric = "bolt",
    dark = "shadow", shadow = "shadow", lunar = "lunar", heal = "heal", nature = "heal", grass = "heal" }
local impact_scatter = { fire = "fountain", ice = "burst2", bolt = "burst2", shadow = "vortex",
    lunar = "burst2", heal = "fountain" }

-- Public tuple interface shared by runtime tests and asset-contract validation.
function M.Resolve(cue)
    if not M.Symbol(cue) then return {} end
    local skill = cue.skill and require("palcraft/pal_skills").Skills[cue.skill]
    local symbol = M.Symbol(cue)
    local kind = skill and (skill.faction or (skill.heal and "heal") or skill.element) or cue.clip
    local element = not work[cue.clip] and (elemental[kind] or skin[symbol]) or nil
    local particle = particles[kind] or particles[symbol] or (skill and particles[skill.element]) or "chips"
    if cue.clip == "mine" and cue.material == "ice" then particle = "frost"
    elseif cue.clip == "mine" and cue.material == "lunar" then particle = "frost" end
    local result = {}
    local function ground(clip, loop)
        return { bank = "pc_fx_ground", build = "pc_fx_ground" .. (element and "_" .. element or ""),
            clip = clip, opts = { ground = true, loop = loop, bloom = element ~= nil, element = element,
                scale = element and .92 or 1, duration = skill and skill.duration } }
    end
    local function scatter(clip, loop)
        return { bank = "pc_fx_scatter", build = "pc_fx_" .. particle, clip = clip,
            opts = { loop = loop, scale = element and .56 or .64, bloom = element ~= nil, element = element,
                directional = not loop and clip ~= "fall", style = (cue.clip == "dig" or cue.clip == "haul") and "soil"
                    or cue.clip == "pick" and "leaf" or cue.clip == "mine" and cue.material,
                duration = skill and skill.duration } }
    end
    if cue.id == "windup" then
        if cue.clip == "dig" or cue.clip == "pick" or cue.clip == "haul" then return {} end
        result[1], result[2] = ground("rune_pre", true), scatter("orbit_pre", true)
        return result
    end
    if cue.clip == "dig" or cue.clip == "pick" or cue.clip == "haul" or cue.clip == "fish" then
        local selection = scatter(cue.clip == "fish" and "fall" or "burst1", false)
        selection.opts.scale = cue.clip == "fish" and .45 or .22
        return { selection }
    end
    local slash = element == nil and (signatures[cue.clip] == "slash" or symbol == "slash"
        or cue.clip == "attack" or cue.clip == "chop")
    local bank = slash and "pc_fx_slash" or element and "pc_fx_" .. element or "pc_fx_burst"
    local guard = cue.clip == "guard" or (skill and skill.trigger == "aura")
    result[1] = ground(guard and "rune_pre" or "shock", guard == true)
    result[2] = { bank = bank, build = bank, clip = "burst",
        opts = { directional = slash == true, bloom = element ~= nil, element = element, scale = element and 1.08 or 1 } }
    local clip = guard and "orbit_pre" or (cue.clip == "chop" or cue.clip == "mine" or slash) and "burst2"
        or cue.clip == "fish" and "fall" or impact_scatter[element] or "burst1"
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

-- Native events verified against the read-only official DST script snapshot.
M.Sounds = {
    fire = { windup = "dontstarve_DLC001/creatures/dragonfly/swipe", impact = "dontstarve/common/fireAddFuel" },
    ice = { windup = "dontstarve/common/gem_shatter", impact = "dontstarve/common/break_iceblock" },
    bolt = { windup = "dontstarve_DLC001/creatures/lightninggoat/shocked_electric",
        impact = "dontstarve/rain/thunder_close" },
    shadow = { windup = "dontstarve/sanity/creature1/taunt", impact = "dontstarve/sanity/creature1/attack" },
    lunar = { windup = "dontstarve/common/together/moonbase/moonstaff_place",
        impact = "turnoftides/common/together/moon_glass/mine" },
    heal = { windup = "dontstarve/common/together/moonbase/repair", impact = "wanda2/characters/wanda/watch/heal" },
    heavy = { windup = "dontstarve/wilson/attack_whoosh",
        impact = "dontstarve_DLC001/creatures/bearger/groundpound" },
    chop = { windup = "dontstarve/wilson/attack_weapon", impact = "dontstarve/wilson/use_axe_tree" },
    mine = { windup = "dontstarve/wilson/attack_weapon", impact = "dontstarve/wilson/use_pick_rock" },
    fish = { windup = "dontstarve/common/fishingpole_cast", impact = "dontstarve/common/fishingpole_fishcaught" },
    tend = { windup = "dontstarve/wilson/pickup_plants", impact = "dontstarve/wilson/plant_seeds" },
    dig = { impact = "dontstarve/wilson/dig" },
    pick = { impact = "dontstarve/wilson/pickup_plants" },
    haul = { impact = "dontstarve/movement/foley/backpack" },
    attack = { windup = "dontstarve/wilson/attack_whoosh", impact = "dontstarve/wilson/hit" },
}

-- Literal events (including case) follow the official prefab/SG sound tables.
M.Vocals = {
    pigman = { effort = "dontstarve/pig/attack", ambient = "dontstarve/pig/oink" },
    hound = { effort = "dontstarve/creatures/hound/attack", ambient = "dontstarve/creatures/hound/bark" },
    beefalo = { effort = "dontstarve/beefalo/angry", ambient = "dontstarve/beefalo/grunt" },
    bunnyman = { effort = "dontstarve/creatures/bunnyman/attack", ambient = "dontstarve/creatures/bunnyman/happy" },
    spider_warrior = { effort = "dontstarve/creatures/spiderwarrior/attack_grunt" },
    lightninggoat = { effort = "dontstarve_DLC001/creatures/lightninggoat/bleet" },
    catcoon = { effort = "dontstarve_DLC001/creatures/catcoon/attack",
        ambient = "dontstarve_DLC001/creatures/together/kittington/emote_nuzzle" },
    bee = { effort = "dontstarve/bee/bee_attack", ambient = "dontstarve/bee/bee_takeoff" },
    rabbit = { effort = "dontstarve/rabbit/scream_short", ambient = "dontstarve/rabbit/hop" },
    grassgekko = { effort = "dontstarve/creatures/together/grass_gekko/emerge",
        ambient = "dontstarve/creatures/together/grass_gekko/sleep_pre" },
    otter = { effort = "meta4/otter/vo_taunt_f8", ambient = "meta4/otter/vo_eat_f21" },
    -- SGpenguin uses prefab penguin.lua's literal prefix plus these suffixes.
    penguin = { effort = "dontstarve/creatures/pengull/" .. "attack",
        ambient = "dontstarve/creatures/pengull/" .. "idle" },
    rocky = { effort = "dontstarve/creatures/rocklobster/attack", ambient = "dontstarve/creatures/rocklobster/idle" },
    rook = { effort = "dontstarve/creatures/rook/steam", ambient = "dontstarve/creatures/rook/steam" },
    tallbird = { effort = "dontstarve/creatures/tallbird/attack", ambient = "dontstarve/creatures/tallbird/chirp" },
    leif = { effort = "dontstarve/creatures/leif/attack_VO", ambient = "dontstarve/creatures/leif/taunt_VO" },
    lavae = { effort = "dontstarve/creatures/together/lavae/attack", ambient = "dontstarve/creatures/together/lavae/happy_voice" },
    mole = { effort = "dontstarve_DLC001/creatures/mole/emerge_voice", ambient = "dontstarve_DLC001/creatures/mole/sniff" },
    crow = { effort = "dontstarve/birds/takeoff_crow", ambient = "dontstarve/birds/chirp_crow" },
    -- Official SGbutterfly (also used by moonbutterfly) has no vocal events.
    butterfly = { effort = "dontstarve/birds/flyin", ambient = "dontstarve/birds/flyin" },
    moonmoth = { effort = "dontstarve/birds/flyin", ambient = "dontstarve/birds/flyin" },
    saladmander = { effort = "turnoftides/creatures/together/fruit_dragon/attack",
        ambient = "turnoftides/creatures/together/fruit_dragon/idle" },
    -- SGmonkey's soundtype is assigned "_nightmare" by prefab monkey.lua.
    shadow_monkey = { effort = "dontstarve/creatures/monkey" .. "_nightmare" .. "/attack",
        ambient = "dontstarve/creatures/monkey" .. "_nightmare" .. "/idle" },
    cave_bat = { effort = "dontstarve/creatures/bat/bite", ambient = "dontstarve/creatures/bat/taunt" },
}
for _, id in ipairs({ "firehound", "icehound", "frostfirehound" }) do M.Vocals[id] = M.Vocals.hound end

function M.PersonalitySound(inst, kind)
    local def = inst.pal_species or {}
    local voice = M.Vocals[def.id] or (def.family == "hound" and M.Vocals.hound)
    return voice and voice[kind == "effort" and "effort" or "ambient"] or nil
end

local function soundKind(cue)
    if work[cue.clip] then
        return M.Sounds[cue.clip] and cue.clip or "tend"
    end
    if cue.clip == "sig_cleave" or cue.clip == "sig_charge" then return "heavy" end
    local skill = cue.skill and require("palcraft/pal_skills").Skills[cue.skill]
    local kind = skill and ((skill.heal and "heal") or skill.faction or skill.element) or cue.clip
    return elemental[kind] or (kind == "rock" and "heavy") or "attack"
end

function M.Sound(cue)
    if type(cue) ~= "table" or not layer[cue.id] then return end
    local kind = soundKind(cue)
    if cue.id == "impact" and cue.clip == "chop" and cue.native_chop then return nil, kind end
    if cue.id == "impact" and cue.clip == "pick" and cue.native_pick then return nil, kind end
    if cue.id == "impact" and cue.clip == "mine" then
        return cue.material == "ice" and "dontstarve_DLC001/common/iceboulder_hit"
            or cue.material == "lunar" and "turnoftides/common/together/moon_glass/mine"
            or M.Sounds.mine.impact, kind
    end
    return M.Sounds[kind][cue.id], kind
end

local function playSound(inst, sound, volume)
    if sound and inst and (not inst.IsValid or inst:IsValid())
        and inst.SoundEmitter and inst.SoundEmitter.PlaySound and budget.Sound(sound, inst) then
        inst.SoundEmitter:PlaySound(sound, nil, volume)
    end
end

local function heavyAction(cue, vocal)
    if work[cue.clip] then return false end
    if signatures[cue.clip] and (vocal or cue.clip ~= "sig_pounce") then return true end
    local skill = cue.skill and require("palcraft/pal_skills").Skills[cue.skill]
    return skill and not skill.heal and not skill.friendly and skill.trigger ~= "aura" and
        ((tonumber(skill.radius) or 0) > 0 or (tonumber(skill.power) or 0) >= 1.4
        or (elemental[skill.faction or skill.element] and (tonumber(skill.power) or 0) > 0)) or false
end

local function cueSound(inst, target, cue)
    local sound, kind = M.Sound(cue)
    local volume = cue.id == "windup" and .38 or kind == "bolt" and .28 or kind == "heavy" and .45 or .65
    if work[cue.clip] then volume = cue.clip == "chop" and .2 or .3 end
    playSound(cue.id == "impact" and target and target.SoundEmitter and target or inst, sound, volume)
    if cue.id == "windup" and heavyAction(cue, true) then
        playSound(inst, M.PersonalitySound(inst, "effort"), .24)
    end
end

local hit_colours = { fire = { .2, .07, .02 }, ice = { .05, .13, .2 }, bolt = { .2, .18, .04 },
    shadow = { .12, .04, .18 }, lunar = { .12, .17, .2 }, heal = { .06, .18, .08 } }
local function feedback(inst, target, cue)
    cueSound(inst, target, cue)
    if cue.id ~= "impact" then return end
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
    local colour = hit_colours[soundKind(cue)] or { .13, .11, .07 }
    target.AnimState:SetAddColour(math.min(1, (base[1] or 0)+colour[1]),
        math.min(1, (base[2] or 0)+colour[2]), math.min(1, (base[3] or 0)+colour[3]), base[4] or 0)
    for _, event in ipairs({ "onremove", "death", "entitysleep" }) do target:ListenForEvent(event, restore) end
    record.task = target:DoTaskInTime(.09, restore)
end

local function valid(inst)
    return inst and (not inst.IsValid or inst:IsValid())
end

local function spawnFX(inst, selection, x, y, z, scale, offset, rotation, cue)
    local prefab = selection.bank == "pc_fx_ground" and "pc_fx_ground_fx"
        or selection.bank == "pc_fx_scatter" and "pc_fx_scatter_fx"
        or selection.bank == "pc_fx_slash" and "pc_fx_slash_fx" or "pc_fx_glow_fx"
    -- The legacy path also supports callers with a minimal mock prefab registry.
    local fx = Prefabs and Prefabs[prefab] and SpawnPrefab(prefab) or nil
    if fx and (not fx.ConfigureFX or not fx.Transform) then fx:Remove() fx = nil end
    fx = fx or SpawnPrefab("pc_skill_fx")
    if not fx then return end
    if not fx.Transform or (not fx.ConfigureFX and not fx.SetFX) then fx:Remove() return end
    local opts = {}
    for key, value in pairs(selection.opts or {}) do opts[key] = value end
    opts.scale, opts.y_offset, opts.owner = scale * (opts.scale or 1), opts.ground and 0 or offset, inst
    if opts.loop and not opts.worldspace then opts.attach = inst end
    opts.rotation = opts.directional and rotation or 0
    fx.Transform:SetPosition(x, y, z)
    local configured
    if fx.ConfigureFX then
        if prefab == "pc_fx_glow_fx" then
            configured = fx:ConfigureFX(selection.bank, selection.build, selection.clip, opts)
        else configured = fx:ConfigureFX(selection.build, selection.clip, opts) end
    else configured = fx:SetFX(selection.bank, selection.build, selection.clip, opts) end
    if not configured then fx:Remove() return end
    if opts.loop then
        fx._pc_aura_kind = cue.id == "windup" and "windup" or "guard"
        inst._pc_motion_auras = inst._pc_motion_auras or {}
        inst._pc_motion_auras[#inst._pc_motion_auras + 1] = fx
        fx:ListenForEvent("onremove", function()
            local active = inst._pc_motion_auras
            if not active then return end
            for i = #active, 1, -1 do
                if active[i] == fx then table.remove(active, i) end
            end
            if #active == 0 then inst._pc_motion_auras = nil end
        end)
    end
    return fx
end

local blast_events = { "newstate", "onremove", "death", "entitysleep" }
local function cancelBlast(inst)
    local active = inst._pc_motion_blast
    if not active then return end
    inst._pc_motion_blast = nil
    for _, task in ipairs(active.tasks) do task:Cancel() end
    for _, event in ipairs(blast_events) do inst:RemoveEventCallback(event, active.cancel) end
end

local function heavyImpact(cue)
    return cue.id == "impact" and heavyAction(cue)
end

function M.ImpactPosition(inst, target)
    local tx, ty, tz = target.Transform:GetWorldPosition()
    local ax, _, az = inst.Transform:GetWorldPosition()
    local dx, dz = ax-tx, az-tz
    local length = math.sqrt(dx*dx + dz*dz)
    if length < .001 then
        local facing = math.rad(inst.Transform.GetRotation and inst.Transform:GetRotation() or 0)
        dx, dz, length = -math.cos(facing), math.sin(facing), 1
    end
    local radius = tonumber(target.GetPhysicsRadius and target:GetPhysicsRadius(.5)
        or (target.Physics and target.Physics.GetRadius and target.Physics:GetRadius()))
    if not radius or radius ~= radius or radius < 0 or radius == math.huge then radius = .5 end
    local reach = math.min(1.4, radius*.85)
    return tx + dx/length*reach, ty + .55 + (math.random()-.5)*.45, tz + dz/length*reach
end

function M.LaunchProjectile(inst, target, skill_id, on_arrive)
    if not SpawnPrefab or not TheWorld or not TheWorld.ismastersim then return false end
    local skill = require("palcraft/pal_skills").Skills[skill_id]
    local element = skill and elemental[skill.faction or skill.element]
    local fx = SpawnPrefab("pc_fx_projectile")
    if not fx then return false end
    local cue = { id = "impact", clip = "cast", skill = skill_id, target = target }
    local scale = M.Size(inst)
    if not fx.Launch or not fx:Launch(inst, target, { element = element, scale = scale*.8,
        contact_position = function(victim) return M.ImpactPosition(inst, victim) end,
        on_arrive = function(_, victim)
            if not on_arrive() then return false end
            feedback(inst, valid(victim) and victim or nil, cue)
            return true
        end }) then fx:Remove() return false end
    local sounds = M.Sounds[soundKind(cue)]
    playSound(inst, sounds.windup, .45)
    local x, y, z = inst.Transform:GetWorldPosition()
    spawnFX(inst, { bank = "pc_fx_scatter", build = "pc_fx_" .. (particles[skill.element or skill.faction] or "spark"),
        clip = "burst2", opts = { scale = .18, bloom = true, element = element, directional = true } },
        x, y+.75, z, scale, 0, inst.Transform:GetRotation(), cue)
    return true
end

function M.Connector(inst, source, target, element)
    if not valid(source) or not valid(target) or not SpawnPrefab then return end
    local fx = SpawnPrefab("pc_fx_projectile")
    if fx and (not fx.ConfigureConnector or not fx:ConfigureConnector(source, target, element, inst)) then fx:Remove() end
end

function M.WorkMaterial(target)
    if not valid(target) or not target.HasTag then return "stone" end
    if target:HasTag("frozen") then return "ice" end
    if target:HasTag("moonglass") or target:HasTag("LunarBuildup") or target:HasTag("crystal") then return "lunar" end
    return "stone"
end

function M.NativeChopSound(target)
    return valid(target) and target.HasTag and target:HasTag("tree") and target.SoundEmitter ~= nil
end

function M.Dust(inst, scale)
    if not valid(inst) or not inst.Transform or not TheWorld or not TheWorld.ismastersim then return end
    local x, _, z = inst.Transform:GetWorldPosition()
    local map = TheWorld.Map
    if not map or not map:IsPassableAtPoint(x, 0, z)
        or map.IsOceanAtPoint and map:IsOceanAtPoint(x, 0, z) then return end
    return spawnFX(inst, { bank = "pc_fx_scatter", build = "pc_fx_shards", clip = "burst1",
        opts = { scale = scale or .16, style = "soil" } }, x, 0, z, 1, 0, 0, { id = "dust" })
end

local function advancingBlast(inst, cue, selections, ax, ay, az, dx, dz, scale, offset, rotation, contact)
    cancelBlast(inst)
    local element = selections[2] and selections[2].opts.element
    local bank = element and "pc_fx_" .. element or "pc_fx_burst"
    local secondary = { bank = bank, build = bank, clip = "burst", opts = { element = element } }
    local lastx, lastz = contact and contact.tx or ax, contact and contact.tz or az
    if contact then ax, az = contact.tx-dx*.8, contact.tz-dz*.8 end
    local function stage(distance, size, first, final)
        if not valid(inst) or (inst.IsAsleep and inst:IsAsleep()) then return end
        local x, z = ax + dx * distance, az + dz * distance
        if first and contact then x, z = contact.tx, contact.tz end
        local map = TheWorld and TheWorld.Map
        if not map or not map.IsPassableAtPoint or not map:IsPassableAtPoint(x, 0, z)
            or map.IsOceanAtPoint and map:IsOceanAtPoint(x, 0, z) then
            cancelBlast(inst)
            return false
        end
        local samples = math.max(1, math.ceil(math.sqrt((x-lastx)^2+(z-lastz)^2)/.2))
        for i = 1, samples do
            local px, pz = lastx+(x-lastx)*i/samples, lastz+(z-lastz)*i/samples
            if not map:IsPassableAtPoint(px, 0, pz) or map.IsOceanAtPoint and map:IsOceanAtPoint(px, 0, pz) then
                cancelBlast(inst)
                return false
            end
        end
        lastx, lastz = x, z
        spawnFX(inst, selections[1], x, 0, z, scale * size, 0, rotation, cue)
        local y, lift = ay, offset
        if first and contact then x, y, z, lift = contact.x, contact.y, contact.z, 0 end
        spawnFX(inst, first and selections[2] or secondary, x, y, z, scale * size, lift, rotation, cue)
        if first or final then
            spawnFX(inst, selections[3], x, y, z, scale * size, lift, rotation, cue)
        end
        return true
    end
    if not stage(.8, .95, true, false) then return end
    if not inst.DoTaskInTime then return end
    local active = { tasks = {} }
    active.cancel = function() cancelBlast(inst) end
    inst._pc_motion_blast = active
    for _, event in ipairs(blast_events) do inst:ListenForEvent(event, active.cancel) end
    for _, row in ipairs({ { .08, 1.7, 1.18 }, { .16, 2.6, 1.38 } }) do
        local delay, distance, size = unpack(row)
        active.tasks[#active.tasks + 1] = inst:DoTaskInTime(delay, function()
            if inst._pc_motion_blast ~= active then return end
            if not valid(inst) or not valid(TheWorld) then cancelBlast(inst) return end
            if not stage(distance, size, false, delay == .16) then return end
            if delay == .16 then cancelBlast(inst) end
        end)
    end
end

local function worldFX(inst, cue)
    if not TheWorld or not TheWorld.ismastersim or not SpawnPrefab or not inst.Transform
        or (inst.IsValid and not inst:IsValid()) or (inst.IsAsleep and inst:IsAsleep()) then return end
    local selections = M.Resolve(cue)
    if cue.id == "impact" and cue.projectile then M.Finish(inst) return end
    local guard = cue.id == "impact" and selections[1] and selections[1].opts.loop == true
    M.Finish(inst, guard == true)
    local target = cue.target
    if target and (not target.Transform or (target.IsValid and not target:IsValid())) then target = nil end
    local ax, ay, az = inst.Transform:GetWorldPosition()
    local facing = math.rad(inst.Transform.GetRotation and inst.Transform:GetRotation() or 0)
    local tx, tz = ax + math.cos(facing), az - math.sin(facing)
    if target then
        local target_x, _, target_z = target.Transform:GetWorldPosition()
        tx, tz = target_x, target_z
    end
    local dx, dz = tx-ax, tz-az
    local length = math.sqrt(dx*dx + dz*dz)
    if length < .001 then dx, dz, length = math.cos(facing), -math.sin(facing), 1 end
    -- DST GetAngleToPoint uses atan2(z1 - z, x - x1): +X=0, -Z=90.
    local rotation = math.deg(math.atan2(-dz, dx))
    local scale, offset = M.Size(inst)
    local skill = cue.skill and require("palcraft/pal_skills").Skills[cue.skill]
    if cue.id == "windup" and (skill and skill.radius or signatures[cue.clip]) then
        local radius = skill and skill.radius or target and target.GetPhysicsRadius and target:GetPhysicsRadius(.8) or .8
        radius = math.max(.3, math.min(6, radius))
        -- rune_loop: 224-unit canvas, 1.4 authored radius scale; 150 units/metre.
        local ring = { bank = "pc_fx_ground", build = "pc_fx_ground", clip = "rune_loop",
            opts = { ground = true, loop = true, worldspace = true, telegraph = true, scale = radius/(224*1.4/300),
                duration = 1 } }
        local cx, cz = skill and skill.friendly and ax or tx, skill and skill.friendly and az or tz
        local map = TheWorld.Map
        if map and map:IsPassableAtPoint(cx, 0, cz) then
            spawnFX(inst, ring, cx, 0, cz, 1, 0, 0, cue)
        end
    end
    local anchor = cue.id == "impact" and not guard and target or inst
    if not anchor or not anchor.Transform or (anchor.IsValid and not anchor:IsValid()) then anchor = inst end
    local x, y, z = anchor.Transform:GetWorldPosition()
    local contact
    if cue.id == "impact" and not guard and target then
        local cx, cy, cz = M.ImpactPosition(inst, target)
        contact = { x = cx, y = cy, z = cz, tx = tx, tz = tz }
    end
    if anchor == inst then
        if cue.id == "impact" and not guard and length > 0 then
            x, z = x+dx/length*.65*scale, z+dz/length*.65*scale
        end
    end
    if not guard and heavyImpact(cue) and #selections >= 3 then
        advancingBlast(inst, cue, selections, ax, ay, az, dx/length, dz/length, scale, offset, rotation, contact)
        if ShakeAllCameras and CAMERASHAKE and budget.Shake(.3) then
            ShakeAllCameras(CAMERASHAKE.VERTICAL, .22, .02, .18, anchor, 16)
        end
    else
        for _, selection in ipairs(selections) do
            if selection.opts.ground then
                spawnFX(inst, selection, x, 0, z, scale, 0, rotation, cue)
            elseif contact then
                spawnFX(inst, selection, contact.x, contact.y, contact.z, scale, 0, rotation, cue)
            else spawnFX(inst, selection, x, y, z, scale, offset, rotation, cue) end
        end
    end
    feedback(inst, target, cue)
end

function M.PlayPersonality(inst, joy)
    local sound = M.PersonalitySound(inst, "ambient") or (joy and M.Sounds.tend.windup)
    local id = inst.pal_species and inst.pal_species.id
    playSound(inst, sound, (id == "butterfly" or id == "moonmoth") and .05 or joy and .22 or .14)
    return sound ~= nil
end

function M.PlayJoy(inst)
    if not valid(inst) or not inst.Transform or not SpawnPrefab or not TheWorld or not TheWorld.ismastersim
        or (inst.IsAsleep and inst:IsAsleep()) then return end
    M.PlayPersonality(inst, true)
    local x, y, z = inst.Transform:GetWorldPosition()
    return spawnFX(inst, { bank = "pc_fx_scatter", build = "pc_fx_petal", clip = "burst1",
        opts = { scale = .32, bloom = true, element = "heal", attach = inst } },
        x, y, z, M.Size(inst), 0, 0, { id = "joy" })
end

local rituals = {
    capture = { element = "heal", motes = "petal", clip = "vortex", scale = .85,
        sound = "dontstarve/common/staff_dissassemble" },
    release = { element = "heal", motes = "petal", clip = "fountain", scale = 1,
        sound = "dontstarve/common/staffteleport" },
    evolve = { element = "heal", motes = "spark", clip = "fountain", scale = 1.25, shake = true,
        sound = "dontstarve/common/together/moonbase/moonstaff_place" },
    rift_shadow = { element = "shadow", motes = "shadow_wisp", clip = "vortex", scale = 1.35, shake = true,
        sound = "dontstarve/sanity/shadow_heart" },
    rift_lunar = { element = "lunar", motes = "frost", clip = "fountain", scale = 1.35, shake = true,
        sound = "dontstarve/common/together/moonbase/moonstaff_place" },
}

function M.PlayRitual(inst, kind)
    local ritual = rituals[kind]
    if not ritual or not valid(inst) or not inst.Transform or not SpawnPrefab
        or not TheWorld or not TheWorld.ismastersim then return false end
    local pillar = SpawnPrefab("pc_fx_ritual")
    if not pillar then return false end
    local x, y, z = inst.Transform:GetWorldPosition()
    local size = M.Size(inst) * ritual.scale
    pillar.Transform:SetPosition(x, y, z)
    if not pillar.ConfigureFX or not pillar:ConfigureFX(ritual.element, { scale = size }) then
        pillar:Remove()
        return false
    end
    -- Independent lifetime lets capture complete even when its source is removed.
    local ground = SpawnPrefab("pc_fx_ground_fx")
    if ground then
        ground.Transform:SetPosition(x, y, z)
        if not ground.ConfigureFX or not ground:ConfigureFX("pc_fx_ground_" .. ritual.element, "rune_pre",
            { scale = size*1.15, loop = true, duration = .55, element = ritual.element }) then ground:Remove() end
    end
    local motes = SpawnPrefab("pc_fx_scatter_fx")
    if motes then
        motes.Transform:SetPosition(x, y+.12, z)
        if not motes.ConfigureFX or not motes:ConfigureFX("pc_fx_" .. ritual.motes, ritual.clip,
            { scale = size*.8, element = ritual.element }) then motes:Remove() end
    end
    playSound(pillar, ritual.sound, .6)
    if ritual.shake and ShakeAllCameras and CAMERASHAKE and budget.Shake(.3) then
        ShakeAllCameras(CAMERASHAKE.VERTICAL, .28, .015, .14, pillar, 18)
    end
    return pillar
end

local function reset(inst)
    local old = inst._pc_motion_fx
    if old and inst.AnimState then
        inst.AnimState:ClearOverrideSymbol(old)
        inst._pc_motion_fx = nil
    end
end

function M.SkillHit(inst, hit)
    if not hit or not valid(hit.target) or not hit.target.Transform then return end
    local skill = require("palcraft/pal_skills").Skills[hit.skill]
    if not skill then return end
    if not hit.healing and hit.hit == 1 then
        local connect = skill.beam and (hit.primary or hit.source == inst)
            or skill.chain or hit.skill == "thunder_descent" or hit.skill == "firestorm"
        if connect then
            M.Connector(inst, skill.beam and inst or hit.source or inst, hit.target,
                elemental[skill.faction or skill.element])
        end
    end
    if hit.primary or hit.projectile then return end
    inst:PushEvent("pal_motion_cue", { id = "hit", clip = "cast", skill = hit.skill,
        target = hit.target, hit = hit.hit, recipient = true, healing = hit.healing })
end

local function recipientFX(inst, cue)
    local target = cue.target
    if not valid(target) or not target.Transform then return end
    local copy = {}
    for key, value in pairs(cue) do copy[key] = value end
    copy.id = "impact"
    local selections = M.Resolve(copy)
    local x, y, z = M.ImpactPosition(inst, target)
    local primary = selections[2] or selections[1]
    if primary then spawnFX(inst, primary, x, y, z, .55, 0, 0, copy) end
    local particle = selections[3]
    if particle then
        local opts = {}
        for key, value in pairs(particle.opts) do opts[key] = value end
        opts.loop, opts.scale = false, .25
        spawnFX(inst, { bank = particle.bank, build = particle.build,
            clip = cue.healing and "fountain" or "burst2", opts = opts }, x, y, z, 1, 0, 0, copy)
    end
    feedback(inst, target, copy)
end

local heavy_steps = {
    beefalo = "dontstarve/beefalo/walk", rook = "dontstarve/creatures/rocklobster/footstep",
    leif = "dontstarve/creatures/leif/footstep", rocky = "dontstarve/creatures/rocklobster/footstep",
}
local wing_steps = { bee = "dontstarve/bee/bee_takeoff", butterfly = "dontstarve/birds/flyin",
    moonmoth = "dontstarve/birds/flyin", crow = "dontstarve/birds/flyin", cave_bat = "dontstarve/creatures/bat/flap" }
function M.Stride(inst)
    local id = inst.pal_species and inst.pal_species.id
    if heavy_steps[id] then
        playSound(inst, heavy_steps[id], .16)
        M.Dust(inst, .1)
    elseif wing_steps[id] then playSound(inst, wing_steps[id], .045) end
end

function M.OnCue(inst, cue)
    if not inst or type(cue) ~= "table" then return end
    local symbol = M.Symbol(cue)
    if not symbol then return end
    local key = layer[cue.id]
    if inst.AnimState then
        reset(inst)
        inst.AnimState:OverrideSymbol(key, "pc_motion_fx", symbol)
        inst._pc_motion_fx = key
    end
    if cue.recipient then recipientFX(inst, cue)
    else
        if cue.clip == "chop" and TheWorld then trees.Impact(inst, cue) end
        worldFX(inst, cue)
    end
end

function M.Bind(inst)
    inst:ListenForEvent("pal_motion_cue", M.OnCue)
    inst:ListenForEvent("pal_skill_hit", M.SkillHit)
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
