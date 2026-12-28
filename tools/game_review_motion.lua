-- Native animation sampler for the disposable screenshot world only.
assert(TheNet:GetServerName() == "PalCraftScreenshotQA")
local q = assert(PCShots)
local skills = require("palcraft/pal_skills")
local animations = require("palcraft/animations")

local function clearBirds()
    for _,bird in ipairs(TheSim:FindEntities(q.x,0,q.z,18,{"bird"},{"pal_companion"})) do
        if bird:IsValid() and not bird:HasTag("player") then bird:Remove() end
    end
end

function q.Park()
    local p=q.player
    p.components.locomotor:Stop()
    p.Physics:Teleport(q.x+8,0,q.z+3)
end
function q.Lineup(ids, zoom)
    q.Clear()
    clearBirds()
    q.tasks[#q.tasks+1] = q.player:DoPeriodicTask(.5,clearBirds)
    -- Remove the previous farm set from the private demonstration stage.
    local map=TheWorld.Map
    for x=-8,8,2 do
        for z=-6,6,2 do
            if map:GetTileAtPoint(q.x+x,0,q.z+z)==WORLD_TILES.FARMING_SOIL then
                local tx,tz=map:GetTileCoordsAtPoint(q.x+x,0,q.z+z)
                map:SetTile(tx,tz,WORLD_TILES.GRASS)
            end
        end
    end
    for i, id in ipairs(ids) do
        local pet = q.Pet(id, 1, false, (2-i)*3.3/(zoom or 1), 0)
        -- The clip sampler has no combat targets. In particular, don't let a
        -- protection aura start a real cast over the demonstration's walk.
        if skills.CanSetMode(pet,"work") then assert(skills.SetMode(pet,"work")) end
        pet.sg:Stop()
        pet.Transform:SetRotation(0)
        pet.AnimState:PlayAnimation(animations.Prepare(pet,"idle"),true)
        pet.components.talker:ShutUp()
    end
    q.evidence.clips, q.evidence.roles = {}, {}
    q.evidence.clip_times, q.evidence.rigs = {}, {}
end

local function preview(pet, clip)
    local id = pet.pal_species.id
    if clip == "primary" or clip == "secondary" then
        local roles = q.evidence.roles[id]
        if not roles then
            local used = {}
            roles = {}
            for _,role in ipairs({"chop","mine","pick","dig","tend","haul","fish"}) do
                local name = animations.Name(pet,role)
                if not used[name] and animations.Clip(pet,role) then
                    used[name] = true
                    table.insert(roles,role)
                end
            end
            if #roles == 0 then roles[1] = "work" end
            q.evidence.roles[id] = roles
        end
        return roles[clip == "primary" and 1 or 2] or "idle"
    end
    if id == "butterfly" and (clip == "attack" or clip == "cast" or clip == "guard") then
        q.evidence.butterfly_no_attack = true
        return clip == "cast" and "tend" or "work"
    end
    return clip
end

-- Pose sampling only: no workable call or material cue. LoggerStage owns
-- evidence of actual tree contact. Both samplers use the registered build.
function q.ShowInsert(pet, route, schedule, contact)
    local anim, stages = pet.AnimState, {}
    local function sample(phase, clip)
        assert(pet:IsValid() and anim:IsCurrentAnimation(clip) and anim:GetCurrentAnimationLength()>0)
        stages[#stages+1] = {phase=phase,clip=clip,bank=pet._pc_rig_bank,build=anim:GetBuild(),
            skin=pet._pc_native_skin,facings=animations.Facings(pet),level=route.level,
            source=route.source,painted=pet._pc_painted==true,frame=anim:GetCurrentAnimationFrame()}
    end
    local idle = animations.Prepare(pet,"idle")
    assert(route.insert and idle == route.prepare and route.recover == idle)
    anim:PlayAnimation(idle,true)
    sample("prepare",idle)
    schedule((route.stance_ticks-.25)*FRAMES,function()
        assert(anim:IsCurrentAnimation(idle) and anim:GetBuild()=="pig_build" and pet._pc_native_skin==route.build)
        local core = animations.Prepare(pet,route.action,nil,route)
        anim:PlayAnimation(core,false)
        local spec = route.insert
        schedule(spec.impact/spec.fps-.25*FRAMES,function()
            sample("core",core)
            assert(anim:GetCurrentAnimationFrame()==spec.impact,"missed registered contact")
            if contact then contact(stages) end
        end)
        schedule(spec.frames/spec.fps-.25*FRAMES,function()
            assert(anim:IsCurrentAnimation(core) and pet._pc_insert == spec)
            animations.Restore(pet)
            sample("recover",idle)
        end)
    end)
    return stages
end

-- Lineup stops the SG. End the one-shot on its own clock, not when the
-- next shared cue happens to replace the pose of all three companions.
local function recoverBellow(pet)
    local anim, start = pet.AnimState, GetTime()
    local duration = anim:GetCurrentAnimationLength()
    q.tasks[#q.tasks+1] = pet:DoTaskInTime(duration, function()
        if not pet:IsValid() or not anim:IsCurrentAnimation("bellow") then return end
        anim:PlayAnimation("idle_loop", true)
        q.evidence.beefalo_recovery = {
            elapsed=GetTime()-start, bank=pet._pc_beefalo_bank, skin=pet._pc_native_skin, build=anim:GetBuild(),
            idle=anim:IsCurrentAnimation("idle_loop"), facings=animations.Facings(pet),
        }
    end)
end

function q.Demonstrate()
    q.evidence.beefalo_facings = {}
    for i, angle in ipairs({0,90,180,270}) do
        q.tasks[#q.tasks+1] = q.player:DoTaskInTime(1.05+(i-1)*.3, function()
            for _,pet in ipairs(q.pets) do
                if animations.IsBeefalo(pet) then
                    pet.Transform:SetRotation(angle)
                    q.evidence.beefalo_facings[#q.evidence.beefalo_facings+1] = angle
                end
            end
        end)
    end
    for _, pair in ipairs({
        {.08,"idle"}, {1,"walk"}, {3.25,"run"}, {4.65,"primary"}, {6.15,"secondary"},
        {7.45,"work"}, {8.8,"attack"}, {10.15,"cast"}, {12,"guard"}, {13.65,"hit"},
        {14.35,"frozen"}, {15.25,"sleep_pre"}, {16.3,"sleep_loop"}, {18.3,"sleep_pst"},
        {19.45,"death"},
    }) do
        local clip = pair[2]
        q.evidence.clip_times[clip] = pair[1]
        q.tasks[#q.tasks+1] = q.player:DoTaskInTime(pair[1], function()
            local sample = (clip=="run" or clip=="primary") and .34 or .1
            for _,pet in ipairs(q.pets) do
                local logical = preview(pet,clip)
                local route = animations.Route(pet,logical)
                local turn = route.facings > 2
                pet.Transform:SetRotation(turn and (clip=="secondary" and 270 or clip=="work" and 90) or 0)
                if route.insert then
                    local proof = assert(q.evidence.rigs[pet.pal_species.id])
                    proof.insert = q.ShowInsert(pet,route,function(delay,fn)
                        q.tasks[#q.tasks+1] = q.player:DoTaskInTime(delay,fn)
                    end)
                else
                    local action = animations.Prepare(pet,logical,nil,route)
                    local loop = clip=="idle" or clip=="walk" or clip=="run" or clip=="sleep_loop"
                    local run = animations.Clip(pet,"run")
                    local bridge = clip=="walk" and animations.Clip(pet,"walk").enter
                        or clip=="primary" and animations.SameBank(pet,"run",logical) and run.leave
                        or clip=="attack" and route.pre
                    if bridge then
                        pet.AnimState:PlayAnimation(bridge)
                        sample = math.max(sample, pet.AnimState:GetCurrentAnimationLength()+.1)
                        pet.AnimState:PushAnimation(action,loop)
                    else
                        pet.AnimState:PlayAnimation(action, loop)
                    end
                    if animations.IsBeefalo(pet) and action == "bellow" then recoverBellow(pet) end
                end
            end
            q.tasks[#q.tasks+1] = q.player:DoTaskInTime(sample, function()
                for _,pet in ipairs(q.pets) do
                    local anim = pet.AnimState
                    if not anim:IsCurrentAnimation(animations.Name(pet,preview(pet,clip))) or anim:GetCurrentAnimationLength() <= 0 then
                        print("SHOT_CLIP_INTERRUPTED",pet.pal_species.id,clip,pet.sg.currentstate.name)
                        return
                    end
                    if animations.IsBeefalo(pet) then
                        q.evidence.beefalo = q.evidence.beefalo or {}
                        q.evidence.beefalo[clip] = {bank=pet._pc_beefalo_bank,build=anim:GetBuild(),clip=animations.Name(pet,preview(pet,clip)),
                            length=anim:GetCurrentAnimationLength(),facings=animations.Facings(pet),
                            skin=pet._pc_native_skin}
                    elseif animations.IsHound(pet) then
                        q.evidence.hounds = q.evidence.hounds or {}
                        local id = pet.pal_species.id
                        local route = q.evidence.hounds[id] or {build=anim:GetBuild(),skin=pet._pc_native_skin,
                            consistent=true,clips={}}
                        q.evidence.hounds[id] = route
                        route.consistent = route.consistent and route.build==anim:GetBuild() and route.skin==pet._pc_native_skin
                        route.clips[clip] = {clip=animations.Name(pet,preview(pet,clip)),length=anim:GetCurrentAnimationLength()}
                    else
                        local id = pet.pal_species.id
                        local rig = q.evidence.rigs[id] or {clips={}}
                        local logical = preview(pet,clip)
                        local route = animations.Route(pet, logical)
                        rig.clips[clip] = {expected=logical, clip=route.name, level=route.level,
                            bank=pet._pc_rig_bank, build=anim:GetBuild(), length=anim:GetCurrentAnimationLength(),
                            source=route.source, fallback=route.fallback,
                            skin=pet._pc_native_skin, facings=animations.Facings(pet), custom=pet._pc_painted == true}
                        q.evidence.rigs[id] = rig
                    end
                end
                table.insert(q.evidence.clips, clip)
            end)
        end)
    end
end

-- A directed real-engine gallery scene; the extra elemental cues are a
-- presentation sampler, not additional learned or damaging Pigman skills.
function q.PigmanFX()
    q.Clear()
    clearBirds()
    q.evidence.phases, q.evidence.elements, q.evidence.playback = {}, {}, {}
    q.evidence.phase_builds = {}
    q.evidence.scripted_fx = true
    local fire = q.Spawn("campfire", 0, -2.8, true)
    fire.components.fueled:SetPercent(1)
    for i = 1, 2 do
        local x = i == 1 and -3.8 or 3.8
        local pet = q.Pet("pigman", i == 1 and 5 or 12, false, x, .5)
        local target = q.Spawn("punchingbag", x + (i == 1 and 2.2 or -2.2), .5)
        pet._gallery_start = { x = q.x + x, z = q.z + .5 }
        pet:ForceFacePoint(target:GetPosition())
        pet.components.talker:ShutUp()
        q.Track(pet)
        pet:ListenForEvent("pal_motion_cue", function(_, cue)
            if cue.id ~= "impact" then return end
            local e = q.evidence
            e.phases[TheWorld.state.phase] = (e.phases[TheWorld.state.phase] or 0) + 1
            local build = pet.AnimState:GetBuild()
            assert(build=="pig_build" and pet.AnimState:IsCurrentAnimation("idle_angry"))
            local head = i == 1 and "pc_ear_knot" or "pc_foreman_mane"
            assert(pet._pc_outfit.parts.swap_hat==head and not pet._pc_insert)
            e.playback[pet._pc_native_skin] = cue.clip
            e.phase_builds[TheWorld.state.phase .. ":" .. pet._pc_native_skin] = pet.AnimState:GetCurrentAnimationLength()
            local element = pet._gallery_element
            e.elements[element] = (e.elements[element] or 0) + 1
            require("palcraft/motion_effects").OnCue(pet,
                { id = "impact", clip = element, target = target })
            print("SHOT_MYTH_IMPACT", TheWorld.state.phase, build, cue.clip, element,
                pet.AnimState:GetCurrentAnimationLength())
        end)
        pet._gallery_target = target
    end
    q.Park()
end

function q.PigmanFXGo()
    local elements = { "attack", "fire", "lightning", "shadow", "lunar" }
    -- Let DST's native eight-second ambient-light transition finish first.
    q.tasks[#q.tasks + 1] = q.player:DoTaskInTime(10.6, function() q.Climate("night") end)
    for n = 1, 10 do
        local element = elements[(n - 1) % #elements + 1]
        local delay = .45 + (n - 1) * 2 + (n > 5 and 8.6 or 0)
        q.tasks[#q.tasks + 1] = q.player:DoTaskInTime(delay, function()
            for _, pet in ipairs(q.pets) do
                pet.Physics:Teleport(pet._gallery_start.x, 0, pet._gallery_start.z)
                pet._gallery_element = element
                pet.sg:GoToState("pal_cast", { skill = "combo_slam", target = pet._gallery_target,
                    release = function() return true end })
            end
        end)
    end
end
