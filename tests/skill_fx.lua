local H, S = require("harness"), require("support")
local effects = require("palcraft/motion_effects")
local skills = require("palcraft/pal_skills")

local function register()
    if Prefabs then return end
    TheNet.IsDedicated = function() return false end
    Prefabs = {}
    for _, def in ipairs({ dofile("scripts/prefabs/pc_fx_myth.lua") }) do Prefabs[def.name] = def end
    local create = CreateEntity
    CreateEntity = function()
        local fx = create()
        fx.entity.AddNetwork = function() fx.network = true end
        fx.entity.SetParent = function(_, parent) fx.parent = parent end
        local anim = fx.AnimState
        anim.SetOrientation = function(_, value) fx.orientation = value end
        anim.SetLayer = function(_, value) fx.layer = value end
        anim.SetSortOrder = function(_, value) fx.sort = value end
        local play = anim.SetBankAndPlayAnimation
        anim.SetBankAndPlayAnimation = function(a, bank, clip, loop)
            play(a, bank, clip, loop)
            fx.looping = loop
        end
        return fx
    end
end

local function createFX(name)
    register()
    local fx = assert(Prefabs[name], name).fn()
    fx.prefab = name
    return fx
end

local function capture()
    register()
    local spawned = {}
    SpawnPrefab = function(name)
        local inst = createFX(name)
        spawned[#spawned+1] = inst
        return inst
    end
    return spawned
end

local function visual(fx)
    H.equal(fx:IsValid(), true)
    H.equal(fx.network, true)
    if fx._pc_kind ~= "scatter" then return fx end
    S.runTasks(fx) -- A single deferred update consumes the replicated scatter state.
    local child = assert(fx._pc_visual)
    H.equal(child.network, nil) H.equal(child.parent, fx.entity)
    return child
end

H.test("World FX: every skill and work cue resolves to a native whitelisted tuple", function()
    local actor = S.entity("buddy")
    local spawned = capture()
    local byBank = { pc_fx_ground="pc_fx_ground_fx", pc_fx_slash="pc_fx_slash_fx", pc_fx_scatter="pc_fx_scatter_fx" }
    local function check(cue)
        local selections = effects.Resolve(cue)
        local basic = ({ chop=true,mine=true,tend=true,dig=true,pick=true,haul=true,fish=true,attack=true })[cue.clip] and not cue.skill
        local quiet = basic and (cue.id == "windup" or cue.clip == "pick" or cue.clip == "tend")
        H.equal(#selections == 0, quiet == true)
        local before = #spawned
        effects.OnCue(actor, cue)
        local skill = cue.skill and skills.Skills[cue.skill]
        local telegraph = cue.id == "windup" and skill and skill.radius and 1 or 0
        H.equal(#spawned-before, #selections + telegraph)
        before = before + telegraph
        if telegraph > 0 then
            local aim = spawned[before]
            H.equal(aim.prefab, "pc_fx_ground_fx") H.equal(aim._pc_preview:value(), true)
            H.equal(aim._pc_area_source:value(), actor)
            aim:Remove()
        end
        for i, row in ipairs(selections) do
            local fx = spawned[before+i]
            H.equal(fx.prefab, byBank[row.bank] or "pc_fx_glow_fx")
            H.equal(fx._pc_owner, actor)
            local shown = visual(fx)
            H.equal(shown.bank, row.bank)
            H.equal(shown.build, row.build)
            local expected = row.clip
            if row.opts.directional and ({work_chips=true,work_chips_light=true,work_shards=true,side_sparks=true,burst2=true,trail=true})[row.clip] then expected = expected .. "_d0" end
            H.equal(shown.animation, expected)
            fx:Remove()
        end
        H.equal(actor._pc_motion_auras, nil)
        S.advance(.26) -- Test each selection outside the previous effect budget window.
    end
    for _, kind in ipairs({ "chop", "mine", "tend", "dig", "pick", "fish", "attack",
        "haul", "fire", "ice", "lightning", "shadow", "lunar", "heal", "nature", "grass", "guard" }) do
        check({ id = "impact", clip = kind })
        check({ id = "windup", clip = kind })
    end
    for _, id in ipairs(skills.Ordered) do
        check({ id = "impact", clip = "cast", skill = id })
        check({ id = "windup", clip = "cast", skill = id })
    end
    H.equal(#effects.Resolve({ id = "impact", clip = "unknown" }), 0)
    H.equal(#effects.Resolve({ id = "impact", skill = "unknown" }), 0)
    H.equal(#effects.Resolve({ id = "miss", clip = "attack" }), 0)
    H.equal(#effects.Resolve(nil), 0)
end)

H.test("World FX: independent elemental silhouettes compose ground, main and dense scatter", function()
    local expectations = {
        { "fire", "pc_fx_fire", "pc_fx_ember" },
        { "ice", "pc_fx_ice", "pc_fx_frost" },
        { "lightning", "pc_fx_bolt", "pc_fx_spark" },
        { "shadow", "pc_fx_shadow", "pc_fx_shadow_wisp" }, { "lunar", "pc_fx_lunar", "pc_fx_frost" },
        { "heal", "pc_fx_heal", "pc_fx_petal" },
        { "nature", "pc_fx_heal", "pc_fx_petal" },
    }
    for _, row in ipairs(expectations) do
        local chosen = effects.Resolve({ id = "impact", clip = row[1] })
        if row[1] == "dig" or row[1] == "pick" or row[1] == "fish" then
            H.equal(#chosen, 1)
            H.equal(chosen[1].bank, "pc_fx_scatter") H.equal(chosen[1].build, row[3])
        else
            H.equal(#chosen, 3)
            H.equal(chosen[1].bank, "pc_fx_ground") H.equal(chosen[1].clip, (row[1] == "heal" or row[1] == "nature") and "ripple" or "shock")
            H.equal(chosen[1].opts.ground, true)
            H.equal(chosen[2].build, row[2]) H.equal(chosen[2].clip, "burst")
            H.equal(chosen[3].build, row[3]) H.equal(chosen[3].bank, "pc_fx_scatter")
        end
    end
    for _, row in ipairs({ { "void_raid", "shadow" }, { "enlightened_beam", "lunar" } }) do
        local chosen = effects.Resolve({ id = "impact", clip = "cast", skill = row[1] })[2]
        H.equal(chosen.build, row[1] == "void_raid" and "pc_fx_shadow" or "pc_fx_lunar")
        local windup = effects.Resolve({ id = "windup", clip = "cast", skill = row[1] })[1]
        H.equal(windup.build, "pc_fx_ground_" .. row[2]) H.equal(windup.opts.loop, true)
    end
end)

H.test("World FX: OnCue spawns at the target, retains body cues and does not change gameplay", function()
    local pet, target = S.entity("buddy"), S.entity("target")
    target.Transform:SetPosition(4, 0, 7)
    local spawned = capture()
    local before = next(target.components)
    effects.OnCue(pet, { id = "impact", clip = "mine", target = target })
    H.equal(#spawned, 1)
    H.near(spawned[1].x, 4-4/math.sqrt(65)*.425) H.near(spawned[1].z, 7-7/math.sqrt(65)*.425)
    local shards = visual(spawned[1])
    H.equal(shards.bank, "pc_fx_scatter") H.equal(shards.animation, "work_shards_d1")
    H.equal(pet.overrides.slot_impact, nil)
    H.equal(next(target.components), before)
    H.equal(next(spawned[1].components), nil)
end)

H.test("World FX: removed targets and windup use a bounded companion offset", function()
    local pet, target = S.entity("buddy"), S.entity("gone")
    pet.Transform:SetPosition(2, 0, 3)
    target:Remove()
    local spawned = capture()
    effects.OnCue(pet, { id = "impact", clip = "attack", target = target })
    H.near(spawned[1].x, 2.65) H.equal(spawned[1].z, 3)
    effects.OnCue(pet, { id = "windup", clip = "attack" })
    H.equal(#spawned, 1)
    local sparks = visual(spawned[1])
    H.equal(sparks.bank, "pc_fx_scatter")
    H.equal(sparks.animation, "side_sparks_d0")
end)

H.test("World FX: client, missing world, missing spawn and sleeping actors degrade gracefully", function()
    local pet = S.entity("buddy")
    local spawned = capture()
    local cue = { id = "impact", clip = "attack" }
    TheWorld.ismastersim = false
    effects.OnCue(pet, cue)
    H.equal(#spawned, 0)
    TheWorld = nil
    effects.OnCue(pet, cue)
    effects.OnCue({}, cue)
    effects.OnCue(nil, cue)
    effects.OnCue(pet, nil)
    H.equal(#spawned, 0)
    TheWorld = { ismastersim = true }
    SpawnPrefab = nil
    effects.OnCue(pet, cue)
    local attempts = 0
    SpawnPrefab = function() attempts = attempts + 1 end
    effects.OnCue(pet, cue)
    H.equal(attempts, 1)
    pet.IsAsleep = function() return true end
    effects.OnCue(pet, cue)
    H.equal(attempts, 1)
end)

H.test("World FX: missing decorations never suppress body slots or other effect layers", function()
    local actor = S.entity("caster")
    local spawned = capture()
    local registry = Prefabs
    local cue = { id = "impact", clip = "fire" }
    Prefabs = nil
    effects.OnCue(actor, cue)
    H.equal(#spawned, 0)
    H.equal(actor.overrides.slot_impact.build, "pc_motion_fx")
    H.equal(actor.overrides.slot_impact.source, effects.Symbol(cue))
    Prefabs = registry
    Prefabs.pc_fx_glow_fx = nil
    effects.OnCue(actor, cue)
    H.equal(#spawned, 2)
    H.equal(visual(spawned[1]).animation, "shock")
    H.equal(visual(spawned[2]).build, "pc_fx_ember")
    H.equal(actor.overrides.slot_impact.build, "pc_motion_fx")
end)

H.test("World FX: partial creation and rejected configuration leave no listeners or fallback", function()
    local actor = S.entity("caster")
    capture()
    for _, mode in ipairs({ "spawn_error", "missing_transform", "missing_method", "reject", "error" }) do
        local attempts, fx, configured = 0
        SpawnPrefab = function(name)
            attempts = attempts + 1
            if mode == "spawn_error" then error("factory failed") end
            fx = createFX(name)
            local configure = fx.ConfigureFX
            if mode == "missing_transform" then fx.Transform = nil
            elseif mode == "missing_method" then fx.ConfigureFX = nil
            else
                function fx:ConfigureFX(...)
                    configured = configure(self, ...)
                    if mode == "error" then error("incomplete decoration") end
                    return false
                end
            end
            return fx
        end
        effects.OnCue(actor, { id = "windup", clip = "fire" })
        H.equal(attempts, 1)
        if mode ~= "spawn_error" then H.equal(fx:IsValid(), false) end
        if mode == "error" or mode == "reject" then H.equal(configured, true) end
        H.equal(actor._pc_motion_auras, nil)
        H.equal(actor.overrides.slot_charge.build, "pc_motion_fx")
        for _, event in ipairs({ "onremove", "death", "entitysleep", "enterlimbo" }) do
            H.equal(#(actor.listeners[event] or {}), 0)
        end
    end
end)

H.test("World FX: exhausted scatter budget releases a denied proxy without retry", function()
    local actor, spawned = S.entity("worker"), capture()
    local cue = { id = "impact", clip = "mine" }
    for i = 1, 19 do effects.OnCue(actor, cue) end
    H.equal(#spawned, 19)
    H.equal(spawned[18]:IsValid(), true) H.equal(spawned[19]:IsValid(), false)
    for _, fx in ipairs(spawned) do if fx:IsValid() then fx:Remove() end end
    S.advance(.21)
    effects.OnCue(actor, cue)
    H.equal(#spawned, 20)
    H.equal(visual(spawned[20]).build, "pc_fx_shards")
end)

H.test("World FX: prefab is nonpersistent and animover or timeout removes it", function()
    local first, second = createFX("pc_fx_glow_fx"), createFX("pc_fx_ground_fx")
    H.equal(first:HasTag("FX"), true) H.equal(first:HasTag("NOCLICK"), true)
    H.equal(first.persists, false)
    H.equal(first:ConfigureFX("pc_fx_fire", "pc_fx_fire", "burst"), true)
    H.equal(first:ConfigureFX("bad", "pc_fx_fire", "burst"), false)
    H.equal(first:ConfigureFX(nil, nil, "burst"), false)
    H.equal(first:ConfigureFX("pc_fx_fire", "pc_fx_fire", "unknown"), false)
    H.equal(first:ConfigureFX("pc_fx_fire", "pc_fx_ice", "burst"), false)
    first:PushEvent("animover")
    H.equal(first:IsValid(), false)
    S.advance(2.51)
    S.runTasks(second)
    H.equal(second:IsValid(), false)
    TheWorld.ismastersim = false
    for _, name in ipairs({ "pc_fx_ground_fx", "pc_fx_glow_fx", "pc_fx_slash_fx", "pc_fx_scatter_fx" }) do
        local client = createFX(name)
        H.equal(client.ConfigureFX, nil) H.equal(client.FinishFX, nil)
        H.equal(client._pc_timeout, nil)
        if name == "pc_fx_scatter_fx" then S.runTasks(client) end
        H.equal(#client.tasks, 0)
    end
end)

H.test("World FX: ground native orientation, bloom and light override are guarded", function()
    local old_orientation, old_layer = ANIM_ORIENTATION, LAYER_BACKGROUND
    ANIM_ORIENTATION, LAYER_BACKGROUND = { OnGround = 7 }, 2
    local fx = createFX("pc_fx_ground_fx")
    fx.Transform:SetPosition(3, 0, 4)
    assert(fx:ConfigureFX("pc_fx_ground_fire", "shock",
        { ground = true, bloom = true, light = 2, scale = .7, y_offset = .2 }))
    H.equal(fx.orientation, 7) H.equal(fx.layer, 2) H.equal(fx.sort, 3)
    H.equal(fx.bloom, "shaders/anim.ksh") H.near(fx.light_override, .52)
    H.near(fx.scale, .7) H.near(fx.y, 0) -- Ground decals stay on the ground, even with a lift.
    fx.AnimState.SetOrientation, fx.AnimState.SetBloomEffectHandle = nil, nil
    assert(fx:ConfigureFX("pc_fx_ground_fire", "shock", { ground = true, bloom = true, light = false }))
    H.near(fx.light_override, .52) H.near(fx.y, 0) H.equal(fx._pc_lit:value(), false)
    local glow = createFX("pc_fx_glow_fx")
    glow.AnimState.SetBloomEffectHandle = nil
    assert(glow:ConfigureFX("pc_fx_fire", "pc_fx_fire", "burst", { bloom = true, y_offset = .2 }))
    H.near(glow.light_override, .52) H.near(glow.y, .2)
    assert(glow:ConfigureFX("pc_fx_fire", "pc_fx_fire", "burst", { light = false }))
    H.near(glow.light_override, 0) H.near(glow.y, 0) H.equal(glow.lit, false)
    ANIM_ORIENTATION, LAYER_BACKGROUND = old_orientation, old_layer
end)

H.test("World FX: slash and glow preserve all softened skill tails with restrained light", function()
    local seconds = { pc_fx_slash=.6, pc_fx_burst=1, pc_fx_fire=1.6, pc_fx_ice=1.6,
        pc_fx_bolt=1, pc_fx_shadow=1.6, pc_fx_lunar=1.8, pc_fx_heal=2 }
    for bank, duration in pairs(seconds) do
        local slash = bank == "pc_fx_slash"
        local fx = createFX(slash and "pc_fx_slash_fx" or "pc_fx_glow_fx")
        local opts = { bloom=true,flip=true,scale=.7 }
        if slash then H.equal(fx:ConfigureFX(bank, "burst", opts), true)
        else H.equal(fx:ConfigureFX(bank, bank, "burst", opts), true) end
        H.near(fx._pc_soft_duration:value(), duration)
        H.near(fx.light_override, .52)
        H.near(fx.scale, .7) H.equal(fx.anim_scale[1], -1) H.equal(fx.anim_scale[2], 1)
        S.advance(duration) S.runTasks(fx)
        H.equal(fx:IsValid(), true)
        S.advance(.11) S.runTasks(fx)
        H.equal(fx:IsValid(), false)
    end
end)

H.test("World FX: left/right and diagonal attacks orient slash and cone toward target", function()
    local pet, target = S.entity("buddy"), S.entity("target")
    local spawned = capture()
    target.Transform:SetPosition(-4, 0, 4)
    effects.OnCue(pet, { id = "impact", clip = "attack", target = target })
    H.equal(#spawned, 1)
    H.equal(visual(spawned[1]).animation, "side_sparks_d3")
    H.near(spawned[1].scale, .62) H.near(spawned[1].rotation, 0)
    target.Transform:SetPosition(4, 0, 0)
    effects.OnCue(pet, { id = "impact", clip = "chop", target = target })
    H.equal(visual(spawned[2]).animation, "work_chips_d0")
    H.near(spawned[2].rotation, 0) H.near(spawned[2].scale, .65)
end)

H.test("World FX: small/medium/large/boss sizes and growth change scale and anchor", function()
    local previous = 0
    for _, class in ipairs({ "small", "medium", "large", "boss" }) do
        local pet = S.entity("buddy")
        pet.pal_species = { size = class }
        local spawned = capture()
        effects.OnCue(pet, { id = "impact", clip = "fire" })
        assert(spawned[2].scale > previous)
        previous = spawned[2].scale
        assert(spawned[2].y > 0) H.near(spawned[1].y, 0)
    end
    local pet = S.entity("cub")
    pet.pal_species, pet._pc_appearance = { mark_height = 1.5 }, { scale = .72 }
    local scale = effects.Size(pet)
    H.near(scale, .7*.72)
end)

H.test("World FX: local orbit preserves its phase through fade and releases its network owner", function()
    local owner, fx = S.entity("owner"), createFX("pc_fx_scatter_fx")
    H.equal(fx:ConfigureFX("bad", "orbit_pre"), false)
    H.equal(fx:ConfigureFX("pc_fx_frost", "unknown"), false)
    H.equal(fx:ConfigureFX("pc_fx_frost", "burst1", { loop = true }), false)
    assert(fx:ConfigureFX("pc_fx_frost", "orbit_pre", { loop = true, owner = owner }))
    local motes = visual(fx)
    H.equal(motes.animation, "orbit_pre") H.equal(motes.looping, false)
    motes:PushEvent("animover")
    H.equal(motes.animation, "orbit_loop") H.equal(motes.looping, true)
    H.equal(fx:FinishFX("burst1"), false)
    H.equal(fx:FinishFX("orbit_pst"), true) H.equal(fx:FinishFX(), false)
    H.equal(fx._pc_clip:value(), "orbit_pst")
    H.equal(visual(fx), motes) H.equal(motes.animation, "orbit_loop")
    local fade = assert(motes._pc_orbit_fade_task)
    S.advance(.30) fade.fn(motes)
    H.near(motes.tint[4], .5)
    S.advance(.31) fade.fn(motes)
    H.equal(motes.hidden, true) H.equal(fx._pc_visual, nil)
    S.advance(.10) S.runTasks(fx) H.equal(fx:IsValid(), false)
    for _, event in ipairs({ "onremove", "death", "entitysleep", "enterlimbo" }) do H.equal(#owner.listeners[event], 0) end
    local ground = createFX("pc_fx_ground_fx")
    assert(ground:ConfigureFX("pc_fx_ground_lunar", "rune_pre", { loop = true }))
    ground:PushEvent("animover") H.equal(ground.animation, "rune_loop")
    ground:PushEvent("animover") H.equal(ground:IsValid(), true)
    H.equal(ground:FinishFX("rune_pst"), true) H.equal(ground.animation, "rune_pst")
    S.advance(.71) S.runTasks(ground) H.equal(ground:IsValid(), false)
end)

H.test("World FX: hard timeout, owner removal/death/sleep and reconfiguration leave no aura", function()
    for _, event in ipairs({ "onremove", "death", "entitysleep", "enterlimbo" }) do
        local owner, fx = S.entity("owner"), createFX("pc_fx_scatter_fx")
        assert(fx:ConfigureFX("pc_fx_ember", "orbit_pre", { loop = true, owner = owner }))
        local child = visual(fx)
        owner:PushEvent(event) H.equal(fx:IsValid(), false)
        H.equal(child.hidden, true) H.equal(child.parent, nil)
        for _, name in ipairs({ "onremove", "death", "entitysleep", "enterlimbo" }) do H.equal(#owner.listeners[name], 0) end
    end
    local fx, old, nextowner = createFX("pc_fx_ground_fx"), S.entity("old"), S.entity("next")
    assert(fx:ConfigureFX("pc_fx_ground", "rune_pre", { loop = true, owner = old, duration = 99 }))
    H.equal(fx:ConfigureFX("pc_fx_fire", "burst", { loop = true }), false)
    H.equal(fx:ConfigureFX("pc_fx_ground", "shock", { loop = true }), false)
    assert(fx:ConfigureFX("pc_fx_ground", "rune_loop", { loop = true, owner = nextowner }))
    old:PushEvent("death") H.equal(fx:IsValid(), true)
    fx._pc_autofinish:Cancel()
    S.advance(6.01) S.runTasks(fx) H.equal(fx:IsValid(), false)
    H.equal(#nextowner.listeners.death, 0)
end)

H.test("World FX: impact/state changes finish windup and guard shields are bounded", function()
    local pet = S.entity("buddy")
    local spawned = capture()
    effects.Bind(pet)
    effects.OnCue(pet, { id = "windup", clip = "cast", skill = "firestorm" })
    H.equal(#pet._pc_motion_auras, 2)
    H.equal(spawned[1].animation, "rune_loop")
    H.equal(spawned[1]._pc_owner, pet)
    local outline = assert(spawned[1]._pc_area_visual)
    effects.OnCue(pet, { id = "impact", clip = "cast", skill = "firestorm" })
    H.equal(spawned[1]:IsValid(), false) H.equal(outline:IsValid(), false)
    H.equal(spawned[2].animation, "rune_pst")
    H.equal(pet._pc_motion_auras, nil)
    effects.OnCue(pet, { id = "impact", clip = "guard", skill = "rock_shell" })
    H.equal(#pet._pc_motion_auras, 1)
    spawned[6]:PushEvent("animover")
    pet:PushEvent("newstate", { statename = "idle" }) H.equal(#pet._pc_motion_auras, 1)
    H.equal(spawned[6].animation, "rune_loop")
    effects.OnCue(pet, { id = "impact", clip = "attack" })
    H.equal(#pet._pc_motion_auras, 1)
    local guard = spawned[6]
    S.advance(4.01) S.runTasks(guard)
    H.equal(guard.animation, "rune_pst")
    S.advance(.71) S.runTasks(guard)
    H.equal(guard:IsValid(), false) H.equal(pet._pc_motion_auras, nil)
end)

H.test("World FX: sound and overlapping hit flash restore prior colour without gameplay changes", function()
    local pet, target = S.entity("buddy"), S.entity("target")
    capture()
    local sound
    pet.SoundEmitter = { PlaySound = function(_, value) sound = value end }
    local colours = { other = { .03, .02, .01, 0 } }
    target.components.colouradder = {
        PushColour = function(_, key, ...) colours[key] = { ... } end,
        PopColour = function(_, key) colours[key] = nil end,
    }
    effects.OnCue(pet, { id = "impact", clip = "fire", target = target })
    H.equal(sound, "dontstarve/creatures/hound/firehound_explo") H.near(colours.pc_hit_flash[1], 0)
    S.advance(1/30) S.runTasks(target) H.equal(colours.pc_hit_flash[1] > .19 and colours.pc_hit_flash[1] <= .2, true)
    effects.OnCue(pet, { id = "impact", clip = "attack", target = target })
    H.equal(sound, "dontstarve/wilson/hit") H.near(colours.pc_hit_flash[1], 0)
    S.advance(.21) target._pc_hit_flash.task.fn(target)
    H.equal(colours.pc_hit_flash, nil) H.near(colours.other[1], .03) H.equal(target._pc_hit_flash, nil)
    H.equal(#target.listeners.death, 0)
    effects.OnCue(pet, { id = "impact", clip = "fire", target = target })
    target:PushEvent("entitysleep") H.equal(colours.pc_hit_flash, nil) H.near(colours.other[1], .03)
    local old = sound
    effects.OnCue(pet, { id = "windup", clip = "fire", target = target })
    H.equal(old, "dontstarve/creatures/hound/firehound_explo")
    H.equal(sound, "dontstarve_DLC001/creatures/dragonfly/swipe")
    local tree = S.entity("evergreen")
    effects.OnCue(pet, { id = "impact", clip = "chop", target = tree })
    H.equal(tree.glow, nil) H.equal(#tree.tasks, 0)
end)

return effects
