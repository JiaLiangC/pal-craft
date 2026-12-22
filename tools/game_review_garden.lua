-- Load after game_review_scenes.lua in game_review_qa.py's disposable cluster.
-- Compare: PCShots.GardenCompare(). Action: PCShots.ActionGarden(), then wait
-- for SHOT_GARDEN_DONE and call PCShots.GardenAudit(8) before photographing.
local Q = assert(rawget(_G, "PCShots"), "load the disposable PCShots scene first")
local function checkWorld()
    assert(TheWorld and TheWorld.ismastersim and TheNet:IsDedicated() and TheNet:IsDedicatedOfflineCluster()
        and TheNet:GetServerName() == "PalCraftScreenshotQA", "offline screenshot QA cluster required")
    assert(#AllPlayers == 1 and Q.player == AllPlayers[1] and Q.player:IsValid(), "one joined QA player required")
end
checkWorld()

local garden = require("palcraft/gardening")
local flowers = require("palcraft/flowers")
local layout = require("palcraft/garden_layout")
local items = require("palcraft/items")
local animations = require("palcraft/animations")

local function checkButterfly(pet, stage, form, expected)
    local style = assert(pet._pc_appearance)
    assert(pet.pal_species.id == "butterfly" and style.stage == stage and style.form == form)
    assert(style.shiny == false and not style.everstone and pet._pc_painted == true)
    assert(style.build == expected and style.painted == expected and not pet._pc_native_skin)
    local idle = animations.Route(pet,"idle")
    assert(idle.painted and idle.bank == expected and pet._pc_rig_bank == expected)
    local mounted = pet.AnimState:GetBuild()
    assert(mounted == expected and idle.name == "idle" and pet.AnimState:IsCurrentAnimation(idle.name))
    return mounted
end

function Q.GardenCompare()
    checkWorld()
    Q.Clear()
    Q.garden = nil
    local wild = Q.Spawn("butterfly", 4, 0)
    wild:StopBrain()
    wild.components.locomotor:Stop()
    wild.sg:GoToState("idle")
    wild.AnimState:PlayAnimation("flight_cycle", true)
    local first = Q.Pet("butterfly", 1, false, 0, 0)
    local evolved = Q.Pet("butterfly", 12, false, -4, 0)
    for _, inst in ipairs({ wild, first, evolved }) do inst:FacePoint(Q.x, 0, Q.z + 8) end
    Q.evidence.wild = wild.prefab
    Q.evidence.garden_base_guid, Q.evidence.garden_evolved_guid = first.GUID, evolved.GUID
    Q.evidence.garden_base = checkButterfly(first, "stage1", "base", "pc_buddy_butterfly")
    Q.evidence.garden_evolved = checkButterfly(evolved, "evolved", "flower_rambler", "pc_buddy_butterfly_flower_rambler")
    assert(Q.evidence.garden_base ~= Q.evidence.garden_evolved)
    print("SHOT_SCENE garden_compare", wild.GUID, first.GUID, evolved.GUID)
end

local function count(id) return items.Count(Q.player.components.inventory, id, false) end
local function stock(id, n)
    if count(id) < n then Q.Fill(Q.player, id, n - count(id)) end
    assert(count(id) >= n, "needs free main inventory space for " .. id)
    return count(id)
end
local function site(plan)
    -- Avoid the portal and hard turf instead of replacing terrain or faking plants.
    local candidates = { {0,0} }
    for _, distance in ipairs({4, 8, 12, 16}) do
        for _, direction in ipairs({ {1,0}, {-1,0}, {0,-1}, {0,1}, {-1,-1}, {1,-1}, {-1,1}, {1,1} }) do
            candidates[#candidates+1] = {direction[1]*distance,direction[2]*distance}
        end
    end
    for _, offset in ipairs(candidates) do
        plan.x, plan.z = Q.x + offset[1], Q.z + offset[2]
        local clear = garden.OpenPoint(plan, nil, Q.player.userid)
        local points = layout.Points(plan)
        for _, point in ipairs(points) do clear = clear and garden.OpenPoint(point, nil, Q.player.userid) end
        if clear then return points end
    end
    error("No unobstructed eight-point garden near the QA origin")
end

function Q.GardenAudit(minimum)
    checkWorld()
    local g = assert(Q.garden, "call ActionGarden first")
    local bed = assert(Q.player.components.pal_garden:Current())
    local real = 0
    for i, pt in ipairs(g.points) do
        local at = TheSim:FindEntities(pt.x, 0, pt.z, .2, { "pc_garden_plant" })
        assert(#at <= 1, "duplicate garden plant")
        if at[1] then
            local expected = pt.flower == "wild" and "flower" or flowers.ByID[pt.flower].prefab
            assert(at[1].prefab == expected and at[1].components.pickable:CanBePicked(), "wrong garden plant")
            assert(at[1].components.pal_garden_plant.owner == Q.player.userid, "garden owner mismatch")
            assert(i < bed.cursor, "uncommitted point")
            real = real + 1
        end
    end
    local cycle = g.repair or g
    local used, petals = cycle.seeds - count("seeds"), cycle.petals - count("petals")
    local added = real - (cycle.planted or 0)
    assert(used == added and petals == added, "seed or petal balance does not match world plants")
    local spend = (cycle.spent or 0) + added
    assert(g.pet.components.pal_genetics.career.garden.used == spend, "incorrect daily budget")
    local panel = garden.Snapshot(Q.player, g.pet)
    assert(panel.count == #g.points and panel.planted == real, "garden screen disagrees with live plants")
    assert(g.pet.components.combat.target == nil and g.pet.components.pal_sanity.hunger > 0)
    assert(real >= (minimum or 1), "not enough committed flowers: " .. real)
    Q.evidence.garden_plants, Q.evidence.garden_seeds, Q.evidence.garden_petals = real, spend, spend
    Q.evidence.garden_expected, Q.evidence.garden_cursor = #g.points, bed.cursor
    return real
end

-- Take a new material baseline after the player has clicked a planted flower
-- and replenished supplies. Replanting must cost exactly one more pair.
function Q.PrepareRepair()
    checkWorld()
    local g = assert(Q.garden)
    local info = garden.Snapshot(Q.player, g.pet)
    assert(info.planted == 7 and info.count == 8 and info.supplies >= 1 and info.maintain)
    g.repair = { seeds = count("seeds"), petals = count("petals"),
        planted = info.planted, spent = g.pet.components.pal_genetics.career.garden.used }
end

function Q.GardenFinish()
    checkWorld()
    local g = assert(Q.garden)
    if Q.GardenAudit(1) == #g.points then return end
    if g.pet.components.pal_worker.quick then return end
    local x, _, z = g.pet.Transform:GetWorldPosition()
    Q.player.Physics:Teleport(x, 0, z + 2)
    assert(garden.Start(Q.player, g.pet, { kind = "maintain" }))
end

function Q.ActionGarden()
    checkWorld()
    Q.Clear()
    local plan = { kind = "hive", x = Q.x, z = Q.z, flower = "wild", radius = 2, rotation = 0 }
    local points = site(plan)
    local x, z = plan.x - Q.x, plan.z - Q.z
    Q.player.Physics:Teleport(plan.x, 0, plan.z + 4)
    local hive = Q.Spawn("beebox", x, z, true)
    -- Keep the placement area free of newly released bees until the last
    -- point is committed, then let the native bee box visit the actual bed.
    if hive.components.childspawner then hive.components.childspawner:StopSpawning() end
    local pet = Q.Pet("butterfly", 20, false, x + 2, z)
    local info = assert(garden.Snapshot(Q.player, pet))
    assert(info.maintain and info.design and info.sow, "garden growth fixture skipped a skill")
    local known = pet.components.pal_genetics.career.garden.known
    plan.flower, plan.mix, plan.save = known[1], known[2], true
    if flowers.ByID[plan.flower].tier > 2 and flowers.ByID[plan.mix].tier > 2 then
        plan.mix = "wild"
        for _, id in ipairs(known) do
            if flowers.ByID[id].tier <= 2 then plan.mix = id break end
        end
    end
    local g = { pet = pet, hive = hive, points = layout.Points(plan),
        seeds = stock("seeds", #points), petals = stock("petals", #points) }
    Q.garden = g
    Q.Track(pet)
    pet:ListenForEvent("pal_work_completed", function(_, event)
        if event.kind == "flower" and Q.garden == g then
            Q.entities[#Q.entities + 1] = event.target
            local ok, planted = pcall(Q.GardenAudit, 1)
            if not ok then print("SHOT_GARDEN_ERROR", planted) return end
            if planted == #g.points and hive.components.childspawner then hive.components.childspawner:StartSpawning() end
            print(planted == #g.points and "SHOT_GARDEN_DONE" or "SHOT_GARDEN_STEP", planted, event.target.prefab)
        end
    end)
    assert(garden.Start(Q.player, pet, plan))
    -- Q.Pet pauses the brain to frame stills. Let the normal behaviour tree
    -- perform travel, work, material escrow and XP, without teleporting to slots.
    pet:RestartBrain()
    print("SHOT_SCENE garden_action", plan.x, plan.z, plan.flower, plan.mix, #g.points)
end

function Q.GardenOpen()
    checkWorld()
    local pet = assert(Q.garden and Q.garden.pet)
    if Q.player:GetDistanceSqToInst(pet) > 36 then
        local x, _, z = pet.Transform:GetWorldPosition()
        Q.player.Physics:Teleport(x, 0, z + 2)
    end
    assert(require("palcraft/quick").Open(Q.player, pet))
end
print("SHOT_GARDEN_READY")
