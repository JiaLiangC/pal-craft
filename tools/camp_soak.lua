-- Invoked only by camp_soak.py in a new offline Master. No Steam users are involved.
assert(TheWorld and TheWorld.ismastersim and TheNet:IsDedicated() and TheNet:IsDedicatedOfflineCluster()
    and TheNet:GetServerName() == "PalCraftSoakQA",
    "Refusing to run outside the disposable soak cluster")
local items = require("palcraft/items")
local logistics = require("palcraft/logistics")
local loop = require("palcraft/pal_world_loop")
local json = require("json")

local checks, x0, z0 = 0, 0, 0
local function check(value, msg)
    checks = checks + 1
    assert(value, msg)
    return value
end
local function eq(actual, expected, msg)
    check(actual == expected, msg .. ": expected=" .. tostring(expected) .. " actual=" .. tostring(actual))
end
local function wait(seconds) coroutine.yield(seconds) end
local function spawn(name, x, z, owner)
    local e = check(SpawnPrefab(name), "spawn " .. name)
    e.Transform:SetPosition(x0 + x, 0, z0 + z)
    -- No client visibility bubble: keep only the test farm awake.
    e.entity:SetCanSleep(false)
    if owner then e:PushEvent("onbuilt", {builder = owner}) end
    return e
end
local function player(label, x)
    local p = spawn("wilson", x, -2)
    p.userid = "local_soak_" .. label
    p.components.health:SetInvincible(true)
    p.components.hunger:Pause()
    return p
end
local function give(box, name, n, slot)
    local e = spawn(name, 0, 0)
    if n > 1 then
        check(n <= e.components.stackable.maxsize, "oversized " .. name)
        e.components.stackable:SetStackSize(n)
    end
    check(box.components.container:GiveItem(e, slot), "give " .. name)
end
local function count(box, name) return items.Count(box.components.container, name) end

-- Capture only traffic addressed to the two local fixtures, after normal
-- production serialization and chunking. No synthetic ID reaches the network.
local pending, packets, notices, xp = nil, 0, 0, 0
local function capture(a, b)
    local original, vanilla = SendModRPCToClient, SendRPCToClient
    SendRPCToClient = function(code, target, ...)
        if code == CLIENT_RPC.AddSkillXP and (target == a.userid or target == b.userid) then
            xp = xp + 1
            return
        end
        return vanilla(code, target, ...)
    end
    SendModRPCToClient = function(code, target, ...)
        if target ~= a.userid and target ~= b.userid then return original(code, target, ...) end
        if code ~= CLIENT_MOD_RPC["pal-craft"].PC_UI_RESULT then
            notices = notices + 1
            return
        end
        local chunk, seq, i, total = ...
        local r = check(pending, "unexpected UI response")
        eq(target, r.target, "reply recipient")
        eq(i, #r + 1, "chunk order")
        if i == 1 then r.seq, r.total = seq, total end
        eq(seq, r.seq, "chunk sequence")
        eq(total, r.total, "chunk count")
        r[i] = chunk
        packets = packets + 1
    end
    return function() SendModRPCToClient, SendRPCToClient = original, vanilla end
end

local function rpc(p, base, action, serial, args, expected, pet)
    local fn = GetModRPCHandler("pal-craft", "PC_UI_" .. string.upper(action))
    local payload = json.encode({version=4, request_id=serial, base_id=base.id, args=args,
        pal_id=pet and pet.components.pal_genetics.id})
    local r = {target=p.userid}
    pending = r
    fn(p, payload)
    pending = nil
    local reply
    if #r > 0 then
        eq(#r, r.total, "all chunks present")
        reply = json.decode(table.concat(r))
        eq(reply.request_id, serial, "request id")
        eq(reply.action, action, "action")
    end
    eq(reply and reply.ok, expected, action .. " #" .. serial .. ": " .. tostring(reply and reply.message))
    return reply
end

local function shared(a, b)
    local base = spawn("pc_dark_terminal", 0, 0, a).components.pal_base_terminal
    local box = spawn("treasurechest", -3, 0, a)
    box.components.pal_storage_owner.auto = true
    local first = {route="boss", level=2}
    local costs = base:UpgradeQuote(a.userid, first.route).materials
    for name, n in pairs(costs) do give(box, name, n + 1) end
    base:Scan()
    rpc(b, base, "terminal_upgrade", 1, first, false)
    check(base:SetMember(b.userid, true), "grant membership")
    local limits = {box_id=logistics.ID(box), item="boards", minimum=2, maximum=40}
    rpc(b, base, "warehouse_limits", 2, limits, false)
    rpc(a, base, "warehouse_limits", 2, limits, true)
    wait(.3)
    a.components.builder.accessible_tech_trees.SCIENCE = 2
    b.components.builder.accessible_tech_trees.SCIENCE = 2
    rpc(b, base, "terminal_upgrade", 3, first, false)
    eq(base.level, 1, "reserve floor")
    for name, n in pairs(costs) do eq(count(box, name), n + 1, "failed debit " .. name) end
    limits.minimum = 1
    rpc(a, base, "warehouse_limits", 4, limits, true)
    wait(.3)
    a.components.builder.accessible_tech_trees.SCIENCE = 2
    b.components.builder.accessible_tech_trees.SCIENCE = 2
    -- Same game tick and sequence number, member wins and owner loses.
    rpc(b, base, "terminal_upgrade", 5, first, true)
    rpc(a, base, "terminal_upgrade", 5, first, false)
    rpc(b, base, "terminal_upgrade", 5, first, nil)
    eq(base.level, 2, "one upgrade")
    for name in pairs(costs) do eq(count(box, name), 1, "only one payment " .. name) end
    print("SOAK_CASE: member upgrade, reserve floor, stale owner, duplicate request")

    local args = {category="timber"}
    give(box, "log", 20)
    give(box, "log", 20)
    rpc(b, base, "tribute_pack", 6, args, false)
    eq(count(box, "log"), 40, "protected logs")
    give(box, "log", 1)
    wait(.3)
    rpc(a, base, "tribute_pack", 7, args, true)
    rpc(b, base, "tribute_pack", 7, args, false)
    rpc(a, base, "tribute_pack", 7, args, nil)
    eq(count(box, "log"), 1, "shared logs after race")
    eq(items.Count(a.components.inventory, "pc_tribute_crate"), 1, "owner gets one crate")
    eq(items.Count(b.components.inventory, "pc_tribute_crate"), 0, "member gets no crate")
    check(base:SetMember(b.userid, false), "revoke membership")
    rpc(b, base, "stock_preset", 8, {preset="winter", days=15}, false)
    check(base:SetMember(b.userid, true), "grant membership again")
    rpc(a, base, "stock_preset", 8, {preset="winter", days=15}, true)
    eq(base.supply_days, 15, "authorized supply change")
    print("SOAK_CASE: shared tribute, stock conservation, revocation")

    local transient = spawn("treasurechest", -3, -3, b)
    transient.components.pal_storage_owner.auto = true
    give(transient, "charcoal", 3)
    base:Scan()
    local escrow = check(logistics.Extract(logistics.Sources(base, a), {charcoal=3}), "reserve shared charcoal")
    eq(count(transient, "charcoal"), 0, "in transit not in storage")
    eq(logistics.Extract(logistics.Sources(base, b), {charcoal=1}), nil, "cannot spend in transit")
    local cargo = escrow[1].item
    transient:Remove()
    logistics.Rollback(escrow)
    check(cargo:IsValid() and not cargo:IsInLimbo(), "missing source must drop rollback")
    eq(logistics.Quantity(cargo), 3, "rollback amount")
    eq(cargo.components.inventoryitem.owner, nil, "no orphaned owner")
    eq(logistics.Stock(base, "charcoal"), 0, "no phantom stock")
    print("SOAK_CASE: withdrawal, concurrent shortage, destroyed source and rollback")

    local id = base.id
    local saved = base.inst:GetSaveRecord()
    local old = check(saved.data.pal_base_terminal, "native component save")
    eq(old.version, 4, "v4 terminal")
    old.industry, old.supply_days = nil, nil
    old.alife_graph, old.alife_agents, old.alife_state = nil, nil, nil
    base.inst:Remove()
    base = check(SpawnSaveRecord(saved), "native load").components.pal_base_terminal
    base.inst.entity:SetCanSleep(false)
    eq(base.id, id, "old v4 id")
    eq(base.level, 2, "old v4 level")
    eq(base.owner, a.userid, "old v4 owner")
    check(base:IsMember(b.userid), "old v4 members")
    eq(base:UpgradeQuote(a.userid, "industry").boss_ready, false, "no invented milestones")
    eq(base:UpgradeQuote(b.userid, "boss").boss_ready, false, "no invented kills")
    eq(count(box, "log"), 1, "load did not duplicate logs")
    print("SOAK_CASE: native v4 optional-field round trip")
    return base
end

local function worker(owner, id, role, base, box, x)
    local pet = spawn(require("palcraft/species").Get(id).prefab, x, 1)
    local c = pet.components.pal_companion
    check(c:ApplyRecord(require("palcraft/record").New(id, owner.userid)), "new " .. id)
    c:RefreshOwner()
    rpc(owner, base, "work_plan", 10,
        {role=role, area_id=base.id, box_id=logistics.ID(box), transport="self"}, true, pet)
    eq(pet.components.pal_worker.plan.role, role, id .. " job")
    return pet
end

local function farm(a, b, base, days, retill, beds)
    local feeder = spawn("pc_pal_feeder", 0, -1, a)
    for i = 1, 6 do give(feeder, "cutgrass", 40, i) end
    local box = spawn("treasurechest", 3, 0, b)
    box.components.pal_storage_owner.auto = true
    local map = TheWorld.Map
    local tx, tz = map:GetTileCoordsAtPoint(x0, 0, z0 + 4)
    local cx, _, cz = map:GetTileCenterPoint(tx, tz)
    map:SetTile(tx, tz, WORLD_TILES.FARMING_SOIL)
    local seeds = 8
    give(box, "carrot_seeds", seeds)
    local hoe = retill and spawn("farm_hoe", 0, -2)
    local plots = {}
    for _, dx in ipairs({-1, 1}) do
        for _, dz in ipairs({-1, 1}) do
            plots[#plots+1] = spawn("farm_soil", cx-x0+dx, cz-z0+dz):GetPosition()
        end
    end
    base:Scan()
    wait(.3)
    local planter = worker(a, "grassgekko", "plant", base, box, -1)
    local picker = worker(b, "bunnyman", "harvest", base, box, 1)
    if beds then
        check(spawn("pc_pal_bed", -4, -2, a).components.pal_workplace:Assign(planter, false), "planter bed")
        check(spawn("pc_pal_bed", 4, -2, b).components.pal_workplace:Assign(picker, false), "picker bed")
    end
    local meals = 0
    local harvests, dormant = 0, 0
    picker:ListenForEvent("pal_work_completed", function(_, event)
        if event.kind == "harvest" then harvests = harvests + 1 end
    end)
    picker:ListenForEvent("newstate", function(inst)
        local job = inst.components.pal_worker.job
        if inst.sg.currentstate.name == "work" and job and job.kind == "harvest"
            and job.target:IsValid() and job.target:IsAsleep() then dormant = dormant + 1 end
    end)
    for _, pal in ipairs({planter, picker}) do
        pal:ListenForEvent("pal_fed", function(_, event)
            if event.food == "cutgrass" then meals = meals + 1 end
        end)
    end
    local initial = count(feeder, "cutgrass")
    local day = TheWorld.state.cycles
    local crop_day, planted
    local tilled, previous, delivered = 0, 0, 0
    for i = 1, days do
        local checked_day
        repeat
            wait(5)
            if not checked_day and TheWorld.state.isday and TheWorld.state.timeinphase > .3 then
                checked_day = true
                local w = planter.components.pal_worker
                print("SOAK_WORK: day=" .. i .. " can_work=" .. tostring(w:CanWork())
                    .. " routine=" .. tostring(w.in_routine) .. " recovery=" .. tostring(w:NeedsRecovery())
                    .. " status=" .. tostring(w.status_text))
                check(not w.in_routine or w:NeedsRecovery(), "stale night routine on day " .. i)
            end
            if not planted and count(box, "carrot_seeds") < seeds then planted = true end
            local carrots = count(box, "carrot")
            delivered = delivered + math.max(0, carrots - previous)
            previous = carrots
            if not crop_day and carrots > 0 then crop_day = i end
        until TheWorld.state.cycles >= day + i
        if retill and planted and crop_day and count(box, "carrot_seeds") > 0 then
            for _, point in ipairs(plots) do
                -- Picked crops leave collapsed, non-blocking soil at this position.
                if #TheSim:FindEntities(point.x, 0, point.z, .8, nil, {"INLIMBO","NOBLOCK"}, {"farm_plant","soil"}) == 0
                    and hoe.components.farmtiller:Till(point, a) then tilled = tilled + 1 end
            end
        end
        local left = count(feeder, "cutgrass")
        local open = TheSim:FindEntities(cx, 0, cz, 2, {"soil"}, {"INLIMBO","NOBLOCK","NOCLICK"})
        for _, hole in ipairs(open) do hole.entity:SetCanSleep(false) end
        local function metrics(pal)
            local c = pal.components
            check(not c.health:IsDead() and c.pal_sanity:CanAct(), "inactive " .. pal.prefab)
            check(c.pal_worker.base == base.inst, "lost job " .. pal.prefab)
            return string.format("%s:%s:%.1f:%.1f", pal.pal_species.id,
                c.pal_worker.status or "none", c.pal_sanity.hunger, c.pal_sanity.mood)
        end
        local w = planter.components.pal_worker
        print(string.format("SOAK_DAY: %d seeds=%d carrots=%d meals=%d grass=%d hoe=%d plots=%d %s %s %s",
            i, count(box, "carrot_seeds"), count(box, "carrot"), meals, left, tilled, #open,
            metrics(planter), metrics(picker), w.status_text or ""))
        eq(initial - left, meals, "food stock vs consumption day " .. i)
        eq(TheWorld.state.cycles, day + i, "natural cycle")
    end
    print("SOAK_HARVEST: starts_at_dormant_crop=" .. dormant .. " harvests=" .. harvests)
    check(planted and crop_day, "no natural planting and harvest")
    print("SOAK_YIELD: carrots_received=" .. delivered .. " manual_hoe_actions=" .. tilled)
    if retill and days >= 10 then check(tilled > 0 and delivered > 4, "no second harvest") end
    check(meals > 0, "no physical feeding")
    local quote = base:UpgradeQuote(a.userid, "industry")
    check(quote.boss_ready, quote.boss_hint or "missing natural milestone")
    local costbox = spawn("treasurechest", 0, -4, a)
    costbox.components.pal_storage_owner.auto = true
    for name, n in pairs(quote.materials) do give(costbox, name, n) end
    base:Scan()
    local upgrade = {route="industry", level=3}
    rpc(a, base, "terminal_upgrade", 11, upgrade, true)
    rpc(b, base, "terminal_upgrade", 11, upgrade, false)
    eq(base.level, 3, "one industry upgrade")
    for name in pairs(quote.materials) do eq(count(costbox, name), 0, "industry paid " .. name) end
    for _, boss in ipairs(loop.Bosses) do
        check(not loop.HasDefeated(a.userid, boss.id) and not loop.HasDefeated(b.userid, boss.id),
            "spurious boss credit " .. boss.id)
    end
    rpc(a, base, "stock_preset", 12, {preset="winter", days=15}, true)
    print("SOAK_CASE: natural crop delivered day=" .. crop_day .. " zero-kill industry upgrade")
end

-- Compare stable gameplay values across real shutdown and process restart.
-- GUIDs are deliberately absent: they change when DST loads the disk save.
local function snapshot(short)
    local found, feeder
    for inst in require("palcraft/registry").Bases() do
        check(not found, "duplicate terminal")
        found = inst.components.pal_base_terminal
    end
    for _, e in pairs(Ents) do
        if e.prefab == "pc_pal_feeder" then
            check(not feeder, "duplicate feeder")
            feeder = e
        end
    end
    local base = check(found, "missing terminal")
    if short then
        print("SOAK_STATE: " .. json.encode({id=base.id,level=base.level}))
        return
    end
    for _, e in pairs(Ents) do
        local w = e.components.pal_worker
        if w then
            print("SOAK_PET: " .. json.encode({prefab=e.prefab, owner=e.components.pal_companion.owner,
                id=e.components.pal_genetics.id, assigned=w.base == base.inst, listed=base.workers[e] == true,
                role=w.plan and w.plan.role, pending=w.pending_base_id, following=w.followonly}))
        end
    end
    eq(base.level, 3, "persist industry upgrade")
    eq(base.supply_days, 15, "persist supply horizon")
    eq(base.owner, "local_soak_owner", "persist ownership")
    check(base:IsMember("local_soak_member"), "persist membership")
    local workers, n = {}, 0
    for pet in pairs(base.workers) do
        local c = pet.components
        local plan = check(c.pal_worker.plan, "missing work plan")
        workers[c.pal_genetics.id] = {role=plan.role, destination=plan.destination,
            owner=c.pal_companion.owner, species=pet.pal_species.id}
        n = n + 1
    end
    eq(n, 2, "persist both workers")
    base:Scan()
    print("SOAK_STATE: " .. json.encode({id=base.id, workers=workers,
        logs=logistics.Stock(base,"log"), boards=logistics.Stock(base,"boards"),
        grass=count(check(feeder, "missing feeder"), "cutgrass")}))
end

return function(days, speed, retill, beds, short)
    local restore
    local co = coroutine.create(function()
        local garden = dofile("../mods/pal-craft/tools/camp_soak_garden.lua")(check, eq, wait)
        if days == 0 then
            restore = capture({userid="local_soak_owner"}, {userid="local_soak_member"})
            garden.resume()
            snapshot(short)
            return
        end
        TheSim:SetTimeScale(speed)
        local map = TheWorld.Map
        local tx, tz = map:GetTileCoordsAtPoint(0, 0, 0)
        for x = tx-4, tx+4 do
            for z = tz-4, tz+4 do map:SetTile(x, z, WORLD_TILES.GRASS) end
        end
        local cx, _, cz = map:GetTileCenterPoint(tx, tz)
        x0, z0 = cx, cz
        local a, b = player("owner", -1), player("member", 1)
        restore = capture(a, b)
        local base = shared(a, b)
        if not short then farm(a, b, base, days, retill, beds) end
        TheSim:SetTimeScale(1)
        snapshot(short)
        garden.prepare(a, b, base, spawn)
    end)
    local function step()
        local ok, delay = coroutine.resume(co)
        if ok and coroutine.status(co) ~= "dead" then
            TheWorld:DoTaskInTime(delay, step)
            return
        end
        if restore then restore() end
        if not ok then
            print("SOAK_FAIL: " .. tostring(delay))
        else
            print("SOAK_PASS: checks=" .. checks .. " cycles=" .. (short and 0 or days) .. " controlled_players=2 clients=0"
                .. " response_chunks=" .. packets .. " notices=" .. notices .. " vanilla_xp=" .. xp)
        end
    end
    TheWorld:DoTaskInTime(1, step)
end
