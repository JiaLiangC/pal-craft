-- Load after game_review_scenes.lua only in the disposable offline QA world.
-- PCShots.DefenseTest() runs all assertions. For an active-alarm screenshot:
-- PCShots.DefenseTest(true), photograph, then PCShots.DefenseFinish().
local Q = assert(rawget(_G, "PCShots"), "load the disposable PCShots scene first")
local function checkWorld()
    assert(TheWorld and TheWorld.ismastersim and TheNet:IsDedicated() and TheNet:IsDedicatedOfflineCluster()
        and TheNet:GetServerName() == "PalCraftScreenshotQA", "offline screenshot QA cluster required")
    assert(#AllPlayers == 1 and AllPlayers[1] == Q.player and Q.player:IsValid(), "one joined QA player required")
end
checkWorld()

local defense = require("palcraft/defense")
local supplies = require("palcraft/battle_supply")
local skills = require("palcraft/pal_skills")
local items = require("palcraft/items")

local function threat(spider, x, z)
    local hound = Q.Spawn("hound", x, z)
    hound:StopBrain()
    hound.components.health:SetMaxHealth(100000)
    hound.components.combat:SetTarget(spider)
    assert(hound.components.combat.target == spider, "hound did not acquire the guard")
    hound:FacePoint(spider.Transform:GetWorldPosition())
    return hound
end

function Q.DefenseFinish()
    checkWorld()
    local scene = assert(Q.defense, "run PCShots.DefenseTest(true) first")
    assert(Q.evidence.defense_silk == 1, "no successful web contact")
    local base, worker = Q.base.components.pal_base_terminal, scene.woodcutter.components.pal_worker
    for _, enemy in ipairs(scene.enemies) do if enemy:IsValid() then enemy:Remove() end end
    base:Dispatch()
    local state = defense.Snapshot(base)
    assert(not state.active and state.engaged == 0, "unexpected remaining alarm")
    assert(not scene.spider.components.combat.target and not scene.spider._pal_defense, "guard did not return")
    assert(not scene.woodcutter._pal_defense and skills.ActivePreset(scene.woodcutter) == "camp"
        and worker.plan.role == "chop" and worker:CanWork(), "original production duty was not restored")
    assert(items.Count(scene.box.components.container, "silk") == 3, "settled more than once")
    Q.evidence.defense_restored = true
    Q.defense = nil
    print("SHOT_DEFENSE_DONE", state.summary, "silk", 3, "duty", worker.plan.role)
end

function Q.DefenseTest(hold)
    checkWorld()
    Q.Clear()
    Q.base = Q.Spawn("pc_dark_terminal", 0, -4, true)
    local base = Q.base.components.pal_base_terminal
    base.replant = false
    local box = Q.Box(-3, -2, "all", "守营补给")
    Q.Fill(box, "silk", 4)
    local spider = Q.Pet("spider_warrior", 1, false, -1, 0, nil, true)
    local woodcutter = Q.Pet("pigman", 1, false, -4, 1, nil, true)
    local butterfly = Q.Pet("butterfly", 1, false, 4, -2, nil, true)
    local w = woodcutter.components.pal_worker
    w.plan = { role = "chop" }
    local tree = Q.Spawn("evergreen", -6, 0)
    tree.components.growable:SetStage(3)
    assert(base:Reserve(tree, woodcutter))
    assert(w:Assign({ kind = "chop", target = tree }))
    assert(defense.Assign(base, Q.player, spider, true))
    assert(defense.Assign(base, Q.player, woodcutter, true))
    assert(not defense.Assign(base, Q.player, butterfly, true))
    assert(supplies.Snapshot(base, box).guard.mode == "off")
    assert(supplies.Configure(base, Q.player, box, "guard", "auto", 1))
    assert(not defense.Snapshot(base).active)
    spider.components.health:SetInvincible(false)
    local first = threat(spider, 1, 0)
    base:Dispatch()
    local state = defense.Snapshot(base)
    assert(state.active and state.engaged == 2 and not w.job, "real aggro did not interrupt duty")
    assert(butterfly._pal_defense and butterfly._pal_defense.kind == "evacuate")
    assert(items.Count(box.components.container, "silk") == 4, "alarm spent silk")
    local other = threat(spider, 2, 1)
    base:Dispatch()
    local hp = first.components.health.currenthealth
    Q.Track(spider)
    Q.evidence.defense_engaged = state.engaged
    Q.defense = { spider = spider, woodcutter = woodcutter, box = box, enemies = { first, other } }
    local function settled()
        if not Q.defense or Q.defense.spider ~= spider then return end
        assert(first:IsValid() and other:IsValid() and first.components.health.currenthealth < hp
            and (other._pal_slow_until or 0) > GetTime(), "no valid web effect")
        assert(not skills.CanUseSkill(spider,"web_ambush"), "cooldown replay")
        assert(items.Count(box.components.container, "silk") == 3 and supplies.Snapshot(base, box).guard.left == 0)
        Q.evidence.defense_silk = 1
        print("SHOT_DEFENSE_ACTIVE", state.alert, "engaged", state.engaged, "silk", 3)
        if not hold then Q.DefenseFinish() end
    end
    local function check(_, hit)
        if hit.skill ~= "web_ambush" or hit.target ~= first or hit.hit ~= 1
            or not hit.projectile or (hit.actual or 0) <= 0 then return end
        spider:RemoveEventCallback("pal_skill_hit", check)
        -- The hit is emitted before battle_supply.Enhance finishes. Capture
        -- both damage and the resulting secondary slow on the next tick.
        Q.tasks[#Q.tasks+1] = spider:DoTaskInTime(FRAMES, settled)
    end
    spider:ListenForEvent("pal_skill_hit",check)
    assert(skills.RequestSkill(spider,"web_ambush",first))
end

print("SHOT_DEFENSE_READY")
