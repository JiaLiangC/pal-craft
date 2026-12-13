local H, S = require("harness"), require("support")
local cooldown = require("palcraft/cooldown")

local function scene()
    S.reset()
    -- This world has no client RPC transport from the mod entry point.
    package.loaded["palcraft/network"] = nil
    local now, player = 100, S.player()
    GetTime = function() return now end
    AllPlayers = { player }
    return player, function(t) now = t end
end

H.test("wild capture releases immediately; eight and five second locks follow the individual across spheres", function()
    local player, clock = scene()
    local ball, capture = S.sphere(player)
    local other, spare = S.sphere(player)
    local wild = S.entity("grassgekko", 2)
    wild.hasTail = false
    H.equal(capture:Throw(player, wild), true)
    ball.Transform:SetPosition(2, 0, 0)
    S.roll(0, function() capture:Land(false) end)
    local pet
    SpawnPrefab = function() pet = S.pet() return pet end
    H.equal(capture:Release(player), true)
    H.equal(capture:Throw(player, pet), false)
    H.equal(player.message:find("8", 1, true) ~= nil, true)
    clock(107.8)
    H.equal(spare:Throw(player, pet), false)
    H.equal(player.message:find("1", 1, true) ~= nil, true)
    H.equal(other.components.inventoryitem.owner, player)
    clock(108)
    H.equal(spare:Throw(player, pet), true)
    other.Transform:SetPosition(pet.Transform:GetWorldPosition())
    spare:Land(false)
    H.equal(spare.record.tail, false)
    H.equal(spare:Release(player), false)
    H.equal(player.message:find("5", 1, true) ~= nil, true)
    clock(112.9)
    H.equal(spare:Release(player), false)
    clock(113)
    H.equal(spare:Release(player), true)
    H.near(player.components.sanity.current, 95)
end)

H.test("an attack in flight returns the empty sphere and combat cooldown restarts at disengagement", function()
    local player, clock = scene()
    local pet, enemy = S.pet(), S.entity("hound")
    pet.components.pal_companion:ApplyRecord(S.data())
    local ball, capture = S.sphere(player)
    H.equal(capture:Throw(player, pet), true)
    pet:PushEvent("attacked", {})
    capture:Land(false)
    H.equal(pet:IsValid(), true)
    H.equal(capture.record, nil)
    H.equal(ball.components.inventoryitem.owner, player)
    H.near(player.components.sanity.current, 100)
    clock(109)
    H.equal(capture:Throw(player, pet), false)
    pet.components.combat.target = enemy
    clock(120)
    H.equal(capture:Throw(player, pet), false)
    pet.components.combat.target = nil
    clock(141)
    pet:PushEvent("droppedtarget", {target = enemy})
    clock(150)
    H.equal(capture:Throw(player, pet), false)
    clock(151)
    pet:PushEvent("doattack", {target = enemy})
    H.equal(capture:Throw(player, pet), false)
    clock(161)
    H.equal(capture:Throw(player, pet), true)
end)

H.test("a passive target must wait ten seconds after pursuit ends", function()
    local player, clock = scene()
    local pet, enemy = S.pet(), S.entity("hound")
    pet.components.pal_companion:ApplyRecord(S.data())
    enemy.components.combat = { target = pet }
    local sim = TheSim
    TheSim = { FindEntities = function() return {enemy} end }
    local tracked = cooldown.Track(pet.components.pal_companion)
    TheSim = sim
    H.equal(tracked, true)
    clock(125)
    enemy.components.combat.target = nil
    enemy:PushEvent("droppedtarget", {target = pet})
    local _, capture = S.sphere(player)
    clock(134)
    H.equal(capture:Throw(player, pet), false)
    clock(135)
    H.equal(capture:Throw(player, pet), true)
end)

H.test("world, ball and archive saves restore remaining durations on a different world clock", function()
    local owner, clock = scene()
    local pet = S.pet()
    local companion = pet.components.pal_companion
    companion:ApplyRecord(S.data())
    companion.recall_after = 108
    pet:PushEvent("onattackother")
    clock(103)
    local state = companion:OnSave()
    H.near(state.recall_left, 5)
    H.near(state.combat_left, 7)
    clock(3)
    local restored = S.pet().components.pal_companion
    restored:OnLoad(state)
    clock(9.5)
    H.equal(cooldown.RecallReason(restored) ~= nil, true)
    clock(10)
    H.equal(cooldown.RecallReason(restored), nil)
    local ball, capture = S.sphere(owner)
    local stored = S.data()
    stored.release_at = 15
    capture:SetRecord(stored)
    clock(11)
    local snapshot = capture:OnSave()
    H.near(snapshot.record.release_left, 4)
    H.equal(snapshot.record.release_at, nil)
    H.near(capture.record.release_at, 15)
    clock(500)
    capture:OnLoad(snapshot)
    H.near(capture.record.release_at, 504)
    local Archive = require("components/pal_archive")
    local box = Archive(S.entity("pc_pal_archive"))
    box.owner = owner.userid
    H.equal(box:Act(owner, "deposit", "bag-" .. ball.GUID), true)
    clock(501)
    local boxSave = box:OnSave()
    H.near(boxSave.entries[1].record.release_left, 3)
    clock(1000)
    box:OnLoad(boxSave)
    owner.components.inventory.CanAcceptCount = function() return 1 end
    local loaded
    SpawnPrefab = function() local sphere, item = S.sphere() loaded = item return sphere end
    H.equal(box:Act(owner, "withdraw", box.entries[1].id), true)
    H.near(loaded.record.release_at, 1003)
    H.equal(cooldown.ReleaseReason(loaded.record) ~= nil, true)
    clock(1003)
    H.equal(cooldown.ReleaseReason(loaded.record), nil)
end)
