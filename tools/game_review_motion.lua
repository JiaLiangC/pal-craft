-- Native animation sampler for the disposable screenshot world only.
assert(TheNet:GetServerName() == "PalCraftScreenshotQA")
local q = assert(PCShots)
local catalog = require("palcraft/motion_catalog")
local skills = require("palcraft/pal_skills")
local species = require("palcraft/species")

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
        names[i] = i==1 and "基础" or i==count and "异色" or def.forms[i-1].name
        builds[i] = pet._pc_appearance.build
    end
    q.Park()
    print("FORM_STAGE "..json.encode({id=id,name=def.name,labels=names,builds=builds}))
end

function q.FormPose(clip, frame)
    for _,pet in ipairs(q.pets) do
        local anim=pet.AnimState
        anim:PlayAnimation(clip,true)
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
        pet.AnimState:PlayAnimation("idle",true)
        pet.components.talker:ShutUp()
    end
    q.evidence.clips = {}
    q.evidence.roles = {}
end

local function preview(pet, clip)
    local id = pet.pal_species.id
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
    for _, pair in ipairs({
        {.08,"idle"}, {.95,"walk"}, {2.30,"run"}, {3.25,"primary"}, {4.45,"secondary"},
        {5.65,"work"}, {6.65,"attack"}, {7.65,"cast"}, {8.55,"guard"}, {9.45,"hit"},
        {9.97,"frozen"}, {10.53,"sleep_pre"}, {11.14,"sleep_loop"}, {12.64,"sleep_pst"},
        {13.26,"death"},
    }) do
        local clip = pair[2]
        q.tasks[#q.tasks+1] = q.player:DoTaskInTime(pair[1], function()
            for _,pet in ipairs(q.pets) do
                local action = preview(pet,clip)
                local turn = catalog[pet.pal_species.id].facings > 2
                pet.Transform:SetRotation(turn and (clip=="secondary" and 270 or clip=="work" and 90) or 0)
                local loop = action=="idle" or action=="walk" or action=="run" or action=="sleep_loop"
                local run = catalog[pet.pal_species.id].run
                local bridge = clip=="run" and run.enter or clip=="primary" and run.leave
                if bridge then
                    pet.AnimState:PlayAnimation(bridge)
                    pet.AnimState:PushAnimation(action,loop)
                else
                    pet.AnimState:PlayAnimation(action, loop)
                end
            end
            local sample = (clip=="run" or clip=="primary") and .34 or .1
            q.tasks[#q.tasks+1] = q.player:DoTaskInTime(sample, function()
                for _,pet in ipairs(q.pets) do
                    local anim = pet.AnimState
                    if not anim:IsCurrentAnimation(preview(pet,clip)) or anim:GetCurrentAnimationLength() <= 0 then
                        print("SHOT_CLIP_INTERRUPTED",pet.pal_species.id,clip,pet.sg.currentstate.name)
                        return
                    end
                end
                table.insert(q.evidence.clips, clip)
            end)
        end)
    end
end
