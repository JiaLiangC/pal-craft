-- Presentation only: body cues plus independent native 40 FPS world FX.
local trees = require("palcraft/tree_response")
local budget = require("palcraft/fx_budget")
local lifetime = require("palcraft/fx_lifecycle")
local audio_ok, audio = pcall(require, "palcraft/audio")
local M = {}
local layer = { windup = "slot_charge", impact = "slot_impact", hit = "slot_impact" }
local work = { chop = true, mine = true, tend = true, dig = true, pick = true, haul = true, fish = true }
local elements = { fire = "ember", ice = "frost", lightning = "bolt", thunder = "bolt",
    electric = "bolt", bolt = "bolt", rock = "shards", dark = "shadow", shadow = "shadow" }
local signatures = {
    sig_cleave = { symbol = "slash", bank = "pc_fx_slash", ground = "crack", scatter = "side_sparks", particle = "spark", scale = 1.1, audio = "cleave", tier = "heavy" },
    sig_pounce = { symbol = "slash", bank = "pc_fx_slash", scatter = "side_sparks", particle = "spark", scale = .6, audio = "pounce", tier = "medium" },
    sig_charge = { symbol = "shards", bank = "pc_fx_burst", ground = "crack", scatter = "work_shards", particle = "shards", scale = .75, audio = "charge", tier = "heavy", advance = true },
    sig_volt = { symbol = "bolt", bank = "pc_fx_bolt", scatter = "side_sparks", particle = "spark", scale = .8, audio = "bolt", tier = "medium" },
    sig_slam = { symbol = "shards", bank = "pc_fx_burst", ground = "crack", scatter = "burst1", particle = "shards", scale = .65, audio = "slam", tier = "heavy" },
    sig_flare = { symbol = "ember", bank = "pc_fx_fire", scatter = "trail", particle = "ember", scale = .9, audio = "fire", tier = "medium" },
}
local function basic(cue)
    return work[cue.clip] ~= nil or cue.clip == "attack" and not cue.skill
end

function M.Symbol(cue)
    if type(cue) ~= "table" then return end
    if not layer[cue.id] then return end
    if basic(cue) then return end
    if signatures[cue.clip] then return signatures[cue.clip].symbol end
    if cue.skill then
        local skill = require("palcraft/pal_skills").Skills[cue.skill]
        if not skill then return end
        if skill.faction == "shadow" or skill.faction == "lunar" then return skill.faction end
        if skill.heal then return "heal" end
        if cue.id == "windup" then return "aura" end
        if cue.clip == "guard" then return "guard" end
        return elements[skill.element] or (skill.beam and "bolt") or "slash"
    end
    return elements[cue.clip] or (cue.clip == "guard" and "guard")
        or ((cue.clip == "nature" or cue.clip == "grass") and "leaf")
        or ((cue.clip == "shadow" or cue.clip == "lunar" or cue.clip == "heal") and cue.clip or nil)
end

local particles = { chop = "chips", mine = "shards", tend = "petal", dig = "shards", pick = "petal", haul = "shards",
    fish = "splash", fire = "ember", ice = "frost", lightning = "spark", thunder = "spark",
    electric = "spark", bolt = "spark", shadow = "shadow_wisp", dark = "shadow_wisp", lunar = "frost",
    nature = "petal", grass = "petal", heal = "petal", rock = "shards", splash = "splash" }
local skin = { ember = "fire", frost = "ice", bolt = "bolt", shadow = "shadow", lunar = "lunar",
    heal = "heal", mist = "heal", leaf = "heal", grass = "heal", nature = "heal" }
local elemental = { fire = "fire", ice = "ice", bolt = "bolt", lightning = "bolt", thunder = "bolt", electric = "bolt",
    dark = "shadow", shadow = "shadow", lunar = "lunar", heal = "heal", nature = "heal", grass = "heal" }
local impact_scatter = { fire = "trail", ice = "snow_fall", bolt = "side_sparks", shadow = "vortex",
    lunar = "pollen", heal = "pollen" }

local function resolve(cue, symbol)
    if type(cue) ~= "table" or not layer[cue.id] then return {} end
    if basic(cue) then
        if cue.id ~= "impact" or cue.success == false then return {} end
        local clip = cue.clip
        local build, anim, scale, style = "pc_fx_chips", "work_chips", .65, nil
        if clip == "chop" then anim = cue.native_chop and "work_chips_light" or "work_chips"
        elseif clip == "mine" then
            build, anim = cue.material == "ice" and "pc_fx_frost" or cue.material == "lunar"
                and "pc_fx_shards_lunar" or "pc_fx_shards", "work_shards"
            style = cue.material
        elseif clip == "dig" then build, anim, scale, style = "pc_fx_shards", "soil_clods", .45, "soil"
        elseif clip == "pick" or clip == "tend" and not cue.watering then return {}
        elseif clip == "tend" then build, anim, scale = "pc_fx_splash", "watering", .45
        elseif clip == "haul" then build, anim, scale = "pc_fx_spark", "handoff", .35
        elseif clip == "fish" then build, anim, scale = "pc_fx_splash", "water_drop", .5
        elseif clip == "attack" then build, anim, scale = "pc_fx_spark", "side_sparks", .62 end
        local result = { { bank = "pc_fx_scatter", build = build, clip = anim,
            opts = { scale = scale, style = style, bloom = false, light = false, contact = true,
                directional = clip ~= "fish", ground_contact = clip == "dig" or clip == "fish" or clip == "tend" } } }
        if clip == "fish" then
            result[2] = { bank = "pc_fx_ground", build = "pc_fx_ground", clip = "ripple",
                opts = { ground = true, bloom = false, light = false, scale = .3, contact = true } }
        end
        return result
    end
    if not symbol then return {} end
    local skill = cue.skill and require("palcraft/pal_skills").Skills[cue.skill]
    local signature = signatures[cue.clip]
    local kind = skill and ((skill.heal and "heal") or skill.element or skill.faction) or cue.clip
    local element = elemental[kind] or skin[symbol]
    local particle = signature and signature.particle or particles[kind] or particles[symbol]
        or (skill and particles[skill.element]) or "spark"
    local result = {}
    local function ground(clip, loop)
        return { bank = "pc_fx_ground", build = "pc_fx_ground" .. (element and "_" .. element or ""),
            clip = clip, opts = { ground = true, loop = loop, bloom = false, light = false, element = element,
                scale = element and .92 or 1, duration = skill and skill.duration } }
    end
    local function scatter(clip, loop)
        return { bank = "pc_fx_scatter", build = "pc_fx_" .. particle, clip = clip,
            opts = { loop = loop, scale = element and .56 or .64, bloom = false, light = false, element = element,
                directional = not loop and clip ~= "fall",
                duration = skill and skill.duration } }
    end
    local guard = cue.clip == "guard" or (skill and skill.trigger == "aura")
    if guard then
        local edge = ground("rune_pre", true)
        edge.opts.bloom, edge.opts.light = false, false
        if cue.id == "windup" then edge.opts.duration = 1 end
        return { edge }
    end
    if cue.id == "windup" then
        return { ground("rune_pre", true) }
    end
    local slash = signature and signature.bank == "pc_fx_slash" or element == nil and symbol == "slash"
    local bank = signature and signature.bank or slash and "pc_fx_slash" or element and "pc_fx_" .. element or "pc_fx_burst"
    result[1] = ground(signature and signature.ground or element == "heal" and "ripple" or "shock", false)
    result[1].opts.scale = signature and .8 or .55
    result[1].opts.light = false
    result[2] = { bank = bank, build = bank, clip = "burst",
        opts = { directional = slash == true or bank == "pc_fx_fire", bloom = element ~= nil and element ~= "heal",
            light = element ~= nil and element ~= "heal", ground_contact = bank ~= "pc_fx_slash",
            element = element, scale = signature and signature.scale or 1 } }
    result[3] = scatter(signature and signature.scatter or impact_scatter[element] or "side_sparks", false)
    if cue.skill == "flame_combo" and cue.intensity == "light" then
        -- A low first bite leaves room for the heavier second contact.
        result[2].opts.scale, result[2].opts.light = .6, false
        result[3].opts.scale = .38
        table.remove(result, 1)
    end
    if signature and not signature.ground then table.remove(result, 1) end
    return result
end

-- Runtime callers pass the same symbol to the body slot and the world layers.
function M.Resolve(cue)
    return resolve(cue, M.Symbol(cue))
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
    if not active then return end
    -- Removing an aim marker synchronously fires its onremove listener.
    -- Detach the list before iterating so the following aura is not skipped.
    inst._pc_motion_auras = nil
    local keep = {}
    for _, fx in ipairs(active) do
        if include_guards ~= true and fx._pc_aura_kind == "guard" and (not fx.IsValid or fx:IsValid()) then
            keep[#keep+1] = fx
        else
            lifetime.Finish(fx)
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
    local signature = signatures[cue.clip]
    if signature then
        return signature.tier == "heavy" and "heavy" or signature.audio == "pounce" and "attack" or signature.audio
    end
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
    if basic(cue) then return false end
    local signature = signatures[cue.clip]
    return signature and (vocal or signature.tier == "heavy")
        or cue.heavy == true or cue.intensity == "heavy"
        or cue.skill == "despair_hammer" or cue.skill == "lunar_stomp" or cue.skill == "combo_slam"
end

local function cueSound(inst, target, cue)
    local sound, kind = M.Sound(cue)
    if cue.clip == "chop" and inst.pal_species and inst.pal_species.id == "pigman" then
        -- Unarmed work leaves the impact sound to the tree.
        sound = nil
    end
    if cue.id == "impact" and not basic(cue) and audio_ok and audio.PlayLayered then
        local signature = signatures[cue.clip]
        local profile = cue.interrupted and "interrupt" or cue.intensity == "heavy" and "combo_heavy"
            or signature and signature.audio or kind == "heavy" and "slam" or kind == "attack" and "cleave" or kind
        if audio.Profiles[profile] then
            -- The audio module owns voice budgets and cancellation of all three layers.
            audio.PlayLayered(inst, profile, { target = target })
            return
        end
    end
    local volume = cue.id == "windup" and .38 or kind == "bolt" and .28 or kind == "heavy" and .45 or .65
    if work[cue.clip] then volume = cue.clip == "chop" and .2 or .3 end
    playSound(cue.id == "impact" and target and target.SoundEmitter and target or inst, sound, volume)
    if cue.id == "windup" and heavyAction(cue, true) then
        playSound(inst, M.PersonalitySound(inst, "effort"), .24)
    end
end

local function contactCue(inst, cue)
    local hit = inst._pc_skill_contact
    if cue.id ~= "impact" or not hit or hit.skill ~= cue.skill or hit.target ~= cue.target
        or GetTime()-hit.time > .1 then return cue end
    local copy = {}
    for key, value in pairs(cue) do copy[key] = value end
    copy.intensity, copy.interrupted = hit.intensity, hit.interrupted
    return copy
end

local hit_colours = { fire = { .2, .07, .02 }, ice = { .05, .13, .2 }, bolt = { .2, .18, .04 },
    shadow = { .12, .04, .18 }, lunar = { .12, .17, .2 }, heal = { .06, .18, .08 } }
local function feedback(inst, target, cue)
    cueSound(inst, target, cue)
    if cue.id ~= "impact" then return end
    if work[cue.clip] or cue.healing or not target or not target.AnimState
        or not target.DoPeriodicTask then return end
    local old = target._pc_hit_flash
    if old then old.restore() end
    local adder = target.components and target.components.colouradder
    if not adder or not adder.PushColour or not adder.PopColour then
        -- Never create a networked component after pristine, or overwrite an
        -- unrelated additive colour on entities without a colouradder owner.
        return
    end
    local record = { started = GetTime() }
    local function restore()
        if target._pc_hit_flash ~= record then return end
        target._pc_hit_flash = nil
        if record.task then record.task:Cancel() end
        adder:PopColour("pc_hit_flash")
        for _, event in ipairs({ "onremove", "death", "entitysleep" }) do
            target:RemoveEventCallback(event, restore)
        end
    end
    record.restore = restore
    target._pc_hit_flash = record
    local colour = hit_colours[soundKind(cue)] or { .13, .11, .07 }
    local function smooth(x) x = math.max(0, math.min(1, x)) return x*x*(3-2*x) end
    local function update()
        if target.IsValid and not target:IsValid() then restore() return end
        local t = GetTime()-record.started
        if t >= .2 then restore() return end
        local energy = smooth(t/.033)*(1-smooth((t-.033)/.167))
        adder:PushColour("pc_hit_flash", colour[1]*energy, colour[2]*energy, colour[3]*energy, 0)
    end
    update()
    for _, event in ipairs({ "onremove", "death", "entitysleep" }) do target:ListenForEvent(event, restore) end
    record.task = target:DoPeriodicTask(FRAMES or 1/30, update)
end

local shake_tiers = {
    light = { .06, .03, .015, 8 }, medium = { .10, .02, .04, 12 }, heavy = { .16, .02, .08, 16 },
}
local function shake(inst, cue)
    if basic(cue) or cue.healing or cue.id ~= "impact" or not ShakeAllCameras or not CAMERASHAKE then return end
    local skill = cue.skill and require("palcraft/pal_skills").Skills[cue.skill]
    if cue.clip == "guard" or skill and (skill.heal or skill.friendly or skill.trigger == "aura") then return end
    local signature = signatures[cue.clip]
    local tier = heavyAction(cue) and "heavy" or signature and signature.tier
        or skill and (tonumber(skill.power) or 0) >= 1.4 and "medium" or "light"
    local row = shake_tiers[tier]
    if budget.Shake(row[1], tier) then
        ShakeAllCameras(CAMERASHAKE.VERTICAL, row[1], row[2], row[3], inst, row[4])
    end
end

local function valid(inst)
    return inst and (not inst.IsValid or inst:IsValid())
end

local function configureFX(fx, prefab, selection, opts, x, y, z)
    if not fx.Transform or not fx.ConfigureFX or (opts.loop and not fx.ListenForEvent) then return false end
    fx.Transform:SetPosition(x, y, z)
    if prefab == "pc_fx_glow_fx" then
        return fx:ConfigureFX(selection.bank, selection.build, selection.clip, opts)
    end
    return fx:ConfigureFX(selection.build, selection.clip, opts)
end

local function spawnFX(inst, selection, x, y, z, scale, offset, rotation, cue)
    local prefab = selection.bank == "pc_fx_ground" and "pc_fx_ground_fx"
        or selection.bank == "pc_fx_scatter" and "pc_fx_scatter_fx"
        or selection.bank == "pc_fx_slash" and "pc_fx_slash_fx" or "pc_fx_glow_fx"
    if not TheWorld or not TheWorld.ismastersim or not SpawnPrefab or not Prefabs or not Prefabs[prefab] then return end
    -- Decorative failures must not interrupt a skill or suppress its other layers.
    local created, fx = pcall(SpawnPrefab, prefab)
    if not created or not valid(fx) then return end
    local opts = {}
    for key, value in pairs(selection.opts or {}) do opts[key] = value end
    opts.scale, opts.y_offset, opts.owner = (opts.contact and 1 or scale) * (opts.scale or 1), opts.ground and 0 or offset, inst
    if opts.loop and not opts.worldspace then opts.attach = inst end
    opts.rotation = opts.directional and rotation or 0
    local ok, configured = pcall(configureFX, fx, prefab, selection, opts, x, y, z)
    if not ok or not configured then
        if valid(fx) and fx.Remove then fx:Remove() end
        return
    end
    if not valid(fx) then return end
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

local blast_events = { "newstate", "onremove", "death", "entitysleep", "enterlimbo" }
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

local function contactPoint(inst, target)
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
    local epic = target.HasTag and target:HasTag("epic")
    local large = epic or target.HasTag and target:HasTag("largecreature")
    local small = not large and target.HasTag and target:HasTag("smallcreature")
    local size = math.max(.65, math.min(1.35, .65 + math.min(radius, 1)*.7))
    if epic then size = 1.4
    elseif large then size = math.max(size, 1.16)
    elseif small then size = math.min(size, .76) end
    local reach = target == inst and 0 or math.min(1.4, radius*.85)
    local height = math.max(.25, math.min(1.15, .55*size + (size-1)*.55))
    return tx + dx/length*reach, ty + height, tz + dz/length*reach, size
end

function M.ImpactPosition(inst, target)
    local x, y, z = contactPoint(inst, target)
    return x, y, z
end

local function projectileLaunched(inst, shot)
    if not SpawnPrefab or not TheWorld or not TheWorld.ismastersim then return false end
    local skill_id, target = shot.skill, shot.target
    local skill = require("palcraft/pal_skills").Skills[skill_id]
    if not skill or not valid(target) then return end
    local element = elemental[skill.faction or skill.element]
    local fx = SpawnPrefab("pc_fx_projectile")
    if not fx then return false end
    local cue = { id = "impact", clip = "cast", skill = skill_id, target = target }
    local scale = M.Size(inst)
    local ok, launched = pcall(fx.Launch, fx, inst, target, {
        element=element, scale=scale*.8, duration=shot.duration })
    if not ok or not launched then fx:Remove() return end
    local sounds = M.Sounds[soundKind(cue)]
    playSound(inst, sounds.windup, .45)
    local x, y, z = inst.Transform:GetWorldPosition()
    spawnFX(inst, { bank = "pc_fx_scatter", build = "pc_fx_" .. (particles[skill.element or skill.faction] or "spark"),
        clip = "trail", opts = { scale = .4, bloom = false, light = false, element = element, directional = true } },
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
    return spawnFX(inst, { bank = "pc_fx_scatter", build = "pc_fx_shards", clip = "soil_clods",
        opts = { scale = scale or .16, style = "soil", bloom = false, light = false } }, x, 0, z, 1, 0, 0, { id = "dust" })
end

local function advancingBlast(inst, cue, selections, ax, ay, az, dx, dz, scale, offset, rotation, contact)
    cancelBlast(inst)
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
        if first then spawnFX(inst, selections[2], x, y, z, scale * size, lift, rotation, cue) end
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
    for _, row in ipairs({ { .08, 1.4, .75 }, { .16, 2.0, .6 } }) do
        local delay, distance, size = unpack(row)
        active.tasks[#active.tasks + 1] = inst:DoTaskInTime(delay, function()
            if inst._pc_motion_blast ~= active then return end
            if not valid(inst) or not valid(TheWorld) then cancelBlast(inst) return end
            if not stage(distance, size, false, delay == .16) then return end
            if delay == .16 then cancelBlast(inst) end
        end)
    end
end

local function worldFX(inst, cue, symbol)
    if not TheWorld or not TheWorld.ismastersim or not SpawnPrefab or not inst.Transform
        or (inst.IsValid and not inst:IsValid()) or (inst.IsAsleep and inst:IsAsleep()) then return end
    local selections = resolve(cue, symbol)
    local guard = cue.id == "impact" and selections[1] and selections[1].opts.loop == true
    -- A previous shot arriving cannot cut short a later cast's telegraph.
    if not cue.arrived then M.Finish(inst, guard == true) end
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
        local remaining = require("palcraft/motion_timeline").TimeToImpact(inst)
        -- Full-area previews use the live caster and target on every client.
        -- Only a single-target signature uses a small stationary aim mark.
        local ring = { bank = "pc_fx_ground", build = "pc_fx_ground", clip = "rune_loop",
            opts = { ground = true, loop = true, worldspace = true, telegraph = true,
                area_skill = skill and skill.radius and skill.id, area_target = target,
                scale = radius/(224*1.05/300), duration = math.max(.3,remaining+.08) } }
        local cx, cz = skill and skill.friendly and ax or tx, skill and skill.friendly and az or tz
        local map = TheWorld.Map
        if map and map:IsPassableAtPoint(cx, 0, cz) then
            spawnFX(inst, ring, cx, 0, cz, 1, 0, 0, cue)
        end
    end
    local anchor = cue.id == "impact" and not guard and target or inst
    if not anchor or not anchor.Transform or (anchor.IsValid and not anchor:IsValid()) then anchor = inst end
    local x, y, z = anchor.Transform:GetWorldPosition()
    if basic(cue) and cue.clip == "fish" and target then
        -- Fishing targets are ponds, not a broad curtain above the pet. Prefer
        -- the live bobber; field work without one uses the near shore contact.
        local mem = inst.sg and inst.sg.statemem
        local rod = mem and mem.rod and mem.rod.components and mem.rod.components.fishingrod
        local bobber = rod and rod.bobber
        if bobber and valid(bobber) and bobber.Transform then x, y, z = bobber.Transform:GetWorldPosition()
        else
            local reach = target.GetPhysicsRadius and target:GetPhysicsRadius(.5) or .5
            x, z = tx-dx/length*math.min(1.4, reach), tz-dz/length*math.min(1.4, reach)
        end
    end
    local contact
    if cue.id == "impact" and not guard and target then
        local cx, cy, cz, size = contactPoint(inst, target)
        contact = { x = cx, y = cy, z = cz, tx = tx, tz = tz, size = size }
    end
    if anchor == inst then
        if cue.id == "impact" and not guard and length > 0 and not (skill and skill.friendly) then
            x, z = x+dx/length*.65*scale, z+dz/length*.65*scale
        end
    end
    if not guard and heavyImpact(cue) and signatures[cue.clip] and signatures[cue.clip].advance and #selections >= 3 then
        advancingBlast(inst, cue, selections, ax, ay, az, dx/length, dz/length, scale, offset, rotation, contact)
    else
        for _, selection in ipairs(selections) do
            if selection.opts.ground then
                spawnFX(inst, selection, x, 0, z, scale, 0, rotation, cue)
            elseif selection.opts.ground_contact then
                spawnFX(inst, selection, x, .025, z, scale, 0, rotation, cue)
            elseif contact then
                local fit = cue.skill and math.sqrt(scale*contact.size) or scale
                spawnFX(inst, selection, contact.x, contact.y, contact.z, fit, 0, rotation, cue)
            else spawnFX(inst, selection, x, y, z, scale, offset, rotation, cue) end
        end
    end
    feedback(inst, target, cue)
    shake(anchor, cue)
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
    return spawnFX(inst, { bank = "pc_fx_scatter", build = "pc_fx_petal", clip = "pollen",
        opts = { scale = .32, bloom = false, light = false, element = "heal", attach = inst } },
        x, y, z, M.Size(inst), 0, 0, { id = "joy" })
end

local rituals = {
    capture = { element = "heal", motes = "petal", clip = "vortex", ritual = "capture", scale = .85,
        sound = "dontstarve/common/staff_dissassemble" },
    release = { element = "heal", motes = "petal", clip = "pollen", ritual = "release", scale = 1,
        sound = "dontstarve/common/staffteleport" },
    evolve = { element = "heal", motes = "spark", clip = "fall", ritual = "evolve", scale = 1.25,
        mote_alpha = .62,
        sound = "dontstarve/common/together/moonbase/moonstaff_place" },
    rift_shadow = { element = "shadow", motes = "shadow_wisp", clip = "vortex", ritual = "rift", scale = 1.35, shake = true,
        sound = "dontstarve/sanity/shadow_heart" },
    rift_lunar = { element = "lunar", motes = "frost", clip = "vortex", ritual = "rift", scale = 1.35, shake = true,
        sound = "dontstarve/common/together/moonbase/moonstaff_place" },
}

function M.PlayRitual(inst, kind, scene)
    local ritual = rituals[kind]
    if not ritual or not valid(inst) or not inst.Transform or not SpawnPrefab
        or not TheWorld or not TheWorld.ismastersim then return false end
    local pillar = SpawnPrefab("pc_fx_ritual")
    if not pillar then return false end
    local anchor = scene and inst or nil
    local function track(fx)
        if scene and fx then scene.parts[#scene.parts+1] = fx end
        return fx
    end
    track(pillar)
    local x, y, z = inst.Transform:GetWorldPosition()
    local size = M.Size(inst) * ritual.scale
    pillar.Transform:SetPosition(x, y, z)
    if not pillar.ConfigureFX or not pillar:ConfigureFX(ritual.element, { attach = anchor,
            scale = size, clip = ritual.ritual, bloom = true, light = true }) then
        pillar:Remove()
        return false
    end
    -- Independent lifetime lets capture complete even when its source is removed.
    -- Evolve's authored rune already gathers over .9s with its rising halo.
    local ground = kind ~= "evolve" and track(SpawnPrefab("pc_fx_ground_fx")) or nil
    if ground then
        ground.Transform:SetPosition(x, y, z)
        if not ground.ConfigureFX or not ground:ConfigureFX("pc_fx_ground_" .. ritual.element, "rune_pre",
            { attach = anchor, scale = size*1.15, loop = true, duration = scene and .45 or .9, element = ritual.element,
                bloom = false, light = false }) then ground:Remove() end
    end
    local function driftingMotes()
        local motes = track(SpawnPrefab("pc_fx_scatter_fx"))
        if not motes then return end
        motes.Transform:SetPosition(x, y+.12, z)
        if not motes.ConfigureFX or not motes:ConfigureFX("pc_fx_" .. ritual.motes, ritual.clip,
            { attach = anchor, scale = size*.8, element = ritual.element, alpha = ritual.mote_alpha or .7,
                bloom = false, light = false }) then motes:Remove() end
    end
    local function crest()
        if not valid(pillar) then return end
        if pillar.Rebase then pillar:Rebase() end
        driftingMotes()
        playSound(pillar, ritual.sound, .6)
        if ritual.shake and ShakeAllCameras and CAMERASHAKE and budget.Shake(.1, "medium") then
            ShakeAllCameras(CAMERASHAKE.VERTICAL, .1, .02, .04, pillar, 12)
        end
    end
    if scene then scene.onreveal = crest
    elseif kind == "evolve" then pillar:DoTaskInTime(require("palcraft/evolution_scene").evolve.reveal, crest)
    else crest() end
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
    if hit.projectile then
        local cue = { id="impact", clip="cast", skill=hit.skill, target=hit.target,
            arrived=true, intensity=hit.intensity, interrupted=hit.interrupted }
        return worldFX(inst, cue, M.Symbol(cue))
    end
    if hit.primary then
        inst._pc_skill_contact = { skill = hit.skill, target = hit.target, intensity = hit.intensity,
            interrupted = hit.interrupted, time = GetTime() }
        return
    end
    local mem = inst.sg and inst.sg.statemem
    inst:PushEvent("pal_motion_cue", { id = "hit", clip = "cast", skill = hit.skill,
        target = hit.target, hit = hit.hit, recipient = true, healing = hit.healing, intensity = hit.intensity,
        interrupted = hit.interrupted, finishing = mem and mem.target == hit.target and hit.intensity == "heavy" })
end

local function recipientFX(inst, cue)
    local target = cue.target
    if not valid(target) or not target.Transform then return end
    local copy = {}
    for key, value in pairs(cue) do copy[key] = value end
    copy.id = "impact"
    local x, y, z, size = contactPoint(inst, target)
    local ax, _, az = inst.Transform:GetWorldPosition()
    local tx, _, tz = target.Transform:GetWorldPosition()
    local rotation = (tx-ax)^2+(tz-az)^2 > .000001 and math.deg(math.atan2(az-tz, tx-ax))
        or inst.Transform:GetRotation()
    if cue.healing then
        spawnFX(inst, { bank = "pc_fx_scatter", build = "pc_fx_petal", clip = "pollen",
            opts = { scale = .35, alpha = .3, bloom = false, light = false } }, x, y, z, size, 0, rotation, copy)
    else
        local skill = require("palcraft/pal_skills").Skills[cue.skill]
        local kind = skill and (skill.element or skill.faction)
        local particle = particles[kind] or "spark"
        local clip = kind == "fire" and "trail" or "side_sparks"
        spawnFX(inst, { bank = "pc_fx_scatter", build = "pc_fx_" .. particle, clip = clip,
            opts = { scale = cue.finishing and .7 or .46, bloom = false, light = false,
                directional = true } }, x, y, z, size, 0, rotation, copy)
        if cue.finishing then
            spawnFX(inst, { bank = "pc_fx_burst", build = "pc_fx_burst", clip = "burst",
                opts = { scale = .34, bloom = false, light = false, directional = true } }, x, y, z, size, 0, rotation, copy)
        end
    end
    feedback(inst, target, copy)
    if cue.finishing then shake(target, copy) end
end

local heavy_steps = {
    beefalo = "dontstarve/beefalo/walk", rook = "dontstarve/creatures/rocklobster/footstep",
    leif = "dontstarve/creatures/leif/footstep", rocky = "dontstarve/creatures/rocklobster/footstep",
}
local wing_steps = { bee = "dontstarve/bee/bee_takeoff", butterfly = "dontstarve/birds/flyin",
    moonmoth = "dontstarve/birds/flyin", crow = "dontstarve/birds/flyin", cave_bat = "dontstarve/creatures/bat/flap" }
function M.Stride(inst, running)
    local id = inst.pal_species and inst.pal_species.id
    if require("palcraft/appearance").IsHound(id) then
        if PlayFootstep then PlayFootstep(inst, running and .12 or .07) end
    elseif heavy_steps[id] then
        playSound(inst, heavy_steps[id], .16)
        if running then M.Dust(inst, .1) end
    elseif wing_steps[id] then playSound(inst, wing_steps[id], .045) end
end

function M.OnCue(inst, cue)
    if not inst or type(cue) ~= "table" then return end
    if not layer[cue.id] or cue.success == false then return end
    if cue.id == "impact" and cue.projectile then
        reset(inst)
        M.Finish(inst)
        return
    end
    cue = contactCue(inst, cue)
    if basic(cue) then
        reset(inst)
        if cue.clip == "tend" then
            local copy = {}
            for key, value in pairs(cue) do copy[key] = value end
            local mem = inst.sg and inst.sg.statemem
            copy.watering = cue.watering == true or mem and mem.kind == "water" and mem.applied == true
            cue = copy
        end
        if cue.clip == "chop" and TheWorld then trees.Impact(inst, cue) end
        worldFX(inst, cue)
        return
    end
    local symbol = M.Symbol(cue)
    if not symbol then return end
    local key = layer[cue.id]
    if inst.AnimState then
        reset(inst)
        inst.AnimState:OverrideSymbol(key, "pc_motion_fx", symbol)
        inst._pc_motion_fx = key
    end
    if cue.recipient then recipientFX(inst, cue)
    else worldFX(inst, cue, symbol) end
end

-- Do not propagate a renderer failure through the gameplay event dispatcher.
local function visual(handler)
    return function(inst, data)
        local ok, err = pcall(handler, inst, data)
        if not ok then print("[Pal-Craft] presentation: "..tostring(err)) end
    end
end

local cueEvent, hitEvent, flightEvent = visual(M.OnCue), visual(M.SkillHit), visual(projectileLaunched)
function M.Bind(inst)
    inst:ListenForEvent("pal_motion_cue", cueEvent)
    inst:ListenForEvent("pal_skill_hit", hitEvent)
    inst:ListenForEvent("pal_projectile_launched", flightEvent)
    -- A subsequent miss must not inherit a previous success on the same clip.
    inst:ListenForEvent("newstate", reset)
    inst:ListenForEvent("newstate", M.Finish)
    inst:ListenForEvent("enterlimbo", function(pet)
        reset(pet)
        M.Finish(pet, true)
    end)
    if inst.pal_species and inst.pal_species.id == "pigman" then
        inst:ListenForEvent("newstate", trees.Cancel)
        inst:ListenForEvent("entitysleep", trees.Cancel)
        inst:ListenForEvent("onremove", trees.Cancel)
    end
end

return M
