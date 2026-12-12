-- Dedicated console, disposable QA world only.
local player = assert(AllPlayers[1], "connect the QA client first")
player.components.health:SetInvincible(true)
player:PushEvent("respawnfromghost")
TheWorld:PushEvent("ms_setclocksegs", {day = 16, dusk = 0, night = 0})
TheWorld:PushEvent("ms_setphase", "day")
player:DoTaskInTime(2, function()
    player:PushEvent("respawnfromghost")
    player.components.health:SetInvincible(true)
    TheWorld:PushEvent("ms_setclocksegs", {day = 16, dusk = 0, night = 0})
    TheWorld:PushEvent("ms_setphase", "day")
    local x, _, z = player.Transform:GetWorldPosition()
    for _, inst in ipairs(TheSim:FindEntities(x, 0, z, 30, {"hostile"})) do
        if not inst:HasTag("player") and not inst:HasTag("pal_companion") then inst:Remove() end
    end
    for _, inst in ipairs(TheSim:FindEntities(x, 0, z, 30)) do
        local ground_wood = require("palcraft/forestry").IsWood(inst) and inst.components.inventoryitem ~= nil
            and inst.components.inventoryitem.owner == nil
        if (inst.prefab ~= nil and inst.prefab:sub(1, 3) == "pc_") or inst:HasTag("tree")
            or inst.prefab == "pinecone_sapling" or ground_wood then inst:Remove() end
    end
    local function spawn(name, dx, dz)
        local inst = assert(SpawnPrefab(name), name)
        inst.Transform:SetPosition(x + (dx or 0), 0, z + (dz or 0))
        return inst
    end
    local function build(name, dx, dz)
        local inst = spawn(name, dx, dz)
        inst:PushEvent("onbuilt", {builder = player})
        return inst
    end
    local base = build("pc_dark_terminal", 2, 0).components.pal_base_terminal
    base.radius, base.wood_target = 32, 0
    local crate = build("pc_pal_supply_crate", 3, 4)
    local seeds = spawn("pinecone")
    seeds.components.stackable:SetStackSize(5)
    crate.components.container:GiveItem(seeds)
    local pig = spawn("pc_pal_pigman", 4, 0)
    pig.components.pal_companion:ApplyRecord({version = 3, species = "pigman", owner = player.userid,
        health = 1, hunger = 100, sanity = 100, tail = true, traits = {},
        career = require("palcraft/career_data").New("pigman", "captured")})
    pig.components.pal_career.profile.personality = "hardy"
    pig.components.pal_career.profile.shift = "day"
    pig.sg:GoToState("idle")
    local tree = spawn("evergreen", 9, 0)
    tree.components.growable:SetStage(3)
    local young = spawn("evergreen", 9, 4)
    young.components.growable:SetStage(1)
    base:Scan()
    local management = require("palcraft/management")
    local snap = management.Handle(player, base.id, "duty_only", pig.components.pal_career.profile.id, "chop")
    if pig.components.pal_career.profile.duty_role ~= "chop" or pig.components.pal_worker.job == nil
        or pig.components.pal_worker.job.kind ~= "chop" then
        print("[Pal-Craft 0.5.1 QA] FAIL assignment", snap.message, pig.components.pal_worker:CanWork(),
            pig.components.pal_sanity:CanAct(), pig.components.pal_career:DutyAvailable(), pig.components.health.currenthealth,
            pig.sg:HasStateTag("frozen"), pig.components.combat.target, pig.components.pal_worker.job and pig.components.pal_worker.job.kind)
        return
    end
    print("[Pal-Craft 0.5.1 QA] PASS native direct assignment without sign")
    local forestry = require("palcraft/forestry")
    assert(not forestry.Allowed(base, pig, young))
    local post = build("pc_pal_workpost", 9, 0).components.pal_workplace
    post.role, post.base, post.forest_mode = "chop", base.id, "protect"
    post:SetRadius(5)
    assert(not forestry.Allowed(base, pig, tree))
    print("[Pal-Craft 0.5.1 QA] PASS native sapling and no-chop protection")
    post.forest_mode = "work"
    for _ = 1, 30 do
        if tree:HasTag("stump") then break end
        pig.components.pal_worker:Assign({kind = "chop", target = tree})
        pig.components.pal_worker:Complete()
    end
    assert(tree:HasTag("stump"), "mature tree was not felled")
    print("[Pal-Craft 0.5.1 QA] PASS native mature tree felled")
    local remaining = require("palcraft/items").Count(crate.components.container, "pinecone")
    if remaining >= 5 then print("[Pal-Craft 0.5.1 QA] FAIL replant did not consume seed") return end
    print("[Pal-Craft 0.5.1 QA] native replant seed use", 5 - remaining)
    local balls = {}
    for i, name in ipairs({"pc_pal_sphere", "pc_ancient_sphere", "pc_pal_ration", "pc_pal_toolkit", "pc_pal_spiritfeed"}) do
        local inst = spawn(name, -3 + i * 2, -4)
        assert(inst.AnimState:IsCurrentAnimation("idle"), name .. " idle animation")
        balls[#balls + 1] = inst
    end
    balls[2].components.pal_capture:SetRecord(pig.components.pal_companion:GetRecord())
    assert(balls[2].AnimState:IsCurrentAnimation("filled"), "filled sphere animation")
    assert(#require("palcraft/locator").Snapshot(player) > 0)
    print("[Pal-Craft 0.5.1 QA] PASS native custom ground models and owned locator")
    rawset(_G, "PalCraftDispatchQA", {base = base, pig = pig, post = post, crate = crate, balls = balls})
    player:DoTaskInTime(1, function()
        management.Open(player, base.inst)
        print("[Pal-Craft 0.5.1 QA] READY", base.id)
    end)
end)
