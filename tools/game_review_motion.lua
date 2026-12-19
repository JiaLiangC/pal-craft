-- Native animation sampler for the disposable screenshot world only.
assert(TheNet:GetServerName() == "PalCraftScreenshotQA")
local q = assert(PCShots)
function q.Park()
    local p=q.player
    p.components.locomotor:Stop()
    p.Physics:Teleport(q.x+8,0,q.z+3)
end
function q.Lineup(ids)
    q.ActionBase()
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
        local pet = q.Pet(id, 1, false, (2-i)*3.3, 0)
        pet.sg:Stop()
        pet:FacePoint(q.x+6,0,q.z+1)
        pet.AnimState:PlayAnimation("idle",true)
        pet.components.talker:ShutUp()
    end
    q.evidence.clips = {}
end

function q.Demonstrate()
    for _, pair in ipairs({
        {.05,"idle"}, {.85,"walk"}, {1.7,"run"}, {2.5,"work"}, {3.4,"attack"},
        {4.3,"hit"}, {4.85,"frozen"}, {5.5,"sleep_pre"}, {6.3,"sleep_loop"},
        {7.45,"sleep_pst"}, {8.2,"death"},
    }) do
        local clip = pair[2]
        local function animation(pet)
            if clip == "attack" and pet.pal_species.id == "butterfly" then
                q.evidence.butterfly_no_attack = true
                return "work"
            end
            return clip
        end
        q.tasks[#q.tasks+1] = q.player:DoTaskInTime(pair[1], function()
            for _,pet in ipairs(q.pets) do
                pet.AnimState:PlayAnimation(animation(pet), clip~="death")
            end
            q.tasks[#q.tasks+1] = q.player:DoTaskInTime(.1, function()
                for _,pet in ipairs(q.pets) do
                    if not pet.AnimState:IsCurrentAnimation(animation(pet)) then return end
                end
                table.insert(q.evidence.clips, clip)
            end)
        end)
    end
end
