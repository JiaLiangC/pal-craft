local H, S = require("harness"), require("support")
local combat = require("palcraft/combat_replication")
local effects = require("palcraft/motion_effects")

-- Read the shipped ANIM records, not a second handwritten clip whitelist.
local clips, builds, played, prefabnames, lengths = {}, {}, {}, {}, {}
local pipe = assert(io.popen([=[python3 -I - <<'PY'
import sys
from pathlib import Path
sys.path.insert(0, str(Path("tools").resolve()))
from build_fx import PACKS, FPS, validate_fx
from build_camp_fx import read_animation
from zipfile import ZipFile
_, animations = validate_fx(Path("."))
with ZipFile('anim/pc_camp_ambient.zip') as archive:
    animations['pc_camp_ambient'] = read_animation(archive.read('anim.bin'))
print('build', 'pc_camp_ambient', 'pc_camp_ambient')
for bank, clips in animations.items():
    for clip in clips:
        print("clip", bank, clip)
        if bank != 'pc_camp_ambient':
            print('length', bank, clip, len(clips[clip])/FPS)
for build, (kind, bank) in PACKS.items():
    if kind != "anim_only":
        print("build", build, bank)
print("complete")
PY
]=]))
local complete = false
for line in pipe:lines() do
    local bank, clip, seconds = line:match("^length (%S+) (%S+) (%S+)$")
    local kind, a, b = line:match("^(%S+) (%S+) (%S+)$")
    if bank then lengths[bank] = lengths[bank] or {} lengths[bank][clip] = assert(tonumber(seconds))
    elseif kind == "clip" then clips[a] = clips[a] or {} clips[a][b] = true
    elseif kind == "build" then builds[a] = b
    else assert(line == "complete", line) complete = true end
end
pipe:close()
assert(complete, "Native FX clip catalogue failed")

local function pair(bank, clip)
    H.equal(type(bank), "string")
    assert(clips[bank] and clips[bank][clip], "Missing native animation: " .. tostring(bank) .. "/" .. tostring(clip))
    H.equal(clips[bank][clip], true)
    played[clip] = true
end

local function rendering()
    TheNet.IsDedicated = function() return false end
    ANIM_ORIENTATION, LAYER_BACKGROUND, LAYER_WORLD, FRAMES = { OnGround = 1, Default = 0 }, 1, 2, 1/30
    local created = {}
    CreateEntity = function()
        local inst = S.entity("fx")
        created[#created+1] = inst
        inst.SoundEmitter = { PlaySound = function() end, KillSound = function() end }
        inst.Transform.GetScale = function() return inst.scale or 1, inst.scale or 1, inst.scale or 1 end
        inst.Transform.GetRotation = function() return inst.rotation or 0 end
        inst.entity.AddNetwork = function() inst.network = true end
        inst.entity.SetParent = function(_, parent) inst.parent = parent end
        inst.entity.AddLabel = function()
            inst.Label = setmetatable({}, { __index = function() return function() end end })
        end
        local anim = inst.AnimState
        function anim:Pause() inst.paused = true end
        function anim:SetFrame(index) inst.current_frame = index end
        function anim:SetBank(bank)
            -- Replicated setters don't initialize local client animation state.
            if TheWorld.ismastersim or inst.network then
                if inst.animation then pair(bank, inst.animation) end
                inst.bank = bank
            end
        end
        function anim:PlayAnimation(clip, looping)
            pair(inst.bank, clip)
            inst.animation, inst.looping = clip, looping
        end
        function anim:SetBankAndPlayAnimation(bank, clip, looping)
            pair(bank, clip)
            inst.bank, inst.animation, inst.looping = bank, clip, looping
            H.equal(builds[inst.build], bank)
        end
        return inst
    end
    local definitions = { dofile("scripts/prefabs/pc_fx_myth.lua") }
    Prefabs = {}
    for _, def in ipairs(definitions) do Prefabs[def.name] = def prefabnames[def.name] = true end
    local original = SpawnPrefab
    SpawnPrefab = function(name)
        return Prefabs[name] and Prefabs[name].fn() or original(name)
    end
    return created
end

local function flush(created)
    for _, inst in ipairs(created) do
        if inst:IsValid() then
            local tasks = inst.tasks
            S.runTasks(inst)
            for _, task in ipairs(tasks) do
                if task.period and task.at <= S.time and not task.cancelled and inst:IsValid() then
                    task.at = S.time + task.period
                    inst.tasks[#inst.tasks+1] = task
                end
            end
        end
    end
end

H.test("Replication: dedicated/master ignores frontend pause; clients and real server pause stop clocks", function()
    local frontend, server = true, false
    IsPaused = function() return frontend end
    TheNet.IsServerPaused = function() return server end
    H.equal(combat.IsPaused(), false)
    TheWorld.ismastersim = false
    H.equal(combat.IsPaused(), false) -- Dedicated during startup/world transition.
    TheNet.IsDedicated = function() return false end
    H.equal(combat.IsPaused(), true)
    frontend = false
    H.equal(combat.IsPaused(), false)
    server = true
    H.equal(combat.IsPaused(), true)
    TheWorld.ismastersim = true
    H.equal(combat.IsPaused(), true)
    TheNet, TheWorld, IsPaused = nil, nil, nil
    H.equal(combat.IsPaused(), false)
end)

H.test("Native FX: softened skills and 3.2s evolution outlive their shipped animation tails", function()
    local created = rendering()
    for bank, seconds in pairs({ pc_fx_slash=.6,pc_fx_burst=1,pc_fx_fire=1.6,pc_fx_ice=1.6,
        pc_fx_bolt=1,pc_fx_shadow=1.6,pc_fx_lunar=1.8,pc_fx_heal=2,pc_fx_ritual=3.2 }) do
        local ritual = bank == "pc_fx_ritual"
        local fx = SpawnPrefab(ritual and "pc_fx_ritual" or bank == "pc_fx_slash" and "pc_fx_slash_fx" or "pc_fx_glow_fx")
        local clip = ritual and "evolve" or "burst"
        if ritual then H.equal(fx:ConfigureFX("heal", { clip=clip,bloom=true,light=true }), true)
        elseif bank == "pc_fx_slash" then H.equal(fx:ConfigureFX(bank, clip, { bloom=true,light=true }), true)
        else H.equal(fx:ConfigureFX(bank, bank, clip, { bloom=true,light=true }), true) end
        H.near(lengths[bank][clip], seconds)
        H.near(fx._pc_soft_duration:value(), seconds)
        H.equal(fx._pc_timeout.at-S.time > seconds, true)
        H.equal(fx.light_override >= .45 and fx.light_override <= .62, true)
        S.advance(seconds) flush(created)
        H.equal(fx:IsValid(), true)
        S.advance(.11) flush(created)
        H.equal(fx:IsValid(), false)
    end
end)

H.test("Native FX: all eleven live missing-animation pairs fail the binary contract", function()
    for _, row in ipairs({
        { "pc_fx_ground", "burst1" }, { "pc_fx_ground", "burst2" }, { "pc_fx_lunar", "burst2" },
        { "FROMNUM", "burst" }, { "pc_fx_ground", "fountain" }, { "pc_fx_ground", "orbit_loop" },
        { "pc_fx_bolt", "orbit_pst" }, { "pc_fx_ground", "orbit_pst" }, { "pc_fx_lunar", "orbit_pst" },
        { "FROMNUM", "rune_loop" }, { "pc_fx_ground", "vortex" },
    }) do H.equal(pcall(pair, row[1], row[2]), false) end
end)

H.test("Replication: real deadlines, cast serial and status reach clients despite dedicated IsPaused", function()
    local player = S.player()
    local pet = S.pet("hound", player, 20)
    local state = pet.components.pal_genetics
    state.stage, state.form, state.skills = "morphed", "pack_leader", { "pack_pounce" }
    local duration = require("palcraft/pal_skills").Skills.pack_pounce.cooldown
    S.advance(100)
    state.skill_cooldowns = { pack_pounce = S.time + duration }
    combat.Declare(pet, "test") combat.Bind(pet)
    IsPaused = function() return true end
    local paused = false
    TheNet.IsServerPaused = function() return paused end
    combat.Update(pet)
    local id, ready, ratio = combat.ReadSlot(pet, 1)
    H.equal(id, "pack_pounce") H.equal(ready, false) H.near(ratio, 1)
    S.advance(duration/2) combat.Update(pet)
    local _, _, half = combat.ReadSlot(pet, 1)
    H.equal(half < ratio and half > 0, true)
    local snapshot = pet._pc_skill_cooldowns:value()
    paused = true S.advance(duration) combat.Update(pet)
    H.equal(pet._pc_skill_cooldowns:value(), snapshot)
    paused = false
    pet:PushEvent("pal_skill_used", { skill = "pack_pounce" })
    pet._pal_mark = S.time + 5
    combat.Update(pet)
    local nextid, nextready, remaining, serial = combat.ReadSlot(pet, 1)
    H.equal(nextid, id) H.equal(nextready, true) H.equal(remaining, 0) H.equal(serial, 1)
    H.equal(combat.HasStatus(pet._pc_combat_status:value(), 4), true)
    H.equal(combat.ReadSlot(pet, 2), nil)
    pet:Remove() H.equal(pet._pc_combat_replication_task, nil)
end)

H.test("Native FX: every allowed bank/build/clip, phases and cross-bank pool reuse match shipped ZIPs", function()
    local created = rendering()
    for build, bank in pairs(builds) do
        local prefab = bank == "pc_fx_ground" and "pc_fx_ground_fx"
            or bank == "pc_fx_scatter" and "pc_fx_scatter_fx"
            or bank == "pc_fx_slash" and "pc_fx_slash_fx"
            or bank == "pc_fx_proj" and "pc_fx_projectile"
            or bank == "pc_fx_ritual" and "pc_fx_ritual" or "pc_fx_glow_fx"
        for clip in pairs(clips[bank]) do
            S.advance(.3)
            local fx = SpawnPrefab(prefab)
            if bank == "pc_camp_ambient" then
                fx.AnimState:SetBuild(build)
                fx.AnimState:SetBankAndPlayAnimation(bank, clip, false)
                pair(bank, clip)
            elseif bank == "pc_fx_proj" then
                H.equal(fx.bank, bank) H.equal(fx.animation, "flight")
            elseif bank == "pc_fx_ritual" then
                H.equal(fx:ConfigureFX(build:match("_ritual_(%w+)$")), true)
            elseif clip:match("^aim_") then
                -- Target outlines are client-local, not spawnable scatter clips.
                H.equal(fx:ConfigureFX(build, clip, {}), false)
                if build == "pc_fx_spark" then
                    local preview = require("palcraft/area_preview")
                    local ids = {aim_circle="firestorm",aim_cone="cold_breath",aim_beam="enlightened_beam"}
                    local proxy = S.entity("preview")
                    proxy._pc_preview = S.net(true)
                    preview.Declare(proxy)
                    preview.Bind(proxy,{owner=S.entity("caster"),area_target=S.entity("target",2,0),area_skill=assert(ids[clip])})
                    assert(preview.Render(proxy))
                    S.advance(FRAMES) flush(created)
                    local outline = assert(proxy._pc_area_visual)
                    H.equal(outline.bank,bank) H.equal(outline.build,build) H.equal(outline.animation,clip)
                    H.equal(outline.paused,true) H.equal(outline.network,nil)
                    H.equal(outline.current_frame,clip=="aim_circle" and 0 or 16)
                    preview.Clear(proxy)
                    H.equal(outline:IsValid(),false)
                end
            elseif clip:match("_d%d$") then
                H.equal(fx:ConfigureFX(build, clip, {}), false)
                pair(bank, clip)
            else
                local loop = clip == "rune_pre" or clip == "rune_loop" or clip == "orbit_pre" or clip == "orbit_loop"
                local opts = { loop = loop, duration = .4, bloom = true, style = "soil" }
                if prefab == "pc_fx_glow_fx" then H.equal(fx:ConfigureFX(bank, build, clip, opts), true)
                else H.equal(fx:ConfigureFX(build, clip, opts), true) end
                flush(created)
                local visual = fx._pc_visual or fx
                H.equal(visual.bank, bank) H.equal(visual.animation, clip)
                if loop then
                    if clip:sub(-4) == "_pre" then visual:PushEvent("animover") end
                    H.equal(visual.animation, bank == "pc_fx_ground" and "rune_loop" or "orbit_loop")
                    H.equal(fx:FinishFX(), true) flush(created)
                    if bank == "pc_fx_scatter" then
                        H.equal(visual.animation, "orbit_loop")
                        H.equal(visual._pc_orbit_fading ~= nil, true)
                        S.advance(.61) flush(created)
                        H.equal(visual._pc_pooled, true)
                    else H.equal(visual.animation, "rune_pst") end
                    H.equal(fx:FinishFX(), false)
                end
            end
            fx:Remove()
        end
    end
    local target = S.entity("patient")
    local previous
    for _, kind in ipairs({ "shred", "regen", "mark", "slow", "regen", "shred" }) do
        S.advance(.3)
        local fx = SpawnPrefab("pc_fx_status")
        H.equal(fx:Attach(target, kind, 30), true)
        local visual = assert(fx._pc_visual)
        if previous then H.equal(visual, previous) end
        H.equal(visual.looping, true)
        fx:Remove()
        H.equal(visual._pc_pooled, true)
        visual:PushEvent("animover")
        previous = visual
    end
end)

H.test("Native FX: all skill/work/ritual selections and projectile trails use real animation pairs", function()
    local created = rendering()
    local actor, target = S.entity("buddy"), S.entity("target", 4, 0)
    local function check(cue)
        for _, row in ipairs(effects.Resolve(cue)) do
            pair(row.bank, row.clip) H.equal(builds[row.build], row.bank)
        end
        effects.OnCue(actor, cue) flush(created)
        effects.Finish(actor, true) flush(created)
        for _, fx in ipairs(created) do if fx.network then fx:Remove() end end
        S.advance(.3)
    end
    for _, clip in ipairs({ "chop", "mine", "tend", "dig", "pick", "haul", "fish", "attack",
        "fire", "ice", "bolt", "lightning", "shadow", "lunar", "heal", "nature", "grass", "guard",
        "sig_cleave", "sig_pounce", "sig_charge" }) do
        for _, id in ipairs({ "windup", "impact" }) do
            for _, material in ipairs({ "stone", "ice", "lunar" }) do
                check({ id = id, clip = clip, material = material, target = target })
            end
        end
    end
    for _, skill in ipairs(require("palcraft/pal_skills").Ordered) do
        for _, id in ipairs({ "windup", "impact" }) do check({ id = id, clip = "cast", skill = skill, target = target }) end
    end
    for _, kind in ipairs({ "capture", "release", "evolve", "rift_shadow", "rift_lunar" }) do
        H.equal(effects.PlayRitual(actor, kind) ~= false, true) flush(created) S.advance(1)
    end
    for _, element in ipairs({ "fire", "ice", "bolt", "shadow", "lunar" }) do
        local fx = SpawnPrefab("pc_fx_projectile")
        H.equal(fx:ConfigureConnector(actor, target, element), true)
        flush(created) S.advance(.02) flush(created)
        fx:Remove()
        local projectile = SpawnPrefab("pc_fx_projectile")
        H.equal(projectile:Launch(actor, target, { element = element }), true)
        S.advance(.1) flush(created) flush(created)
        S.advance(.3) flush(created) flush(created)
        H.equal(projectile:IsValid(), false)
    end
end)

H.test("Native FX: clients initialize every camp mode/event without FROMNUM or wrong-bank playback", function()
    local created = rendering()
    local camp, visuals = require("palcraft/camp_state"), require("palcraft/camp_visuals")
    local inst = CreateEntity()
    inst.entity.WorldToLocalSpace = function(_, x, y, z) return x, y, z end
    camp.Init(inst, "furnace")
    TheWorld.ismastersim = false
    for _, kind in pairs(camp.KIND) do
        for _, mode in pairs(camp.MODE) do
            for tier = 0, 5 do
                for _, night in ipairs({ false, true }) do
                    for _, ready in ipairs({ false, true }) do
                        inst._pc_camp_kind:set(kind) inst._pc_camp_mode:set(mode) inst._pc_camp_tier:set(tier)
                        inst._pc_camp_night:set(night) inst._pc_camp_ready:set(ready)
                        visuals.Refresh(inst)
                    end
                end
            end
        end
        inst._pc_camp_mode:set(camp.MODE.active)
        visuals.Refresh(inst)
        -- Warm up the staggered smoke and steam emitters. Dirty events alone
        -- must not synchronously spawn every variant on the same frame.
        if inst._pc_camp_emitter then
            for _ = 1, 30*40 do S.advance(FRAMES) flush(created) end
        end
        for _, event in pairs(camp.EVENT) do
            inst._pc_camp_seq:set(inst._pc_camp_seq:value()+1)
            inst._pc_camp_stamp:set(camp.Clock()) inst._pc_camp_event:set(event)
            visuals.Pulse(inst)
            S.advance(3) flush(created)
        end
    end
    visuals.Stop(inst)
    H.equal(#inst._pc_camp_layers, 0) H.equal(#inst._pc_camp_bursts, 0)
    for clip in pairs(clips.pc_camp_ambient) do assert(played[clip], "Camp clip never displayed: "..clip) end
    for _, visual in ipairs(created) do
        if visual ~= inst then H.equal(visual.bank, "pc_camp_ambient") end
    end
    H.equal(inst.scale, nil)
end)

H.test("Native FX: staggered camp wisps share the two-layer ambient budget and stop cleanly", function()
    local created = rendering()
    local camp, visuals = require("palcraft/camp_state"), require("palcraft/camp_visuals")
    TheWorld.ismastersim = false
    for _, kind in ipairs({ "spa", "furnace", "cooling" }) do
        local inst = CreateEntity()
        inst.entity.WorldToLocalSpace = function(_, x, y, z) return x, y, z end
        camp.Init(inst, kind)
        inst._pc_camp_mode:set(camp.MODE.active)
        visuals.Refresh(inst)
        local emitted = false
        for _ = 1, 360 do
            S.advance(1/30) flush(created)
            local layers = #inst._pc_camp_wisps
            for _ in pairs(inst._pc_camp_layers) do layers = layers + 1 end
            H.equal(layers <= 2, true)
            for _, record in ipairs(inst._pc_camp_wisps) do
                emitted = true
                H.equal(record.loop, false) H.equal(record.fx.looping, false)
                H.equal(record.fx.bank, "pc_camp_ambient")
            end
        end
        H.equal(emitted, true)
        visuals.Stop(inst)
        H.equal(next(inst._pc_camp_layers), nil) H.equal(#inst._pc_camp_wisps, 0)
        H.equal(inst._pc_camp_emitter, nil) H.equal(inst._pc_camp_tick, nil)
    end
end)

H.test("Native FX: broken explicit and timed exits retire only the faulty layer", function()
    local created, actor = rendering(), S.entity("caster")
    local function aura(scatter, duration)
        local fx = SpawnPrefab(scatter and "pc_fx_scatter_fx" or "pc_fx_ground_fx")
        assert(fx:ConfigureFX(scatter and "pc_fx_ember" or "pc_fx_ground",
            scatter and "orbit_loop" or "rune_loop", { owner=actor, loop=true, duration=duration }))
        return fx
    end
    local calls = 0
    local function fail()
        calls = calls + 1
        error("simulated failed exit")
    end
    local broken, healthy, guard = aura(false, .3), aura(false, 4), aura(false, 4)
    broken.FinishFX = fail
    guard._pc_aura_kind = "guard"
    actor._pc_motion_auras = { broken, healthy, guard }
    effects.Finish(actor)
    H.equal(calls, 1) H.equal(broken:IsValid(), false)
    H.equal(healthy.animation, "rune_pst") H.equal(guard.animation, "rune_loop")
    H.equal(#actor._pc_motion_auras, 1) H.equal(actor._pc_motion_auras[1], guard)

    local ring, scatter = aura(false, .3), aura(true, .3)
    ring.FinishFX, scatter.FinishFX = fail, fail
    flush(created)
    local child = assert(scatter._pc_visual)
    S.advance(.31) flush(created)
    H.equal(calls, 3) H.equal(ring:IsValid(), false) H.equal(scatter:IsValid(), false)
    H.equal(child.hidden, true) H.equal(child.parent, nil)
    H.equal(guard:IsValid(), true)
    effects.Finish(actor, true)
    H.equal(guard.animation, "rune_pst") H.equal(actor._pc_motion_auras, nil)
    S.advance(.71) flush(created)
    H.equal(healthy:IsValid(), false) H.equal(guard:IsValid(), false)
    H.equal(#actor.listeners.death, 0) H.equal(calls, 3)
end)

H.test("Projectiles: only the server schedules bounded one-shot arrivals without presentation", function()
    local casting = require("palcraft/skill_cast")
    local actor = S.entity("caster")
    local target = S.entity("enemy")
    local hits = 0
    local function arrive() hits = hits + 1 end
    SpawnPrefab, Prefabs = nil, nil
    TheWorld.ismastersim = false
    H.equal(casting.DispatchProjectile(actor, target, "echo_strike", arrive), false)
    H.equal(#actor.tasks, 0) H.equal(actor.events, nil)
    TheWorld.ismastersim = true
    for i, row in ipairs({ {0, 0, .18}, {3, 4, .25}, {20, 0, .32} }) do
        target.Transform:SetPosition(row[1], 0, row[2])
        local start = GetTime()
        assert(casting.DispatchProjectile(actor, target, "echo_strike", arrive))
        local shot, task = actor.events.pal_projectile_launched, actor.tasks[1]
        H.equal(shot.target, target) H.equal(shot.skill, "echo_strike")
        H.near(shot.duration, row[3]) H.near(task.at, start + row[3])
        target.x = 8 -- A tracking visual may move, but cannot change the deadline.
        S.advance(row[3] - .001) S.runTasks(actor) H.equal(hits, i - 1)
        S.advance(.002) S.runTasks(actor) H.equal(hits, i)
        task.fn(actor) H.equal(hits, i)
        for _, event in ipairs({ "death", "onremove", "entitysleep", "enterlimbo" }) do
            H.equal(#actor.listeners[event], 0) H.equal(#target.listeners[event], 0)
        end
    end
end)

H.test("Projectiles: either endpoint can cancel a flight even if a queued timer fires later", function()
    local casting = require("palcraft/skill_cast")
    for _, event in ipairs({ "death", "onremove", "entitysleep", "enterlimbo" }) do
        for _, fromActor in ipairs({ true, false }) do
            local actor, target = S.entity("caster"), S.entity("enemy", 2)
            local hits = 0
            assert(casting.DispatchProjectile(actor, target, "echo_strike", function() hits = hits + 1 end))
            local task = actor.tasks[1]
            local endpoint = fromActor and actor or target
            endpoint:PushEvent(event)
            S.advance(.33) S.runTasks(actor)
            task.fn(actor)
            H.equal(hits, 0)
            H.equal(#actor.listeners[event], 0) H.equal(#target.listeners[event], 0)
        end
    end
end)

H.test("Native FX: visual flight has no authority over hits, cooldowns or arrival feedback", function()
    local skills = require("palcraft/pal_skills")
    local success = { normal=true, unbound=true, disabled=true, rejected=true, removed=true }
    for _, outcome in ipairs({ "normal", "unbound", "disabled", "rejected", "removed",
            "target_removed", "target_limbo", "equipment_changed", "dead", "sleep" }) do
        S.reset()
        local created = rendering()
        local player = S.player()
        local pet, enemy = S.pet("cave_bat", player, 20), S.entity("spider", 2)
        pet.components.pal_companion:Bind(player)
        assert(skills.SetMode(pet, "combat"))
        pet.components.pal_genetics.skills = { "echo_strike" }
        enemy:AddComponent("health") enemy:AddComponent("combat")
        pet.components.combat.target = enemy
        if outcome ~= "unbound" then effects.Bind(pet) end
        local flight, spawn = nil, SpawnPrefab
        SpawnPrefab = function(name)
            local fx = spawn(name)
            if name == "pc_fx_projectile" then
                flight = fx
                if outcome == "rejected" then fx.Launch = function() return false end end
            end
            return fx
        end
        if outcome == "disabled" then SpawnPrefab = nil end
        local function impacts()
            local count = 0
            for _, fx in ipairs(created) do
                if fx.bank == "pc_fx_shadow" and fx.animation == "burst" then count = count + 1 end
            end
            return count
        end
        local hits, uses, launches = 0, 0, 0
        pet:ListenForEvent("pal_projectile_launched", function(_, shot)
            launches = launches + 1
            H.equal(shot.target, enemy) H.equal(shot.skill, "echo_strike") H.near(shot.duration, .208)
        end)
        pet:ListenForEvent("pal_skill_hit", function(_, hit)
            hits = hits + 1
            H.equal(hit.projectile, true) H.equal(hit.target, enemy)
            H.equal(hit.skill, "echo_strike") H.equal(hit.hit, 1) H.equal(hit.actual > 0, true)
        end)
        pet:ListenForEvent("pal_skill_used", function() uses = uses + 1 end)
        local ok, dealt, deferred = skills.TriggerSkill(pet, "echo_strike", enemy, true)
        H.equal(ok, true) H.equal(dealt, 0) H.equal(deferred, true)
        H.equal(enemy.components.health.currenthealth, 100) H.equal(hits, 0) H.equal(uses, 1)
        H.equal(launches, 1) H.equal(impacts(), 0)
        local deadline = pet.components.pal_genetics.skill_cooldowns.echo_strike
        H.near(deadline, GetTime() + skills.Skills.echo_strike.cooldown)
        local again, why = skills.TriggerSkill(pet, "echo_strike", enemy, true)
        H.equal(again, false) H.equal(why, "COOLDOWN")
        if outcome == "unbound" or outcome == "disabled" then H.equal(flight, nil)
        elseif outcome == "rejected" then H.equal(flight:IsValid(), false)
        else H.equal(flight:IsValid(), true) end
        if outcome == "removed" then flight:Remove()
        elseif outcome == "normal" then pet:PushEvent("newstate", { statename="idle" })
        elseif outcome == "target_removed" then enemy:Remove()
        elseif outcome == "target_limbo" then enemy.limbo = true
        elseif outcome == "equipment_changed" then pet.components.pal_genetics.gear = "pc_gear_fang_badge"
        elseif outcome == "dead" then pet.components.health:SetPercent(0)
        elseif outcome == "sleep" then
            pet.asleep = true
            pet:PushEvent("entitysleep")
            pet.asleep = false
        end
        S.advance(.207) S.runTasks(pet)
        H.equal(enemy.components.health.currenthealth, 100) H.equal(hits, 0)
        -- The projectile can finish a whole frame before the server processes its own timer.
        S.advance(.002) flush(created)
        if flight then H.equal(flight:IsValid(), false) end
        H.equal(enemy.components.health.currenthealth, 100) H.equal(hits, 0) H.equal(impacts(), 0)
        S.runTasks(pet)
        H.equal(hits, success[outcome] and 1 or 0)
        H.equal(enemy.components.health.currenthealth < 100, success[outcome] == true)
        local shown = success[outcome] and outcome ~= "unbound" and outcome ~= "disabled"
        H.equal(impacts(), shown and 1 or 0)
        local health = enemy.components.health.currenthealth
        S.advance(1) S.runTasks(pet) flush(created)
        H.equal(enemy.components.health.currenthealth, health)
        H.equal(hits, success[outcome] and 1 or 0) H.equal(uses, 1) H.equal(launches, 1)
        H.equal(pet.components.pal_genetics.skill_cooldowns.echo_strike, deadline)
    end
end)

H.test("Native FX: static literals in all three emitters are covered by native bank/clip checks", function()
    for _, path in ipairs({ "scripts/prefabs/pc_fx_myth.lua", "scripts/palcraft/motion_effects.lua",
        "scripts/palcraft/camp_visuals.lua" }) do
        local file = assert(io.open(path))
        local source = file:read("*a") file:close()
        for value in source:gmatch('"([%w_]+)"') do
            if value:match("^pc_fx_.+[^_]$") then
                assert(clips[value] or builds[value] or prefabnames[value], path .. ": unknown FX reference " .. value)
            elseif value:match("^burst%d*$") or value:match("^rune_%w+$") or value:match("^orbit_%w+$")
                or value == "shock" or value == "fountain" or value == "vortex" or value == "fall" or value == "flight" then
                assert(played[value], "Emitter literal never displayed: "..value)
            end
        end
    end
end)
