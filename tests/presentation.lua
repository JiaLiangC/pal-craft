local H, S = require("harness"), require("support")

H.test("Presentation: basic work and attacks never create combat bursts or shake", function()
    local effects = require("palcraft/motion_effects")
    local shakes, spawned = 0, {}
    ShakeAllCameras = function() shakes = shakes+1 end
    CAMERASHAKE = { VERTICAL = 1 }
    Prefabs = {}
    for _, def in ipairs({ dofile("scripts/prefabs/pc_fx_myth.lua") }) do Prefabs[def.name] = def end
    SpawnPrefab = function(name)
        local fx = Prefabs[name].fn()
        fx.prefab = name
        spawned[#spawned+1] = fx
        return fx
    end
    local actor, target = S.entity("worker"), S.entity("contact", 2)
    for _, clip in ipairs({ "chop", "mine", "dig", "pick", "tend", "haul", "fish", "attack" }) do
        for _, material in ipairs({ "stone", "ice", "lunar" }) do
            for _, native in ipairs({ false, true }) do
                local cue = { id="impact",clip=clip,target=target,material=material,native_chop=native,watering=true }
                local expected, before = effects.Resolve(cue), #spawned
                for _, row in ipairs(expected) do
                    H.equal(row.bank == "pc_fx_scatter" or row.bank == "pc_fx_ground" and row.clip == "ripple", true)
                    H.equal(row.clip == "shock" or row.clip == "fountain", false)
                    H.equal(row.opts.bloom, false)
                end
                H.equal(effects.Symbol(cue), nil)
                effects.OnCue(actor, cue)
                H.equal(#spawned - before, #expected)
                for i, row in ipairs(expected) do
                    local fx = spawned[before+i]
                    H.equal(fx:IsValid(), true)
                    if row.bank == "pc_fx_scatter" then
                        H.equal(fx.prefab, "pc_fx_scatter_fx")
                        H.equal(fx._pc_build:value(), row.build) H.equal(fx._pc_clip:value(), row.clip)
                        H.equal(fx._pc_visual, nil) -- Dedicated server only replicates the scatter proxy.
                    else
                        H.equal(fx.prefab, "pc_fx_ground_fx")
                        H.equal(fx.build, row.build) H.equal(fx.animation, "ripple")
                    end
                    H.equal(fx._pc_bloom:value(), false)
                    fx:Remove()
                end
                cue.id = "windup" H.equal(#effects.Resolve(cue), 0)
                cue.id, cue.success = "impact", false H.equal(#effects.Resolve(cue), 0)
                S.advance(.3)
            end
        end
    end
    H.equal(shakes, 0)
    H.equal(#spawned > 0, true)
    H.equal(effects.Resolve({id="impact",clip="mine",material="lunar"})[1].build, "pc_fx_shards_lunar")
    H.equal(effects.Resolve({id="impact",clip="chop",native_chop=true})[1].clip, "work_chips_light")
end)

H.test("Presentation: three audio layers route at separate ticks and interruption cancels pending voices", function()
    local audio = require("palcraft/audio")
    for _, profile in pairs(audio.Profiles) do
        H.equal(#profile, 3)
        for i, layer in ipairs(profile) do H.equal(layer.frame, i-1) H.equal(layer.volume > 0 and layer.volume <= 1, true) end
    end
    local actor, target = S.entity("caster"), S.entity("target", 1)
    local played = {}
    actor.SoundEmitter = {PlaySound=function(_,sound) played[#played+1]={"caster",sound} end}
    target.SoundEmitter = {PlaySound=function(_,sound) played[#played+1]={"target",sound} end}
    local handle = assert(audio.PlayLayered(actor,"cleave",{target=target}))
    H.equal(#played, 1) H.equal(played[1][1], "target")
    S.advance(1/30) S.runTasks(actor)
    H.equal(#played, 2) H.equal(played[2][1], "caster")
    S.advance(1/30) S.runTasks(actor)
    H.equal(#played, 3) H.equal(played[3][1], "target") H.equal(handle.done, true)
    S.advance(.2)
    local cancelled = assert(audio.PlayLayered(actor,"fire",{target=target}))
    H.equal(#played, 4)
    actor:PushEvent("attacked") S.advance(.1) S.runTasks(actor)
    H.equal(#played, 4) H.equal(cancelled.done, true) H.equal(actor._pc_layered_audio, nil)
    require("ui_support")()
    local sounds = {}
    TheNet.IsDedicated = function() return false end
    TheFrontEnd.GetSound = function() return {PlaySound=function(_,name) sounds[name]=true end} end
    for _, kind in ipairs({"tab","confirm","deny","unlock","evolve"}) do H.equal(audio.PlayUI(kind), true) end
    local count=0 for _ in pairs(sounds) do count=count+1 end H.equal(count,5)
    H.equal(audio.PlayUI("unknown"),false)
    TheNet.IsDedicated = function() return true end H.equal(audio.PlayUI("confirm"),false)
end)

H.test("Presentation: Boss music uses local official events, distance and refresh guards", function()
    local music = require("palcraft/music")
    local actor, boss, player = S.entity("buddy"), S.entity("dragonfly", 2), S.player()
    boss:AddTag("epic") player:AddTag("player")
    function player:GetDistanceSqToInst(e) return (self.x-e.x)^2+(self.z-e.z)^2 end
    ThePlayer = player
    H.equal(music.NotifyBossCombat(actor,boss), false)
    TheNet.IsDedicated = function() return false end
    local event
    player:ListenForEvent("triggeredevent",function(_,data) event=data end)
    H.equal(music.NotifyBossCombat(actor,boss), true)
    H.equal(event.name,"dragonfly") H.equal(event.duration,10)
    H.equal(music.NotifyBossCombat(actor,boss),false)
    S.advance(6) boss.x=29 H.equal(music.NotifyBossCombat(actor,boss),false)
    boss.x=2 H.equal(music.NotifyBossCombat(actor,boss),true)
    player:AddTag("playerghost") S.advance(6) H.equal(music.NotifyBossCombat(actor,boss),false)
end)

H.test("Presentation: UI motion settles, supersedes and cancels callbacks on hide", function()
    local Widget = require("ui_support")()
    local motion = require("palcraft/ui_motion")
    local root = Widget("root")
    motion.Open(root) H.near(root:GetScale().x,.982)
    root.pc_motion:OnUpdate(.26) H.near(root:GetScale().x,1) H.equal(root.pc_motion.updating,false)
    local done=0
    motion.Close(root,function() done=done+1 end)
    motion.Open(root) root.pc_motion:OnUpdate(.2) H.equal(done,0)
    motion.Close(root,function() done=done+1 end)
    root:Hide() H.equal(root.pc_motion.updating,false) H.equal(done,0)
    H.equal(root.fade_alpha,0)
    root:Show() motion.Close(root,function() done=done+1 end)
    root.pc_motion:OnUpdate(.09) H.equal(done,0)
    root.pc_motion:OnUpdate(.09) H.equal(done,1)
end)

H.test("Presentation: flame combo keeps 42/58 damage weights and four-beat contact accents", function()
    local combo=require("palcraft/pal_skills").Skills.flame_combo
    H.equal(#combo.hit_beats,2)
    H.near(combo.hit_beats[1].weight,.42) H.near(combo.hit_beats[2].weight,.58)
    H.equal(combo.hit_beats[1].intensity,"light") H.equal(combo.hit_beats[2].intensity,"heavy")
    H.near(combo.hit_beats[1].delay,0) H.near(combo.hit_beats[2].delay,.20)
    local effects=require("palcraft/motion_effects")
    local actor,target=S.entity("buddy"),S.entity("victim",1)
    SpawnPrefab=function() return nil end
    local shakes={}
    CAMERASHAKE={VERTICAL=1}
    ShakeAllCameras=function(_,duration,_,amplitude) shakes[#shakes+1]={duration,amplitude} end
    for _, clip in ipairs({"fire","sig_pounce","sig_cleave"}) do
        S.advance(1) effects.OnCue(actor,{id="impact",clip=clip,target=target})
    end
    H.equal(#shakes,3)
    for i,want in ipairs({{.06,.015},{.10,.04},{.16,.08}}) do H.near(shakes[i][1],want[1]) H.near(shakes[i][2],want[2]) end
end)

H.test("Presentation: HUD damage tail holds then converges and status badges pop independently", function()
    local Widget=require("ui_support")()
    local hud=require("widgets/pc_party_hud")
    local badge=Widget("status") badge.phase,badge.age,badge.from,badge.from_alpha="in",0,.89,0
    local row={hp=100,hp_from=100,hp_target=60,hp_elapsed=0,trail=100,trail_from=100,
        trail_elapsed=0,hp_pulse=.30,warning_time=0,health=Widget("health"),damage=Widget("damage"),
        statuses={badge},border={},pips={}}
    hud.AnimateRow(nil,row,.13)
    H.near(badge:GetScale().x,.945) H.near(badge.alpha,.5)
    H.equal(row.hp<100 and row.hp>60,true) H.near(row.trail,100)
    hud.AnimateRow(nil,row,.13)
    H.near(row.hp,60) H.near(row.trail,100)
    H.near(badge:GetScale().x,1) H.equal(badge.phase,nil)
    hud.AnimateRow(nil,row,.28) H.near(row.trail,80)
    H.near(row.health.width,39.6) H.near(row.damage.width,52.8)
    hud.AnimateRow(nil,row,.28) H.near(row.trail,60)
    H.near(row.damage.width,row.health.width)
    badge.phase,badge.age,badge.from,badge.from_alpha="out",0,1,1
    hud.AnimateRow(nil,row,.24) H.equal(badge.shown,false)
end)
