local H, S = require("harness"), require("support")
H.test("follower slots use the highest owned base in this shard, not allied bases", function()
    S.reset()
    local r, tuning = require("palcraft/registry"), require("palcraft/tuning")
    local old = tuning.COMPANION_LIMIT
    tuning.COMPANION_LIMIT = 25
    local base = S.entity("pc_dark_terminal")
    base.components.pal_base_terminal = { level = 5, owner = "KU_test" }
    r.AddBase(base)
    H.equal(r.FollowerLimit("KU_other"), 1)
    H.equal(r.FollowerLimit("KU_test"), 5)
    base.components.pal_base_terminal.level = 2
    H.equal(r.FollowerLimit("KU_test"), 2)
    tuning.COMPANION_LIMIT = old
    H.equal(r.FollowerLimit("KU_test"), 1)
end)

H.test("cargo recall needs a second deliberate throw and a late pickup cancels it", function()
    S.reset()
    local player, pet = S.player(), S.pet()
    pet.components.pal_companion:ApplyRecord(S.data())
    local _, capture = S.sphere(player)
    local bag = { slots = { S.entity("log") }, DropEverything = function(self) self.slots = {} end }
    pet.components.container = bag
    H.equal(capture:Throw(player, pet), false)
    H.equal(pet:IsValid(), true)
    H.equal(capture:Throw(player, pet), true)
    bag.slots[2] = S.entity("twigs")
    capture:Land(false)
    H.equal(capture.record, nil)
    H.equal(#bag.slots, 2)
    H.equal(capture:Throw(player, pet), false)
    H.equal(capture:Throw(player, pet), true)
    capture:Land(false)
    H.equal(pet:IsValid(), false)
    H.equal(#bag.slots, 0)
end)

H.test("quick commands reject strangers and distant owners before changing state", function()
    S.reset()
    local p, pet = S.player(), S.pet()
    pet.components.pal_companion:ApplyRecord(S.data())
    pet.components.pal_sanity = { IsShadow = function() return false end }
    local w = pet.components.pal_worker
    function w:SetStandby(value) self.standby = value end
    local q = require("palcraft/quick")
    q.Handle(S.player("KU_other"), pet, "stay")
    H.equal(w.standby, nil)
    p.x = 12
    q.Handle(p, pet, "stay")
    H.equal(w.standby, nil)
    p.x = 1
    q.Handle(p, pet, "stay")
    H.equal(w.standby, true)
end)
