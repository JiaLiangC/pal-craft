-- Run only in tools/game_review_qa.py's disposable dedicated world.
assert(TheWorld and TheWorld.ismastersim and AllPlayers[1], "joined QA world required")
local record = require("palcraft/record")
local species = require("palcraft/species")
local growth = require("palcraft/pal_growth")
local skills = require("palcraft/pal_skills")
local world = require("palcraft/pal_world_loop")
local Q = { player = AllPlayers[1], entities = {}, pets = {} }
PCShots = Q
Q.x, _, Q.z = Q.player.Transform:GetWorldPosition()
Q.player.components.health:SetInvincible(true)
Q.player.components.hunger:Pause()
Q.player.components.sanity:SetPercent(1)
TheWorld:PushEvent("ms_setclocksegs", { day = 16, dusk = 0, night = 0 })
TheWorld:PushEvent("ms_setphase", "day")
function Q.Spawn(prefab, x, z, built)
    local inst = assert(SpawnPrefab(prefab), prefab)
    inst.Transform:SetPosition(Q.x + (x or 0), 0, Q.z + (z or 0))
    Q.entities[#Q.entities + 1] = inst
    if built then inst:PushEvent("onbuilt", { builder = Q.player }) end
    return inst
end
function Q.Clear()
    for _, inst in ipairs(Q.entities) do if inst:IsValid() then inst:Remove() end end
    Q.entities, Q.pets = {}, {}
    Q.player.components.locomotor:Stop()
    Q.player.Physics:Teleport(Q.x, 0, Q.z + 11)
    for _, inst in ipairs(TheSim:FindEntities(Q.x, 0, Q.z, 28, nil, { "player", "INLIMBO", "FX", "CLASSIFIED" })) do
        if inst.persists and not inst:HasTag("irreplaceable") and not inst:HasTag("multiplayer_portal") then inst:Remove() end
    end
end
function Q.Data(id, level, shiny, gear)
    local d = assert(record.New(id, Q.player.userid))
    d.shiny, d.gear, d.bond = shiny == true, gear, 92
    if level and level > 1 then
        d.level, d.xp = level, growth.XpThresholds[level]
        d.stage = level >= 12 and "evolved" or "morphed"
        if level >= 12 then
            local form = species.Get(id).forms[1]
            d.form, d.rift_affinity = form.id, form.faction
        end
        skills.UnlockDefaults(d)
    end
    return assert(record.Validate(d))
end
function Q.Pet(id, level, shiny, x, z, gear, working)
    local pet = Q.Spawn(species.Get(id).prefab, x, z)
    assert(pet.components.pal_companion:ApplyRecord(Q.Data(id, level, shiny, gear)))
    if working then
        assert(pet.components.pal_worker:SetFollowOnly(false, Q.base))
        pet.components.pal_companion:RefreshOwner()
    else
        pet:StopBrain()
        pet.components.locomotor:Stop()
        pet.components.follower:SetLeader(nil)
        pet:DoTaskInTime(.2, function() pet:StopBrain() pet.components.locomotor:Stop() pet.sg:GoToState("idle") end)
    end
    pet.components.health:SetInvincible(true)
    Q.pets[#Q.pets + 1] = pet
    return pet
end
function Q.Fill(inst, prefab, amount)
    local container = inst.components.container or inst.components.inventory
    local item = assert(SpawnPrefab(prefab))
    if item.components.stackable then item.components.stackable:SetStackSize(amount or 1) end
    assert(container:GiveItem(item), "full " .. inst.prefab)
    return item
end
function Q.Box(x, z, filter, name)
    local box = Q.Spawn("treasurechest", x, z, true)
    local policy = box.components.pal_storage_owner
    policy.filter, policy.auto, policy.box_name = filter, true, name
    require("palcraft/place_names").Sync(policy)
    return box
end
function Q.Tier1()
    Q.Clear()
    local ids = { "pigman", "beefalo", "hound", "firehound", "icehound", "bee" }
    for col, id in ipairs(ids) do
        for row = 1, 3 do
            Q.Pet(id, row == 1 and 1 or 12, row == 3, (col - 3.5) * 6, (row - 2) * 7)
        end
    end
    print("SHOT_SCENE tier1", #Q.pets)
end
function Q.Ecology()
    Q.Clear()
    local ids = { "moonmoth", "saladmander", "shadow_monkey", "cave_bat", "rook", "rocky", "leif", "tallbird", "lightninggoat", "catcoon", "bunnyman", "grassgekko", "penguin", "otter", "lavae" }
    for i, id in ipairs(ids) do Q.Pet(id, 12, i <= 4, ((i - 1) % 5 - 2) * 7, (math.floor((i - 1) / 5) - 1) * 7) end
    print("SHOT_SCENE ecology", #Q.pets)
end
function Q.Camp()
    Q.Clear()
    Q.base = Q.Spawn("pc_dark_terminal", 0, 0, true)
    local b = Q.base.components.pal_base_terminal
    b.level = 5 b:Sync()
    b.name = "灰松营地"
    Q.bed = Q.Spawn("pc_pal_bed", -12, -3, true)
    Q.improved = Q.Spawn("pc_pal_bed_improved", -7, -5, true)
    Q.spa = Q.Spawn("pc_shadow_spa", -8, 1, true)
    Q.feeder = Q.Spawn("pc_pal_feeder", -3, 3, true)
    for _ = 1, 6 do Q.Fill(Q.feeder, "pc_pal_ration", 40) end
    Q.nursery = Q.Spawn("pc_flesh_nursery", 5, -6, true)
    Q.archive = Q.Spawn("pc_pal_archive", 5, 4, true)
    Q.furnace = Q.Spawn("pc_pal_furnace", 11, -3, true)
    Q.post = Q.Spawn("pc_pal_workpost", -11, 7, true)
    Q.wood = Q.Box(-7, 8, "wood", "北林中转箱")
    Q.food = Q.Box(1, 6, "food", "厨房食材仓")
    Q.ore = Q.Box(12, 2, "ore", "矿石仓")
    Q.fuel = Q.Box(13, -6, "fuel", "燃料仓")
    Q.Fill(Q.wood, "log", 40) Q.Fill(Q.wood, "pinecone", 40)
    Q.Fill(Q.food, "meatballs", 40) Q.Fill(Q.food, "pc_pal_ration", 40)
    Q.Fill(Q.ore, "rocks", 40) Q.Fill(Q.fuel, "log", 40)
    Q.pot = Q.Spawn("cookpot", 0, -6, true)
    Q.Spawn("icebox", 2, -9, true)
    Q.Spawn("beebox", -16, -9, true)
    for i = 1, 4 do Q.Spawn("flower", -18 + i, -12) end
    Q.Spawn("farm_soil", -18, -6) Q.Spawn("farm_soil", -16, -5)
    Q.Spawn("ancient_altar", 6, -12, true)
    Q.vein = Q.Spawn("pc_pal_vein", 12, -11, true)
    Q.post.components.pal_workplace.base = b.id
    Q.post.components.pal_workplace.source = Q.wood.components.pal_storage_owner.id
    for i = 1, 9 do Q.Spawn("evergreen", -19 + i % 3 * 3, 6 + math.floor(i / 3) * 3) end
    local pig = Q.Pet("pigman", 20, true, -10, 5, "pc_precision_gear", true)
    Q.profile = pig
    Q.Pet("beefalo", 14, false, -6, 7, "pc_lunar_saddle", true)
    Q.Pet("firehound", 12, false, 2, -4, nil, true)
    Q.Pet("lavae", 12, false, 10, -1, nil, true)
    Q.Pet("bee", 12, true, -14, -7, "pc_queen_crown", true)
    for i, id in ipairs({ "hound", "icehound", "catcoon" }) do
        local pet = Q.Pet(id, 12, i == 1, -10 + i * 1.5, 1, nil)
        assert(pet.components.pal_worker:SetFollowOnly(false, Q.base))
        pet.components.health:SetPercent(.7)
        assert(Q.spa.components.pal_rest:Claim(pet))
        pet.sg:GoToState("pal_resting")
    end
    b:Scan()
    for _, id in ipairs({ "pigman", "beefalo", "hound", "icehound", "firehound", "bee", "moonmoth", "shadow_monkey" }) do world.MarkSpeciesSeen(Q.player.userid, id) end
    local archive = Q.archive.components.pal_archive
    for i, id in ipairs({ "hound", "bee", "icehound", "shadow_monkey", "cave_bat", "rook", "moonmoth", "saladmander", "tallbird" }) do
        local d = Q.Data(id, 12, i % 3 == 1)
        archive.entries[#archive.entries + 1] = { id = "shot_archive_" .. i, record = d, prefab = species.Get(id).sphere or "pc_pal_sphere" }
    end
    b.squads[Q.player.userid] = {}
    for slot, name in ipairs({ "常驻探险队", "暗影裂隙队", "月亮裂隙队" }) do
        local ids = {}
        for i = 1, 3 do ids[i] = archive.entries[(slot - 1) * 3 + i].record.id end
        b.squads[Q.player.userid][slot] = { name = name, ids = ids }
    end
    print("SHOT_SCENE camp", #Q.entities, #Q.pets, b.id)
end
function Q.Gear()
    Q.Clear()
    local gear = { "pc_dragon_collar", "pc_queen_crown", "pc_dreadstone_collar", "pc_void_fang", "pc_lunar_blade", "pc_lunar_collar", "pc_precision_gear" }
    local ids = { "pigman", "bee", "rook", "hound", "icehound", "beefalo", "pigman" }
    for i, id in ipairs(ids) do Q.Pet(id, 12, i % 2 == 0, (i - 4) * 5, -4, gear[i]) end
    local spheres = { "pc_pal_sphere", "pc_bait_sphere", "pc_night_sphere", "pc_heavy_sphere", "pc_void_sphere", "pc_lunar_sphere" }
    for i, prefab in ipairs(spheres) do
        Q.Spawn(prefab, (i - 3.5) * 4, 5)
        local full = Q.Spawn(prefab, (i - 3.5) * 4, 8)
        assert(full.components.pal_capture:SetRecord(Q.Data("pigman", 12, i == 1)))
    end
    Q.Spawn("pigking", 13, 6)
    Q.Spawn("pc_tribute_crate", 9, 7)
    print("SHOT_SCENE gear", #Q.pets)
end
function Q.Districts()
    local b = Q.base.components.pal_base_terminal
    b.radius = 12
    Q.wood.Transform:SetPosition(Q.x - 11, 0, Q.z + 9)
    Q.dest = Q.Box(2, 2, "wood", "一号木材仓")
    Q.Spawn("pc_pal_bed", 9, -4, true)
    local zone, pig, bull = Q.post.components.pal_workplace, Q.pets[1], Q.pets[2]
    for _, pet in ipairs({ pig, bull }) do
        pet:StopBrain()
        pet.components.pal_worker:CancelJob()
        pet.components.inventory:DropEverything()
    end
    zone.destination = Q.dest.components.pal_storage_owner.id
    assert(zone:Assign(pig, false)) assert(zone:Assign(bull, false))
    bull.components.pal_career.profile.duty_role = "haul"
    bull.components.pal_career.profile.duty_mode = "only"
    zone:SyncHauler(bull.components.pal_career.profile)
    pig.Transform:SetPosition(Q.x - 10, 0, Q.z + 8)
    bull.Transform:SetPosition(Q.x - 10, 0, Q.z + 8)
    local logs = SpawnPrefab("log") logs.components.stackable:SetStackSize(6)
    assert(pig.components.inventory:GiveItem(logs))
    assert(pig.components.pal_worker:Unload(b, Q.wood) > 0)
    assert(require("palcraft/outpost").Load(b, bull, Q.wood))
    assert(TheWorld.components.pal_society.duos[Q.player.userid].golden_loggers)
    print("SHOT_REAL_HANDOFF_AND_DUO")
    Q.Open()
end
function Q.Bag()
    local bag = Q.Fill(Q.player, "pc_sphere_bag")
    for i, id in ipairs({ "pigman", "beefalo", "hound", "firehound", "icehound", "bee" }) do
        local prefab = ({ "pc_pal_sphere", "pc_bait_sphere", "pc_night_sphere", "pc_heavy_sphere", "pc_void_sphere", "pc_lunar_sphere" })[i]
        local ball = SpawnPrefab(prefab)
        assert(ball.components.pal_capture:SetRecord(Q.Data(id, 12, i % 2 == 0)))
        assert(bag.components.container:GiveItem(ball))
    end
    Q.player.components.inventory:ReturnActiveItem()
    bag.components.container:Open(Q.player)
    print("SHOT_BAG_OPEN", bag.GUID)
end
function Q.Enrich()
    local b = Q.base.components.pal_base_terminal
    assert(Q.profile.components.pal_worker:SetFollowOnly(true))
    for _, id in ipairs({ "deerclops", "moose", "antlion", "bearger", "dragonfly" }) do
        assert(world.RecordBossKill(id, Q.player.userid, { Q.profile }))
    end
    Q.profile.components.pal_worker:SetFollowOnly(false, Q.base)
    print("SHOT_WORKPLAN", require("palcraft/work_plan").Apply(b, Q.player, Q.profile, { role = "chop", area = Q.post.components.pal_workplace.id }))
    local fire = Q.Spawn("campfire", -4, -8, true)
    fire.components.fueled:SetPercent(1)
    for _, id in ipairs(require("palcraft/strings").SpeciesOrder) do world.MarkSpeciesSeen(Q.player.userid, id) end
    local society = TheWorld.components.pal_society
    for _ = 1, 100 do
        society.stray_days[b.id] = nil
        local visitor = world.TrySpawnStray(Q.base, TheWorld.state.cycles)
        if visitor then print("SHOT_STRAY", visitor.prefab) break end
    end
    for i = 1, 3 do Q.Fill(Q.player, "pc_pal_sphere") end
    Q.Fill(Q.player, "meatballs", 20)
    print("SHOT_ENRICHED")
end
function Q.Capture()
    Q.Clear()
    Q.player.Physics:Teleport(Q.x, 0, Q.z + 3)
    Q.wild = Q.Spawn("pigman", 3, 0)
    Q.wild:StopBrain()
    Q.wild.components.health:SetPercent(.3)
    Q.wild._pal_wild_roll = require("palcraft/pal_traits").RollWild("pigman", {})
    Q.wild._pal_wild_roll.shiny = true
    Q.wild.AnimState:SetMultColour(.85, .65, 1, 1)
    Q.empty = Q.Fill(Q.player, "pc_bait_sphere")
    Q.player.components.inventory:RemoveItem(Q.empty)
    Q.player.components.inventory:GiveActiveItem(Q.empty)
    for i = 1, 5 do Q.Spawn("evergreen", -10 + i * 5, -9) end
    print("SHOT_SCENE capture", Q.wild.GUID)
end
function Q.Open()
    local b = assert(Q.base.components.pal_base_terminal)
    Q.player.Physics:Teleport(Q.x + 1, 0, Q.z + 3)
    require("palcraft/network").Reply(Q.player, { version = 4, request_id = 0, ok = true, open = "management",
        snapshot = require("palcraft/management").BuildCampSnapshot(b, Q.player) })
end
function Q.Archive()
    Q.player.Physics:Teleport(Q.x + 4, 0, Q.z + 4)
    Q.player._pc_archive_open = Q.archive
    require("palcraft/network").Reply(Q.player, { version = 4, request_id = 0, ok = true, open = "archive",
        snapshot = Q.archive.components.pal_archive:Snapshot(Q.player) })
end
function Q.Winter()
    local contents = {}
    for _, item in pairs(Q.feeder.components.container.slots) do contents[#contents + 1] = item end
    for _, item in ipairs(contents) do item:Remove() end
    for _, row in ipairs({ { "cutgrass", 2 }, { "honey", 2 }, { "meat_dried", 3 }, { "log", 2 } }) do
        for _ = 1, row[2] do Q.Fill(Q.feeder, row[1], 40) end
    end
    for i, pet in ipairs(Q.pets) do
        pet.components.pal_worker:CancelJob()
        pet.Physics:Teleport(Q.x - 7 + (i - 1) % 3 * 3, 0, Q.z + math.floor((i - 1) / 3) * 3)
    end
    local before = TheWorld.state.cycles
    c_skip(10)
    TheWorld:DoTaskInTime(.1, function()
        Q.feeder.components.pal_feeder:RefreshState()
        assert(TheWorld.state.cycles - before == 10)
        assert(Q.feeder.components.pal_feeder.food_count > 0)
        for _, pet in ipairs(Q.pets) do assert(pet.components.pal_sanity.hunger > 30) end
        TheWorld:PushEvent("ms_setseason", "winter")
        TheWorld:PushEvent("ms_setsnowlevel", 1)
        TheWorld:PushEvent("ms_forceprecipitation", true)
        print("SHOT_FASTFORWARD", before, TheWorld.state.cycles, Q.feeder.components.pal_feeder.food_count)
    end)
end
print("SHOT_SCENES_READY", Q.player.userid, Q.x, Q.z)
