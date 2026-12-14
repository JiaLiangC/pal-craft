local H, S = require("harness"), require("support")
local revival = require("palcraft/revival")
local Society = require("components/pal_society")

local function scene()
    S.reset()
    package.loaded["components/pal_career"] = nil
    STRINGS = {NAMES = {}}
    local owner, other = S.player(), S.player("KU_friend")
    AllPlayers = {owner, other}
    local inst = S.entity("pc_dark_terminal")
    local base = {inst = inst, id = "base-test", owner = owner.userid, radius = 40,
        members = {[other.userid] = true}, candidates = {}}
    inst.components.pal_base_terminal = base
    require("palcraft/registry").AddBase(inst)
    local society = Society(TheWorld)
    TheWorld.components.pal_society = society
    local pet = S.pet()
    local c = pet.components
    c.pal_companion.owner, c.pal_companion.tail = owner.userid, false
    c.pal_career = require("components/pal_career")(pet)
    local career = c.pal_career
    career.profile.xp.plant, career.profile.station, career.profile.home = 320, "work-station", "home-slot"
    career.profile.duty_role, career.profile.duty_mode = "plant", "only"
    c.pal_genetics = {traits = {"nimble"}}
    c.pal_sanity = {hunger = 3, sanity = 2, overwork = 1.4, shadow_risk = true,
        IsShadow = function() return false end}
    c.pal_bond = {DropAll = function(self) self.dropped = (self.dropped or 0) + 1 end,
        OnSave = function() return {version = 1, xp = 650, trust = 56, craft = 3,
            charge = .3, tool = "pc_work_gear", charm = "pc_copper_bell"} end}
    c.pal_upkeep = {data = {version = 2, work = 2.2, low = 1.7, kit = .25, kit_shortage = .3,
        escort = true, licensed = owner.userid}, OnSave = function(self) return self.data end}
    c.health.currenthealth = 0
    owner.components.inventory.CanAcceptCount = function(self) return self.full and 0 or 1 end
    local function pay()
        local record = society.revivals[career.profile.id].record
        local quote = require("palcraft/value").Quote(record.species, record.bond, record.traits)
        for name, number in pairs(quote.cost) do
            for _ = 1, number do
                local item = S.entity(name)
                item.components.inventoryitem = { RemoveFromOwner = function(self)
                    return self.owner.components.inventory:RemoveItem(item)
                end }
                owner.components.inventory:GiveItem(item)
            end
        end
        return quote
    end
    return base, owner, other, pet, society, career.profile.id, pay
end

H.test("revival reuses the matching bound ball even with a full inventory", function()
    local base, owner, _, pet, society, id = scene()
    local _, capture = S.sphere(owner)
    pet.components.pal_career.profile.shell_id = "key-1"
    capture:SetRecord(nil, { id = id, shell_id = "key-1", nickname = "test", owner = owner.userid, species = "grassgekko" })
    pet.components.pal_career:RecordLoss()
    society.revivals[id].deadline = GetTime()
    owner.components.inventory.full = true
    H.equal(revival.Snapshot(base, owner)[1].can_claim, true)
    revival.Handle(base, owner, "revive_claim", id)
    H.equal(society.revivals[id], nil)
    H.equal(capture.record.career.id, id)
    H.equal(capture.binding, nil)
end)

H.test("death recovery preserves earned progress, not gear, home assignment or free supplies", function()
    local base, owner, _, pet, society, id = scene()
    pet.components.pal_career:RecordLoss()
    pet.components.pal_career:RecordLoss()
    local row = revival.Snapshot(base, owner)[1]
    H.equal(row.id, id)
    H.equal(row.state, "lost")
    H.equal(row.level, 7)
    H.equal(row.can_pay, false)
    H.equal(row.missing ~= "", true)
    H.equal(pet.components.pal_bond.dropped, 1)
    local record = society.revivals[id].record
    H.equal(record.health, .5)
    H.equal(record.hunger, 20)
    H.equal(record.sanity, 15)
    H.equal(record.tail, false)
    H.equal(record.bond.tool, nil)
    H.equal(record.bond.charm, nil)
    H.equal(record.bond.craft, 3)
    H.near(record.bond.charge, .3)
    H.equal(record.career.xp.plant, 320)
    H.equal(record.career.station, nil)
    H.equal(record.career.home, nil)
    H.equal(record.career.duty_role, nil)
    H.equal(record.traits[1], "nimble")
    H.near(record.upkeep.kit, .25)
    H.near(record.upkeep.low, 1.7)
    H.near(record.upkeep.work, 2.2)
    H.near(record.overwork, 1.4)
    H.equal(record.upkeep.licensed, owner.userid)
    H.equal(record.upkeep.escort, false)
end)

H.test("only ordinary owned deaths create recovery records; archive text never resurrects a pet", function()
    for _, reason in ipairs({"shadow", "deserted", "unowned", "alive"}) do
        local base, owner, _, pet, society = scene()
        if reason == "unowned" then pet.components.pal_companion.owner = nil end
        if reason == "alive" then pet.components.health.currenthealth = 1 end
        pet.components.pal_career:RecordLoss((reason == "shadow" or reason == "deserted") and reason or "death")
        H.equal(next(society.revivals), nil)
        local old = society:OnSave()
        old.revivals = nil
        local loaded = Society(TheWorld)
        loaded:OnLoad(old)
        TheWorld.components.pal_society = loaded
        H.equal(#revival.Snapshot(base, owner), 0)
    end
end)

H.test("only a nearby owner can pay once and resume healing on a reset game clock", function()
    local base, owner, other, pet, society, id, pay = scene()
    pet.components.pal_career:RecordLoss("death")
    revival.Handle(base, owner, "revive_start", id)
    H.equal(society.revivals[id].deadline, nil)
    local offer = pay()
    H.equal(revival.Snapshot(base, owner)[1].can_pay, true)
    H.equal(#revival.Snapshot(base, other), 0)
    revival.Handle(base, other, "revive_start", id)
    owner.x = 13
    revival.Handle(base, owner, "revive_start", id)
    H.equal(society.revivals[id].deadline, nil)
    owner.x = 0
    revival.Handle(base, owner, "revive_start", id)
    revival.Handle(base, owner, "revive_start", id)
    H.equal(base.ledger[1].used.log, offer.cost.log)
    GetTime = function() return 17 end
    local saved = society:OnSave()
    H.near(saved.revivals[id].remaining, offer.seconds - 17)
    GetTime = function() return 2000 end
    local restored = Society(TheWorld)
    restored:OnLoad(saved)
    TheWorld.components.pal_society = restored
    local row = revival.Snapshot(base, owner)[1]
    H.equal(row.state, "healing")
    H.equal(row.remaining, math.ceil(offer.seconds - 17))
    revival.Handle(base, owner, "revive_claim", id)
    H.equal(restored.revivals[id] ~= nil, true)
end)

H.test("claim keeps a paid record on failed delivery, rejects reentry and commits once after receipt", function()
    local base, owner, other, pet, society, id, pay = scene()
    pet.components.pal_career:RecordLoss()
    local offer = pay()
    revival.Handle(base, owner, "revive_start", id)
    GetTime = function() return offer.seconds + 1 end
    local spawned, ball = 0, nil
    SpawnPrefab = function(name)
        spawned = spawned + 1
        ball = S.sphere()
        ball.prefab = name
        return ball
    end
    revival.Handle(base, other, "revive_claim", id)
    H.equal(spawned, 0)
    owner.components.inventory.full = true
    revival.Handle(base, owner, "revive_claim", id)
    H.equal(ball:IsValid(), false)
    H.equal(revival.Snapshot(base, owner)[1].state, "ready")
    owner.components.inventory.full = false
    local give = owner.components.inventory.GiveItem
    owner.components.inventory.GiveItem = function() return false end
    revival.Handle(base, owner, "revive_claim", id)
    H.equal(ball:IsValid(), false)
    H.equal(society.revivals[id] ~= nil, true)
    owner.components.inventory.GiveItem = function(inv, item)
        revival.Handle(base, owner, "revive_claim", id)
        give(inv, item)
        error("native callback failed after delivery")
    end
    revival.Handle(base, owner, "revive_claim", id)
    revival.Handle(base, owner, "revive_claim", id)
    H.equal(spawned, 3)
    H.equal(ball.components.inventoryitem.owner, owner)
    H.equal(ball.components.pal_capture.record.career.id, id)
    H.equal(society.revivals[id], nil)
    H.equal(society:OnSave().revivals[id], nil)
    H.equal(society.losses[id], nil)
end)
