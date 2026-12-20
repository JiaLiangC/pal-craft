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
        assert(#selections > 0, tostring(cue.skill or cue.clip))
        local before = #spawned
        effects.OnCue(actor, cue)
        H.equal(#spawned-before, #selections)
        for i, row in ipairs(selections) do
            H.equal(verifier:SetFX(row.bank, row.build, row.clip), true)
            H.equal(spawned[before+i].bank, row.bank)
            H.equal(spawned[before+i].build, row.build)
            H.equal(spawned[before+i].animation, row.clip)
        end
    end
    for _, kind in ipairs({ "chop", "mine", "tend", "dig", "pick", "fish", "attack",
        "fire", "ice", "lightning", "shadow", "lunar", "heal", "nature", "grass" }) do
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

H.test("World FX: explicit elemental and faction reskins retain the shared banks", function()
    local expectations = {
        { "fire", "pc_fx_burst_fire", "pc_fx_ember" },
        { "ice", "pc_fx_burst_ice", "pc_fx_frost" },
        { "lightning", "pc_fx_burst_bolt", "pc_fx_shards" },
        { "shadow", "pc_fx_burst_shadow" }, { "lunar", "pc_fx_burst_lunar" },
        { "heal", "pc_fx_burst_heal", "pc_fx_petal" },
        { "nature", "pc_fx_burst_heal", "pc_fx_petal" },
        { "chop", "pc_fx_burst", "pc_fx_chips" }, { "mine", "pc_fx_burst", "pc_fx_shards" },
        { "tend", "pc_fx_burst_heal", "pc_fx_petal" }, { "dig", "pc_fx_burst_heal", "pc_fx_petal" },
        { "pick", "pc_fx_burst_heal", "pc_fx_petal" }, { "fish", "pc_fx_burst", "pc_fx_splash" },
        { "attack", "pc_fx_slash" },
    }
    for _, row in ipairs(expectations) do
        local chosen = effects.Resolve({ id = "impact", clip = row[1] })
        H.equal(chosen[1].build, row[2])
        H.equal(chosen[1].clip, "burst")
        if row[3] then H.equal(chosen[2].build, row[3]) H.equal(chosen[2].bank, "pc_fx_scatter") end
    end
    for _, row in ipairs({ { "void_raid", "shadow" }, { "enlightened_beam", "lunar" } }) do
        local chosen = effects.Resolve({ id = "impact", clip = "cast", skill = row[1] })[1]
        H.equal(chosen.build, chosen.bank .. "_" .. row[2])
        local windup = effects.Resolve({ id = "windup", clip = "cast", skill = row[1] })[1]
        H.equal(windup.build, "pc_fx_burst_" .. row[2])
    end
end)

H.test("World FX: OnCue spawns at the target, retains body cues and does not change gameplay", function()
    local pet, target = S.entity("buddy"), S.entity("target")
    target.Transform:SetPosition(4, 0, 7)
    local spawned = capture()
    local before = next(target.components)
    effects.OnCue(pet, { id = "impact", clip = "mine", target = target })
    H.equal(#spawned, 2)
    H.equal(spawned[1].x, 4) H.equal(spawned[1].z, 7)
    H.equal(spawned[2].bank, "pc_fx_scatter") H.equal(spawned[2].animation, "burst2")
    H.equal(pet.overrides.slot_impact.build, "pc_motion_fx")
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
    H.equal(spawned[2].bank, "pc_fx_scatter")
    H.equal(spawned[2].animation, "orbit_pre")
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
    H.equal(first:SetFX("pc_fx_scatter", "pc_fx_ember", "unknown"), false)
    first:PushEvent("animover")
    H.equal(first:IsValid(), false)
    S.advance(2.01)
    S.runTasks(second)
    H.equal(second:IsValid(), false)
    TheWorld.ismastersim = false
    local client = prefab().fn()
    H.equal(client.SetFX, nil)
    H.equal(#client.tasks, 0)
end)

return effects
