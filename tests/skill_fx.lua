local H, S = require("harness"), require("support")
local effects = require("palcraft/motion_effects")
local skills = require("palcraft/pal_skills")

local function prefab()
    return dofile("scripts/prefabs/pc_skill_fx.lua")
end

local function capture()
    local spawned, original = {}, SpawnPrefab
    SpawnPrefab = function(name)
        H.equal(name, "pc_skill_fx")
        local inst = prefab().fn()
        spawned[#spawned+1] = inst
        return inst
    end
    return spawned, original
end

H.test("World FX: every skill and work cue resolves to a native whitelisted tuple", function()
    local verifier = prefab().fn()
    local actor = S.entity("buddy")
    local spawned = capture()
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
        for i, row in ipairs(selections) do
            H.equal(verifier:SetFX(row.bank, row.build, row.clip, row.opts), true)
            H.equal(spawned[before+i].bank, row.bank)
            H.equal(spawned[before+i].build, row.build)
            local expected = row.clip
            if row.opts.directional and ({work_chips=true,work_chips_light=true,work_shards=true,side_sparks=true,burst2=true,trail=true})[row.clip] then expected = expected .. "_d0" end
            H.equal(spawned[before+i].animation, expected)
        end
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
    H.equal(spawned[1].bank, "pc_fx_scatter") H.equal(spawned[1].animation, "work_shards_d1")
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
    H.equal(spawned[1].bank, "pc_fx_scatter")
    H.equal(spawned[1].animation, "side_sparks_d0")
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
    SpawnPrefab = function() return nil end
    effects.OnCue(pet, cue)
    SpawnPrefab = function() error("sleeping actor spawned FX") end
    pet.IsAsleep = function() return true end
    effects.OnCue(pet, cue)
end)

H.test("World FX: prefab is nonpersistent and animover or timeout removes it", function()
    local first, second = prefab().fn(), prefab().fn()
    H.equal(first:HasTag("FX"), true) H.equal(first:HasTag("NOCLICK"), true)
    H.equal(first.persists, false)
    H.equal(first:SetFX("pc_fx_scatter", "pc_fx_ember", "orbit_loop"), true)
    H.equal(first:SetFX("bad", "pc_fx_ember", "orbit_loop"), false)
    H.equal(first:SetFX(nil, nil, "burst"), false)
    H.equal(first:SetFX("pc_fx_scatter", "pc_fx_ember", "unknown"), false)
    first:PushEvent("animover")
    H.equal(first:IsValid(), false)
    S.advance(2.51)
    S.runTasks(second)
    H.equal(second:IsValid(), false)
    TheWorld.ismastersim = false
    local client = prefab().fn()
    H.equal(client.SetFX, nil)
    H.equal(#client.tasks, 0)
end)

H.test("World FX: ground native orientation, bloom and light override are guarded", function()
    local old_orientation, old_layer = ANIM_ORIENTATION, LAYER_BACKGROUND
    ANIM_ORIENTATION, LAYER_BACKGROUND = { OnGround = 7 }, 2
    local fx = prefab().fn()
    fx.AnimState.SetOrientation = function(_, v) fx.orientation = v end
    fx.AnimState.SetLayer = function(_, v) fx.layer = v end
    fx.AnimState.SetSortOrder = function(_, v) fx.sort = v end
    fx.AnimState.SetBloomEffectHandle = function(_, v) fx.bloom = v end
    fx.Transform:SetPosition(3, 0, 4)
    assert(fx:SetFX("pc_fx_ground", "pc_fx_ground_fire", "shock",
        { ground = true, bloom = true, light = 2, scale = .7, y_offset = .2 }))
    H.equal(fx.orientation, 7) H.equal(fx.layer, 2) H.equal(fx.sort, 3)
    H.equal(fx.bloom, "shaders/anim.ksh") H.near(fx.light_override, .55)
    H.near(fx.scale, .7) H.near(fx.y, .2)
    assert(fx:SetFX("pc_fx_ground", "pc_fx_ground_fire", "shock", { ground = true, bloom = true, light = 0 }))
    H.near(fx.light_override, .55) H.near(fx.y, 0)
    fx.AnimState.SetOrientation, fx.AnimState.SetBloomEffectHandle = nil, nil
    assert(fx:SetFX("pc_fx_fire", "pc_fx_fire", "burst", { bloom = true }))
    H.near(fx.light_override, .55)
    ANIM_ORIENTATION, LAYER_BACKGROUND = old_orientation, old_layer
end)

H.test("World FX: legacy carrier preserves all softened skill tails with restrained light", function()
    for _, bank in ipairs({ "pc_fx_slash", "pc_fx_burst", "pc_fx_fire", "pc_fx_ice", "pc_fx_bolt",
        "pc_fx_shadow", "pc_fx_lunar", "pc_fx_heal" }) do
        local fx = prefab().fn()
        H.equal(fx:SetFX(bank, bank, "burst", { bloom=true,flip=true,scale=.7 }), true)
        H.near(fx.light_override, .55)
        H.near(fx.scale, .7) H.equal(fx.anim_scale[1], -1) H.equal(fx.anim_scale[2], 1)
        S.advance(2) S.runTasks(fx)
        H.equal(fx:IsValid(), true)
        S.advance(1.01) S.runTasks(fx)
        H.equal(fx:IsValid(), false)
    end
end)

H.test("World FX: left/right and diagonal attacks orient slash and cone toward target", function()
    local pet, target = S.entity("buddy"), S.entity("target")
    local spawned = capture()
    target.Transform:SetPosition(-4, 0, 4)
    effects.OnCue(pet, { id = "impact", clip = "attack", target = target })
    H.equal(#spawned, 1)
    H.equal(spawned[1].animation, "side_sparks_d3")
    H.near(spawned[1].scale, .62) H.near(spawned[1].rotation, 0)
    target.Transform:SetPosition(4, 0, 0)
    effects.OnCue(pet, { id = "impact", clip = "chop", target = target })
    H.equal(spawned[2].animation, "work_chips_d0")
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

H.test("World FX: aura pre enters native loop, FinishFX enters pst and removes", function()
    local owner, fx = S.entity("owner"), prefab().fn()
    local loops = {}
    local play = fx.AnimState.PlayAnimation
    fx.AnimState.SetBankAndPlayAnimation = function(a, bank, clip, loop) a:SetBank(bank) play(a, clip) loops[#loops+1] = loop end
    assert(fx:SetFX("pc_fx_scatter", "pc_fx_frost", "orbit_pre", { loop = true, owner = owner }))
    fx:PushEvent("animover")
    H.equal(fx.animation, "orbit_loop") H.equal(loops[#loops], true)
    fx:PushEvent("animover") H.equal(fx:IsValid(), true)
    H.equal(fx:FinishFX("burst1"), false)
    H.equal(fx:FinishFX("orbit_pst"), true) H.equal(fx:FinishFX(), false)
    H.equal(fx.animation, "orbit_pst") H.equal(loops[#loops], false)
    fx:PushEvent("animover") H.equal(fx:IsValid(), false)
    for _, event in ipairs({ "onremove", "death", "entitysleep" }) do H.equal(#owner.listeners[event], 0) end
    local ground = prefab().fn()
    assert(ground:SetFX("pc_fx_ground", "pc_fx_ground_lunar", "rune_pre", { loop = true }))
    ground:PushEvent("animover") H.equal(ground.animation, "rune_loop")
    ground:FinishFX() H.equal(ground.animation, "rune_pst")
    S.advance(.71) S.runTasks(ground) H.equal(ground:IsValid(), false)
end)

H.test("World FX: hard timeout, owner removal/death/sleep and reconfiguration leave no aura", function()
    for _, event in ipairs({ "onremove", "death", "entitysleep" }) do
        local owner, fx = S.entity("owner"), prefab().fn()
        assert(fx:SetFX("pc_fx_scatter", "pc_fx_ember", "orbit_pre", { loop = true, owner = owner }))
        owner:PushEvent(event) H.equal(fx:IsValid(), false)
        for _, name in ipairs({ "onremove", "death", "entitysleep" }) do H.equal(#owner.listeners[name], 0) end
    end
    local fx, old, nextowner = prefab().fn(), S.entity("old"), S.entity("next")
    assert(fx:SetFX("pc_fx_ground", "pc_fx_ground", "rune_pre", { loop = true, owner = old, duration = 99 }))
    H.equal(fx:SetFX("pc_fx_fire", "pc_fx_fire", "burst", { loop = true }), false)
    assert(fx:SetFX("pc_fx_ground", "pc_fx_ground", "rune_loop", { loop = true, owner = nextowner }))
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
    effects.OnCue(pet, { id = "impact", clip = "cast", skill = "firestorm" })
    H.equal(spawned[1].animation, "rune_pst")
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
