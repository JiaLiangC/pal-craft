-- Run only in tools/game_review_qa.py's disposable dedicated world.
assert(TheWorld and TheWorld.ismastersim and AllPlayers[1], "joined QA world required")
assert(TheNet:GetServerName() == "PalCraftScreenshotQA", "disposable screenshot cluster required")
local record = require("palcraft/record")
local species = require("palcraft/species")
local growth = require("palcraft/pal_growth")
local skills = require("palcraft/pal_skills")
local world = require("palcraft/pal_world_loop")
local previous = rawget(_G, "PCShots")
local Q = { player = AllPlayers[1], entities = {}, pets = {}, turf = {} }
PCShots = Q
Q.x, _, Q.z = Q.player.Transform:GetWorldPosition()
-- Keep the portal out of the frame. Select existing walkable land before
-- clearing the disposable set; do not move the portal or alter the terrain.
local function clearStage(x, z)
    local map = TheWorld.Map
    for i = -18, 18, 3 do
        for j = -12, 12, 3 do
            if not map:IsPassableAtPoint(x+i, 0, z+j) or map:IsOceanAtPoint(x+i, 0, z+j, true) then return false end
        end
    end
    return true
end
if previous and previous.player == Q.player then
    previous.Clear()
    Q.x, Q.z = previous.x, previous.z
else
    for _, offset in ipairs({{0,24},{0,-24},{24,0},{-24,0},{24,24},{-24,24},{24,-24},{-24,-24}}) do
        local x,z = Q.x + offset[1], Q.z + offset[2]
        if clearStage(x,z) then Q.x,Q.z = x,z break end
    end
end
Q.player.Physics:Teleport(Q.x, 0, Q.z + 5)
Q.player.components.health:SetInvincible(true)
Q.player.components.hunger:Pause()
Q.player.components.sanity:SetPercent(1)
TheWorld:PushEvent("ms_setclocksegs", { day = 16, dusk = 0, night = 0 })
TheWorld:PushEvent("ms_setphase", "day")
function Q.Climate(mode)
    Q.climate = mode or "noon"
    TheWorld:PushEvent("ms_setprecipitationmode", "never")
    TheWorld:PushEvent("ms_forceprecipitation", false)
    TheWorld:PushEvent("ms_setmoisturescale", 0)
    if Q.climate ~= "winter" then
        TheWorld:PushEvent("ms_setseason", "autumn")
        TheWorld:PushEvent("ms_setsnowlevel", 0)
    end
    local night = Q.climate == "night"
    TheWorld:PushEvent("ms_setclocksegs", { day = night and 0 or 16, dusk = 0, night = night and 16 or 0 })
    TheWorld:PushEvent("ms_setphase", night and "night" or "day")
end
Q.Climate()
function Q.Spawn(prefab, x, z, built)
    local inst = assert(SpawnPrefab(prefab), prefab)
    inst.Transform:SetPosition(Q.x + (x or 0), 0, Q.z + (z or 0))
    Q.entities[#Q.entities + 1] = inst
    if built then inst:PushEvent("onbuilt", { builder = Q.player }) end
    return inst
end
function Q.Clear()
    for _, task in ipairs(Q.tasks or {}) do task:Cancel() end
    Q.tasks, Q.evidence, Q.base = {}, {}, nil
    Q.source, Q.dest, Q.vein, Q.enemy = nil, nil, nil, nil
    for _, inst in ipairs(Q.entities) do if inst:IsValid() then inst:Remove() end end
    for _, tile in pairs(Q.turf) do TheWorld.Map:SetTile(tile.x, tile.z, tile.original) end
    Q.turf = {}
    Q.entities, Q.pets = {}, {}
    Q.player.components.locomotor:Stop()
    Q.player.Physics:Teleport(Q.x, 0, Q.z + 5)
    for _, inst in ipairs(TheSim:FindEntities(Q.x, 0, Q.z, 28, nil, { "player", "INLIMBO", "FX", "CLASSIFIED" })) do
        if inst.persists and not inst:HasTag("irreplaceable") and not inst:HasTag("multiplayer_portal") then inst:Remove() end
    end
    Q.Climate()
end
function Q.Data(id, level, shiny, gear, combat)
    local d = assert(record.New(id, Q.player.userid))
    d.shiny, d.gear, d.bond = shiny == true, gear, 92
    -- A high-level fixture has passed through both unlocks, not just its
    -- final evolution. Skipping Lv.5 leaves the maintenance slot empty.
    if level and level >= 5 then
        d.level, d.xp, d.stage = 5, growth.XpThresholds[5], "morphed"
        skills.UnlockDefaults(d)
    end
    if level and level > 1 then d.level, d.xp = level, growth.XpThresholds[level] end
    if level and level >= 12 then
        local form = species.Get(id).forms[combat and combat.branch or 1]
        d.stage, d.form, d.rift_affinity = "evolved", form.id, form.faction
        skills.UnlockDefaults(d)
        if combat and combat.move then
            assert(skills.SetMode(d,"combat"))
            assert(skills.Knows(d,combat.move) and skills.Compatible(d,combat.move))
            for slot, move in ipairs(d.skills) do
                if move == combat.move then d.skills[1], d.skills[slot] = move, d.skills[1] break end
            end
            if not skills.IsEquipped(d,combat.move) then assert(skills.EquipSkill(d,1,combat.move)) end
        end
    end
    if combat and combat.base then
        d.stage, d.form, d.rift_affinity = "morphed", "base", nil
        skills.NormalizePresets(d)
    end
    return assert(record.Validate(d))
end
function Q.Pet(id, level, shiny, x, z, gear, working, combat)
    local pet = Q.Spawn(species.Get(id).prefab, x, z)
    assert(pet.components.pal_companion:ApplyRecord(Q.Data(id, level, shiny, gear, combat)))
    if working then
        assert(pet.components.pal_worker:SetFollowOnly(false, Q.base))
        pet.components.pal_companion:RefreshOwner()
    else
        pet:StopBrain()
        pet.components.locomotor:Stop()
        pet.components.follower:SetLeader(nil)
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
            -- Front row is physically closer. Narrow its world-space pitch
            -- to keep all six columns inside the same on-screen margins.
            local pitch = ({3.78, 3.12, 2.46})[row]
            Q.Pet(id, row == 1 and 1 or 12, row == 3, (col - 3.5) * pitch, (row - 2) * 4.55)
        end
    end
    print("SHOT_SCENE tier1", #Q.pets)
end
function Q.Ecology()
    Q.Clear()
    local ids = { "moonmoth", "saladmander", "shadow_monkey", "cave_bat", "rook", "rocky", "leif", "tallbird", "lightninggoat", "catcoon", "bunnyman", "grassgekko", "penguin", "otter", "lavae" }
    for i, id in ipairs(ids) do
        local row = math.floor((i - 1)/5)
        Q.Pet(id, 12, i <= 4, ((i-1)%5-2) * (4.45-.64*row), (row-1)*4.2)
    end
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
    for _, inst in ipairs(Q.entities) do
        local x, y, z = inst.Transform:GetWorldPosition()
        inst.Transform:SetPosition(Q.x + (x-Q.x)*.60, y, Q.z + (z-Q.z)*.60)
    end
    print("SHOT_SCENE camp", #Q.entities, #Q.pets, b.id)
end
function Q.Gear()
    Q.Clear()
    local gear = { "pc_dragon_collar", "pc_queen_crown", "pc_dreadstone_collar", "pc_void_fang", "pc_lunar_blade", "pc_lunar_collar", "pc_precision_gear" }
    local ids = { "pigman", "bee", "rook", "hound", "icehound", "beefalo", "pigman" }
    for i, id in ipairs(ids) do
        local pet = Q.Pet(id, 12, i % 2 == 0, ((i-1)%4-1.5)*3.8, -3.8+math.floor((i-1)/4)*3.8, gear[i])
        pet.sg:GoToState("idle")
        pet.AnimState:PlayAnimation("idle", true)
    end
    local spheres = { "pc_pal_sphere", "pc_bait_sphere", "pc_night_sphere", "pc_heavy_sphere", "pc_void_sphere", "pc_lunar_sphere" }
    for i, prefab in ipairs(spheres) do
        Q.Spawn(prefab, (i - 3.5) * 1.75, 2.4)
        local full = Q.Spawn(prefab, (i - 3.5) * 1.75, 3.9)
        assert(full.components.pal_capture:SetRecord(Q.Data("pigman", 12, i == 1)))
    end
    Q.Spawn("pc_tribute_crate", 4.5, 0)
    print("SHOT_SCENE gear", #Q.pets)
end
function Q.Districts()
    local b = Q.base.components.pal_base_terminal
    b.radius = 12 * .60 -- Keep the scaled field post and relay chest outside camp.
    Q.wood.Transform:SetPosition(Q.x - 6.6, 0, Q.z + 5.4)
    Q.dest = Q.Box(2, 2, "wood", "一号木材仓")
    Q.Spawn("pc_pal_bed", 6.3, -2.4, true)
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
    pig.Transform:SetPosition(Q.x - 6, 0, Q.z + 4.8)
    bull.Transform:SetPosition(Q.x - 5, 0, Q.z + 4.8)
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
    Q.bag = bag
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
function Q.Study()
    -- A real peer for the comparison and a compatible book for the drawer.
    Q.peer = Q.Pet("hound", 1, false, 2, 0, nil, true)
    Q.study = assert(SpawnPrefab("pc_skill_book"))
    assert(Q.study:SetSkillBook("tidy_pickup", 1, "tribute"))
    assert(Q.player.components.inventory:GiveItem(Q.study))
    Q.gear_box = Q.Box(-3, 0, "all", "工具仓")
    Q.stored_gear = Q.Fill(Q.gear_box, "pc_work_gear", 1)
    Q.Fill(Q.gear_box, "pc_shield_collar", 1)
    Q.base.components.pal_base_terminal:Scan()
    Q.Open()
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
        Q.Climate("winter")
        print("SHOT_FASTFORWARD", before, TheWorld.state.cycles, Q.feeder.components.pal_feeder.food_count)
    end)
end
function Q.ProfileEvolution(level)
    local p = Q.profile
    p:StopBrain()
    p.components.pal_worker:CancelJob()
    local d = assert(record.New("pigman", Q.player.userid))
    level = level or 20
    d.level, d.xp, d.stage, d.bond, d.gear = level, growth.XpThresholds[level], "morphed", 92, "pc_precision_gear"
    d.shiny = false
    skills.UnlockDefaults(d)
    assert(p.components.pal_companion:ApplyRecord(d))
    assert(growth.CanEvolve(p))
    Q.Open()
end
function Q.GrowthDesk()
    Q.Clear()
    Q.base = Q.Spawn("pc_dark_terminal", 0, 0, true)
    Q.profile = Q.Pet("pigman",5,false,-2,0,nil,true)
    local ice = Q.Pet("icehound",12,false,2,0,nil,true,{branch=2,move="cold_breath"})
    assert(skills.SetPreset(ice,"adventure"))
    if not skills.IsEquipped(ice,"cold_breath") then assert(skills.EquipSkill(ice,1,"cold_breath")) end
    Q.study = assert(SpawnPrefab("pc_skill_book"))
    assert(Q.study:SetSkillBook("tidy_pickup",1,"tribute"))
    assert(Q.player.components.inventory:GiveItem(Q.study))
    Q.base.components.pal_base_terminal:Scan()
    Q.ProfileEvolution(12)
end
function Q.Incubate()
    Q.player.Physics:Teleport(Q.nursery.Transform:GetWorldPosition())
    local container = Q.nursery.components.container
    for slot, id in ipairs({ "firehound", "icehound" }) do
        local ball = assert(SpawnPrefab("pc_pal_sphere"))
        assert(ball.components.pal_capture:SetRecord(Q.Data(id, 12)))
        assert(container:GiveItem(ball, slot))
    end
    local jelly = assert(SpawnPrefab("royal_jelly"))
    assert(container:GiveItem(jelly, 3))
    assert(Q.nursery.components.pal_nursery:Begin(Q.player))
    Q.nursery.components.pal_nursery:Schedule(300, 480)
    Q.vein.durability = 70
    Q.vein._pal_durability:set(70)
    Q.Open()
end
function Q.ActionBase()
    Q.Clear()
    Q.base = Q.Spawn("pc_dark_terminal", 0, -12, true)
    local b = Q.base.components.pal_base_terminal
    b.level, b.replant = 5, false
    b:Sync()
    return b
end
-- Set up the stage before recording, then start the actual brains together.
function Q.Release()
    local starts = Q.starts
    Q.starts = nil
    for _, start in ipairs(starts or {}) do start() end
end
local function startBrain(pet)
    local function start()
        pet:RestartBrain()
        pet.components.pal_companion:RefreshOwner()
    end
    if Q.starts then table.insert(Q.starts, start) else start() end
end
function Q.Track(pet)
    local animations = require("palcraft/animations")
    if pet.pal_species.id == "pigman" then
        local previous, phase
        Q.tasks[#Q.tasks+1] = pet:DoPeriodicTask(FRAMES,function()
            local mem, anim = pet.sg.statemem, pet.AnimState
            local route = mem.route
            if not route or not route.insert then return end
            local step = mem.preparing and "prepare" or mem.settling and "recover" or "core"
            if previous == mem and phase == step then return end
            local clip = step == "core" and route.name or route[step]
            if not anim:IsCurrentAnimation(clip) then return end
            previous, phase = mem, step
            local proof = Q.evidence
            proof.strokes = proof.strokes or {}
            proof.strokes[#proof.strokes+1] = {
                id=pet.GUID, phase=step, clip=clip, level=route.level, source=route.source,
                bank=pet._pc_rig_bank, build=anim:GetBuild(), skin=pet._pc_native_skin,
                facings=animations.Facings(pet), painted=pet._pc_painted == true,
            }
        end)
    end
    pet:ListenForEvent("pal_motion_cue", function(_, cue)
        if cue.id ~= "impact" then return end
        local e, anim = Q.evidence, pet.AnimState
        e.contacts = e.contacts or {}
        e.contacts[cue.clip] = (e.contacts[cue.clip] or 0) + 1
        local spec = animations.Clip(pet,cue.clip)
        local physical_frame = cue.frame-(spec and spec.preframes or 0)
        if not anim:IsCurrentAnimation(animations.Name(pet,cue.clip)) or anim:GetCurrentAnimationFrame() ~= physical_frame then
            e.desync = (e.desync or 0)+1
        end
        if cue.clip == "chop" and pet.pal_species.id == "pigman" then
            local route = pet.sg.statemem.route
            e.axe = e.axe or {}
            e.axe[#e.axe+1] = {id=pet.GUID, target=cue.target and cue.target.GUID,
                bank=pet._pc_rig_bank, build=anim:GetBuild(), skin=pet._pc_native_skin,
                clip=route and anim:IsCurrentAnimation(route.name) and route.name or nil,
                level=route and route.level, source=route and route.source, frame=anim:GetCurrentAnimationFrame(),
                facings=animations.Facings(pet), painted=pet._pc_painted == true}
        end
        if cue.skill then
            e.skills = e.skills or {}
            e.skills[cue.skill] = (e.skills[cue.skill] or 0) + 1
            e.skill_clips = e.skill_clips or {}
            e.skill_clips[cue.skill] = cue.clip
        end
    end)
    pet:ListenForEvent("pal_skill_hit", function(_, hit)
        if not hit.healing or not hit.target or hit.target == pet or not hit.target:IsValid()
            or type(hit.actual) ~= "number" or hit.actual <= 0 then return end
        local e = Q.evidence
        e.skills, e.recipients = e.skills or {}, e.recipients or {}
        e.skills[hit.skill] = (e.skills[hit.skill] or 0) + 1
        e.recipients[#e.recipients+1] = {
            skill=hit.skill,source=pet.GUID,target=hit.target.GUID,actual=hit.actual,
        }
    end)
    pet:ListenForEvent("pal_work_completed", function(_, event)
        local kind = event.kind
        Q.evidence[kind] = (Q.evidence[kind] or 0) + 1
        local w = pet.components.pal_worker
        if kind == "haul" and pet.pal_species.id == "beefalo" then
            Q.evidence.loaded = w:CargoCount()
            Q.evidence.layer = pet._pc_cargo_layer
            Q.evidence.native_cargo = pet._pc_native_cargo
            Q.evidence.skin = pet._pc_native_skin
        elseif kind == "deliver" and Q.dest and Q.dest:IsValid() then
            Q.evidence.unloaded = Q.dest.components.container:Has("log",12)
            Q.evidence.empty = w:CargoCount() == 0 and pet._pc_cargo_layer == nil
        end
    end)
end
function Q.Work(pet, kind, target, nextKind, nextTarget)
    local w = pet.components.pal_worker
    assert(w:SetFollowOnly(false, Q.base))
    assert(skills.SetMode(pet, "work"))
    Q.Track(pet)
    if nextKind then
        local function finished(_, event)
            if event.kind ~= kind then return end
            pet:RemoveEventCallback("pal_work_completed",finished)
            Q.tasks[#Q.tasks+1] = pet:DoTaskInTime(.6, function()
                if nextTarget:IsValid() then w:Assign({kind=nextKind,target=nextTarget,field=true}) end
            end)
        end
        pet:ListenForEvent("pal_work_completed", finished)
    end
    assert(w:Assign({ kind = kind, target = target, field = true }))
    startBrain(pet)
    return w
end
function Q.ActionChop()
    Q.ActionBase()
    for i = 1, 6 do Q.Spawn("evergreen", -9+i*2.6, -5) end
    local pig = Q.Pet("pigman", 12, false, -1.5, .78)
    local tree = Q.Spawn("evergreen", .4, 0)
    tree.components.growable:SetStage(3)
    local tool = tree.components.workable
    Q.evidence.initial_work = tool:GetWorkLeft()
    Q.evidence.axe_target, Q.evidence.axe_actor = tree.GUID, pig.GUID
    Q.evidence.strikes = {}
    local worked = tool.WorkedBy_Internal
    tool.WorkedBy_Internal = function(self, worker, ...)
        if worker == pig and self:GetWorkAction() == ACTIONS.CHOP then
            table.insert(Q.evidence.strikes, pig.AnimState:GetCurrentAnimationFrame())
        end
        return worked(self, worker, ...)
    end
    pig:ListenForEvent("itemget",function(_, data)
        if data.item and data.item.prefab == "log" then Q.evidence.timber = true end
    end)
    Q.Work(pig, "chop", tree)
end
function Q.ActionHaul()
    local b = Q.ActionBase()
    Q.source = Q.Box(-6, -1, "wood", "田间中转箱")
    Q.dest = Q.Box(6, -1, "wood", "主仓")
    for i = 1, 5 do Q.Spawn("farm_plant_carrot", -8+i*3, -5) end
    local bull = Q.Pet("beefalo", 12, false, -5, 0)
    local w = bull.components.pal_worker
    local logs = Q.Fill(Q.source, "log", 12)
    assert(Q.source.components.container:RemoveItem(logs, true))
    logs.Transform:SetPosition(Q.x-6,0,Q.z)
    w.plan = { role="haul", destination=Q.dest.components.pal_storage_owner.id }
    w.route_open = true
    b:Scan()
    Q.Work(bull, "haul", logs, "deliver", Q.dest)
    bull:ListenForEvent("pal_work_completed",function(_,event)
        if event.kind=="deliver" then
            bull:DoTaskInTime(0,function()
                bull:StopBrain()
                bull.components.locomotor:Stop()
                bull.sg:GoToState("idle")
            end)
        end
    end)
end
function Q.ActionFarm()
    Q.ActionBase()
    local box = Q.Box(0, -7, "all", "种子仓")
    Q.Fill(box, "seeds", 40)
    Q.base.components.pal_base_terminal:Scan()
    local function plot(prefab, x, z, stage)
        local map = TheWorld.Map
        local tx, tz = map:GetTileCoordsAtPoint(Q.x+x, 0, Q.z+z)
        local key = tx..":"..tz
        Q.turf[key] = Q.turf[key] or { x=tx, z=tz, original=map:GetTileAtPoint(Q.x+x,0,Q.z+z) }
        map:SetTile(tx, tz, WORLD_TILES.FARMING_SOIL)
        assert(map:GetTileAtPoint(Q.x+x, 0, Q.z+z) == WORLD_TILES.FARMING_SOIL)
        local target = Q.Spawn(prefab, x, z)
        if stage then target.components.growable:SetStage(stage) end
        return target
    end
    local soil = plot("farm_soil", -3, 0)
    for i=1,5 do
        if i == 2 then plot("farm_soil", -6+i*2, -3)
        else plot("farm_plant_carrot", -6+i*2, -3, 5) end
    end
    local crop = plot("farm_plant_carrot", 0, 0, 3)
    local ripe = plot("farm_plant_carrot", 3, 0, 5)
    local gekko = Q.Pet("grassgekko", 5, false, -4, 0)
    local rabbit = Q.Pet("bunnyman", 5, false, 4, 0)
    local butterfly = Q.Pet("butterfly", 5, false, 1, -1)
    Q.Work(gekko, "plant", soil, "water", crop)
    Q.Work(rabbit, "harvest", ripe)
    Q.Work(butterfly, "tend", crop)
end
function Q.ActionGather()
    Q.ActionBase()
    Q.Spawn("ancient_altar", -5, -3, true)
    Q.vein = Q.Spawn("pc_pal_vein", -4, -1, true)
    local rock = Q.Spawn("rock1", -1, -1)
    local rocky = Q.Pet("rocky", 5, false, -5, 0)
    Q.Work(rocky, "mine", Q.vein)
    local mole = Q.Pet("mole", 5, false, -1, 0)
    Q.Work(mole, "mine", rock)
    local bush = Q.Spawn("berrybush", 3, -1)
    local cat = Q.Pet("catcoon", 5, false, 2, 0)
    Q.Work(cat, "gather", bush)
    local grass = Q.Spawn("grass", 5, -1)
    local rabbit = Q.Pet("rabbit", 5, false, 5, 0)
    Q.Work(rabbit, "gather", grass)
end
function Q.ActionFish()
    local b = Q.ActionBase()
    b.production_targets.fish = 1
    -- A short disposable shoreline places the authorised bin on an actual
    -- boat. Clear restores the tiles before the next stage.
    local map = TheWorld.Map
    local tx,tz = map:GetTileCoordsAtPoint(Q.x-10,0,Q.z)
    for x=tx-2,tx+1 do
        for z=tz-2,tz+2 do
            Q.turf[x..":"..z] = {x=x,z=z,original=map:GetTile(x,z)}
            map:SetTile(x,z,WORLD_TILES.OCEAN_COASTAL)
        end
    end
    local bx,_,bz = map:GetTileCenterPoint(tx,tz)
    local boat = Q.Spawn("boat",bx-Q.x,bz-Q.z)
    local bin = Q.Spawn("fish_box",bx-Q.x+2.5,bz-Q.z,true)
    assert(map:GetPlatformAtPoint(bin.Transform:GetWorldPosition())==boat)
    bin.components.pal_storage_owner.auto = true
    local pond = Q.Spawn("pond",2.25,0)
    local pet = Q.Pet("otter",12,false,.05,.55,nil,false,{branch=2})
    local rod = Q.Spawn("fishingrod",0,0)
    assert(pet.components.inventory:GiveItem(rod))
    local uses = rod.components.finiteuses:GetUses()
    b:Scan()
    assert(b:FishStorage("pondfish")==bin)
    pet:ListenForEvent("pal_work_completed",function(_,event)
        if event.kind=="fish" then
            local cargo = pet.components.pal_worker:Cargo()
            Q.evidence.rod_used = uses-rod.components.finiteuses:GetUses()
            Q.evidence.catch = cargo and cargo.prefab
        elseif event.kind=="deliver" then
            Q.evidence.fish_stored = bin.components.container:Has("pondfish",1)
        end
    end)
    Q.Work(pet,"fish",pond,"deliver",bin)
end
local function countAttack(_, event)
    local attacker = event.attacker
    if attacker and attacker.pal_species and (event.damageresolved or event.damage or 0) > 0 then
        Q.evidence.hits=(Q.evidence.hits or 0)+1
        Q.evidence.attackers[attacker.pal_species.id] = true
    end
end
function Q.ActionCombat(baseForms, lanes)
    Q.ActionBase()
    local function opponent(id,x,z)
        local enemy = Q.Spawn(id,x,z)
        enemy:StopBrain()
        enemy:FacePoint(Q.x+x+2,0,Q.z+z)
        enemy.components.health:SetMaxHealth(100000)
        enemy:ListenForEvent("attacked", countAttack)
        return enemy
    end
    Q.evidence.attackers = {}
    Q.enemy = not lanes and opponent("tallbird",0,-1) or nil
    local moves = { "pack_pounce", "flame_combo", "cold_breath" }
    for i,id in ipairs({"hound","firehound","icehound"}) do
        local x = (i-2)*(lanes and 4.3 or 2.1)
        local z = lanes and (i==2 and -.65 or .45) or (i == 2 and 1 or 0)
        local pet = Q.Pet(id, 12, false, lanes and x+1.2 or x, z, nil, false,
            {branch = i == 1 and 1 or 2, move = moves[i], base = baseForms and i == 1})
        assert(skills.SetMode(pet, "combat"))
        assert(skills.IsEquipped(pet, moves[i]))
        local enemy = Q.enemy or opponent("spider",x-1.35,z)
        pet:FacePoint(enemy.Transform:GetWorldPosition())
        Q.Track(pet)
        if lanes then
            -- Stagger the actual aggro event, never the skills or their clocks.
            local delay = .5 + (i-1)*1.35
            Q.starts[#Q.starts+1] = function()
                Q.tasks[#Q.tasks+1] = Q.player:DoTaskInTime(delay, function()
                    enemy.components.combat:SetTarget(pet)
                    pet.components.combat:SetTarget(enemy)
                    startBrain(pet)
                end)
            end
        else
            pet.components.combat:SetTarget(enemy)
            startBrain(pet)
        end
    end
    if Q.enemy then Q.enemy.components.combat:SetTarget(Q.pets[2]) end
end
function Q.ActionSleep()
    Q.ActionBase()
    Q.Climate("night")
    local fire = Q.Spawn("campfire", 0, 2.8, true)
    fire.components.fueled:SetPercent(.65)
    for i,id in ipairs({"hound","pigman"}) do
        local x = i==1 and -3 or 3
        local bed = Q.Spawn("pc_pal_bed", x, 0, true)
        local pet = Q.Pet(id, 5, false, x, 0)
        assert(pet.components.pal_worker:SetFollowOnly(false,Q.base))
        assert(bed.components.pal_rest:Claim(pet))
        pet.components.pal_worker.rest_target=bed
        pet.sg:GoToState("pal_resting")
    end
    Q.feeder=Q.Spawn("pc_pal_feeder",0,-2,true)
    local food=Q.Fill(Q.feeder,"pc_pal_ration",40)
    local bee=Q.Pet("bee",5,false,0,-1)
    assert(bee.components.pal_worker:SetFollowOnly(false,Q.base))
    bee.components.pal_sanity.hunger=20
    assert(require("components/pal_feeder").Feed(bee,food))
    Q.evidence.fed=true
end
function Q.ActionSpa()
    Q.ActionBase()
    Q.spa=Q.Spawn("pc_shadow_spa",0,0,true)
    for i,id in ipairs({"hound","icehound","catcoon"}) do
        local angle = (i-1)*2*math.pi/3 + math.pi/2
        local pet=Q.Pet(id,12,false,1.8*math.cos(angle),1.8*math.sin(angle))
        assert(pet.components.pal_worker:SetFollowOnly(false,Q.base))
        pet.components.health:SetInvincible(false) -- The spa heals through Health:DoDelta.
        pet.components.health:SetPercent(.5)
        assert(Q.spa.components.pal_rest:Claim(pet))
        pet.components.pal_worker.rest_target=Q.spa
        pet.sg:GoToState("pal_resting")
    end
    Q.spa.components.pal_rest:Tick(10)
    Q.evidence.recovered=false
    for i=1,3 do Q.Spawn("flower",-5+i*2,-3) end
end
function Q.ActionEvolve()
    Q.ActionBase()
    local pet=Q.Pet("pigman",1,false,0,0)
    local d=assert(record.New("pigman",Q.player.userid))
    d.shiny=false
    d.level,d.xp,d.stage,d.bond=12,growth.XpThresholds[12],"morphed",92
    skills.UnlockDefaults(d)
    assert(pet.components.pal_companion:ApplyRecord(d))
    pet:ListenForEvent("pal_evolution_revealed",function(_, data)
        if data.interrupted then return end
        assert(data.stage == "evolved" and data.form == "forest_foreman")
        assert(pet._pc_appearance.form == "forest_foreman" and pet._pc_appearance.shiny == false)
        Q.evidence.evolver_guid = pet.GUID
        Q.evidence.evolved=true
        print("SHOT_EVOLUTION_REVEALED", pet.GUID)
        pet.components.talker:Say("Lv.12 正式进化 · 林场领班！")
    end)
    Q.evolver=pet
    Q.Pet("pigman",1,false,-4,0)
    Q.Spawn("pc_pal_bed",4,-1,true)
end
function Q.TriggerEvolution()
    assert(growth.Evolve(Q.evolver))
end
function Q.Compare()
    Q.ActionBase()
    local specs={{"裸装一阶",1,false,nil},{"二阶进化",12,false,nil},{"特殊变异",12,true,nil},
        {"随身装备",12,false,"pc_queen_crown"},{"不变石幼崽",12,false,nil}}
    for i,row in ipairs(specs) do
        local pet=Q.Pet("pigman",row[2],row[3],(i-3)*3,0,row[4])
        local d=pet.components.pal_companion:GetRecord()
        d.nickname=row[1]
        if i==5 then d.everstone=true d.career.visual_stage="cub" end
        assert(pet.components.pal_companion:ApplyRecord(d))
        pet:FacePoint(Q.x + (i-3)*3, 0, Q.z + 5)
    end
end
function Q.Audit(name)
    local animations = require("palcraft/animations")
    if name:match("^22_") then
        assert(Q.enemy:IsValid() and not Q.enemy.components.health:IsDead())
    end
    if name:match("^26_") then
        assert(Q.pets[4].components.pal_companion:GetRecord().gear == "pc_queen_crown")
    end
    -- The clock can still report night on the first tick after ActionSleep.
    if Q.evidence.recovered ~= nil then
        Q.evidence.recovered = Q.pets[1].components.health:GetPercent() > .5
    end
    local pets={}
    for _,pet in ipairs(Q.pets) do
        if pet:IsValid() then
            local w=pet.components.pal_worker
            local cargo=w:Cargo()
            local animation, phase
            local mem = pet.sg.statemem
            local route = mem.route
            if route and route.insert then
                phase = mem.preparing and "prepare" or mem.settling and "recover" or "core"
                local clip = phase=="core" and route.name or route[phase]
                if pet.AnimState:IsCurrentAnimation(clip) then animation = clip end
            end
            for _,clip in ipairs({"work","chop","mine","pick","dig","tend","haul","fish","fish_wait","cast","guard","walk","run","attack","sleep_loop","idle"}) do
                if animation then break end
                local physical = animations.Name(pet,clip)
                if pet.AnimState:IsCurrentAnimation(physical) then animation=physical break end
            end
            local style = pet._pc_appearance
            pets[#pets+1]={guid=pet.GUID,species=pet.pal_species.id,state=pet.sg.currentstate.name,animation=animation,
                level=pet._pal_level:value(),stage=style.stage,form=style.form,shiny=style.shiny,everstone=style.everstone,
                phase=phase,logical=route and route.action,facings=animations.Facings(pet),
                render_build=pet.AnimState:GetBuild(),skin=pet._pc_native_skin,bank=pet._pc_rig_bank,
                painted=pet._pc_painted == true,ritual=pet._pc_evolution ~= nil,
                frame=pet.AnimState:GetCurrentAnimationFrame(),cargo_count=w:CargoCount(),cargo_layer=pet._pc_cargo_layer,
                job=w.job and w.job.kind,cargo=cargo and cargo.prefab,build=style.build,
                health=pet.components.health:GetPercent(),sleeping=pet._pal_sleeping==true}
        end
    end
    local logs=0
    for _,e in ipairs(TheSim:FindEntities(Q.x,0,Q.z,12)) do if e.prefab=="log" and not e:IsInLimbo() then logs=logs+1 end end
    for _,pet in ipairs(pets) do print("SHOT_SERVER_PET "..json.encode({name=name,pet=pet})) end
    print("SHOT_SERVER_AUDIT "..json.encode({name=name,evidence=Q.evidence,ground_logs=logs,
        climate=Q.climate,vein=Q.vein and Q.vein:IsValid() and Q.vein.durability}))
end
print("SHOT_SCENES_READY", Q.player.userid, Q.x, Q.z)
