-- Native animation sampler for the disposable screenshot world only.
assert(TheNet:GetServerName() == "PalCraftScreenshotQA")
local q = assert(PCShots)
local catalog = require("palcraft/motion_catalog")
local skills = require("palcraft/pal_skills")
local species = require("palcraft/species")
local animations = require("palcraft/animations")

local function clearBirds()
    for _,bird in ipairs(TheSim:FindEntities(q.x,0,q.z,18,{"bird"},{"pal_companion"})) do
        if bird:IsValid() and not bird:HasTag("player") then bird:Remove() end
    end
end

function q.FormStage(id, pitch)
    q.Clear()
    clearBirds()
    local def = assert(species.Get(id))
    local names,builds = {},{}
    local count = #def.forms+2
    for i=1,count do
        local option = i>1 and i<count and {branch=i-1} or nil
        local pet = q.Pet(id,i==1 and 1 or 12,i==count,((count+1)*.5-i)*pitch,0,nil,false,option)
        if skills.CanSetMode(pet,"work") then assert(skills.SetMode(pet,"work")) end
        pet.sg:Stop()
        pet.Transform:SetRotation(0)
        names[i] = i==1 and "基础" or i==count and "特殊变异" or def.forms[i-1].name
        builds[i] = pet._pc_appearance.build
    end
    q.Park()
    print("FORM_STAGE "..json.encode({id=id,name=def.name,labels=names,builds=builds}))
end

function q.FormPose(clip, frame)
    for _,pet in ipairs(q.pets) do
        local anim=pet.AnimState
        anim:PlayAnimation(animations.Prepare(pet,clip),true)
        anim:Pause()
        anim:SetFrame(frame)
        assert(anim:GetCurrentAnimationLength()>0 and anim:GetCurrentAnimationFrame()==frame)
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
    q.evidence.clips = {}
    q.evidence.roles = {}
end

local function preview(pet, clip)
    local id = pet.pal_species.id
    if id == "beefalo" and clip == "cast" then return "sig_charge" end
    if clip == "primary" or clip == "secondary" then
        local roles = q.evidence.roles[id]
        if not roles then
            roles = {}
            for _,role in ipairs({"chop","mine","pick","dig","tend","haul","fish"}) do
                if catalog[id][role] then table.insert(roles,role) end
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
        {.08,"idle"}, {.95,"walk"}, {2.30,"run"}, {3.25,"primary"}, {4.45,"secondary"},
        {5.65,"work"}, {6.65,"attack"}, {7.65,"cast"}, {8.55,"guard"}, {9.45,"hit"},
        {9.97,"frozen"}, {10.53,"sleep_pre"}, {11.14,"sleep_loop"}, {12.64,"sleep_pst"},
        {13.26,"death"},
    }) do
        local clip = pair[2]
        q.tasks[#q.tasks+1] = q.player:DoTaskInTime(pair[1], function()
            local sample = (clip=="run" or clip=="primary") and .34 or .1
            for _,pet in ipairs(q.pets) do
                local action = animations.Prepare(pet,preview(pet,clip))
                local turn = animations.IsBeefalo(pet) or animations.IsHound(pet) or catalog[pet.pal_species.id].facings > 2
                pet.Transform:SetRotation(turn and (clip=="secondary" and 270 or clip=="work" and 90) or 0)
                local loop = clip=="idle" or clip=="walk" or clip=="run" or clip=="sleep_loop"
                local run = animations.Clip(pet,"run")
                local bridge = clip=="run" and run.enter or clip=="primary" and run.leave
                if bridge then
                    pet.AnimState:PlayAnimation(bridge)
                    sample = math.max(sample, pet.AnimState:GetCurrentAnimationLength()+.1)
                    pet.AnimState:PushAnimation(action,loop)
                else
                    pet.AnimState:PlayAnimation(action, loop)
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
                        q.evidence.beefalo[clip] = {bank=pet._pc_beefalo_bank,clip=animations.Name(pet,preview(pet,clip)),
                            length=anim:GetCurrentAnimationLength(),signature=pet._pc_beefalo_signature ~= nil,
                            skin=pet._pc_native_skin}
                    elseif animations.IsHound(pet) then
                        q.evidence.hounds = q.evidence.hounds or {}
                        local id = pet.pal_species.id
                        local route = q.evidence.hounds[id] or {build=anim:GetBuild(),skin=pet._pc_native_skin,
                            consistent=true,clips={}}
                        q.evidence.hounds[id] = route
                        route.consistent = route.consistent and route.build==anim:GetBuild() and route.skin==pet._pc_native_skin
                        route.clips[clip] = {clip=animations.Name(pet,preview(pet,clip)),length=anim:GetCurrentAnimationLength()}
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
    q.evidence.handdrawn, q.evidence.phase_builds = true, {}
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
            local build = pet._pc_appearance.build
            e.playback[build] = cue.clip
            e.phase_builds[TheWorld.state.phase .. ":" .. build] = pet.AnimState:GetCurrentAnimationLength()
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
    q.tasks[#q.tasks + 1] = q.player:DoTaskInTime(6.6, function() q.Climate("night") end)
    for n = 1, 10 do
        local element = elements[(n - 1) % #elements + 1]
        local delay = .45 + (n - 1) * 1.2 + (n > 5 and 8.6 or 0)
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
